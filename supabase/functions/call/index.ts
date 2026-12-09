// POST /functions/v1/call
// { action: "start",  receiver_id, call_type: "audio"|"video" }
// { action: "accept" | "reject" | "end", call_id }
//
// All rules (verified email, blocking, privacy, busy, state machine) are
// enforced by SQL functions executed as the calling user. This function
// adds what the database cannot do: LiveKit tokens and push delivery.
import { getProfile, requireUser, userClient } from "../_shared/clients.ts";
import { corsHeaders, errorResponse, json, requireString } from "../_shared/http.ts";
import { createToken, deleteRoom, livekitUrl } from "../_shared/livekit.ts";
import { pushCallEnded, pushIncomingCall } from "../_shared/push.ts";

interface CallRow {
  id: string;
  caller_id: string;
  receiver_id: string;
  call_type: "audio" | "video";
  call_status: string;
  livekit_room: string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const sb = userClient(req);
    const user = await requireUser(sb);
    const body = await req.json().catch(() => ({}));
    const action = requireString(body.action, "action");

    switch (action) {
      case "start": {
        const receiverId = requireString(body.receiver_id, "receiver_id");
        const type = body.call_type === "video" ? "video" : "audio";
        const { data, error } = await sb.rpc("create_call", { p_receiver: receiverId, p_type: type });
        if (error) throw error;
        const call = data as CallRow;
        const me = await getProfile(user.id);
        const token = await createToken(me, call.livekit_room);
        // push in background so the caller sees the ringing screen at once
        const push = pushIncomingCall(call.receiver_id, {
          call_id: call.id,
          caller_id: me.id,
          caller_name: me.full_name,
          caller_username: me.username,
          caller_avatar: me.profile_image,
          call_type: call.call_type,
        }).catch((e) => console.error("push incoming", e));
        // @ts-ignore EdgeRuntime exists on Supabase
        globalThis.EdgeRuntime?.waitUntil?.(push);
        return json({ call, token, url: livekitUrl });
      }

      case "accept": {
        const callId = requireString(body.call_id, "call_id");
        const { data, error } = await sb.rpc("answer_call", { p_call_id: callId, p_accept: true });
        if (error) throw error;
        const call = data as CallRow;
        const me = await getProfile(user.id);
        const token = await createToken(me, call.livekit_room);
        // other devices of the receiver stop ringing
        pushCallEnded(user.id, call.id, "answered_elsewhere").catch(console.error);
        return json({ call, token, url: livekitUrl });
      }

      case "reject": {
        const callId = requireString(body.call_id, "call_id");
        const { data, error } = await sb.rpc("answer_call", { p_call_id: callId, p_accept: false });
        if (error) throw error;
        const call = data as CallRow;
        await Promise.all([
          pushCallEnded(call.caller_id, call.id, "rejected"),
          pushCallEnded(user.id, call.id, "rejected"),
        ]).catch(console.error);
        return json({ call });
      }

      case "end": {
        const callId = requireString(body.call_id, "call_id");
        const { data, error } = await sb.rpc("end_call", { p_call_id: callId });
        if (error) throw error;
        const call = data as CallRow;
        const other = call.caller_id === user.id ? call.receiver_id : call.caller_id;
        await Promise.all([
          pushCallEnded(other, call.id, call.call_status),
          deleteRoom(call.livekit_room),
        ]).catch(console.error);
        return json({ call });
      }

      default:
        return json({ error: "bad_request" }, 400);
    }
  } catch (e) {
    return errorResponse(e);
  }
});

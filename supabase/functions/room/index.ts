// POST /functions/v1/room
// { action: "create", room_name, call_type, invitees: uuid[] }
// { action: "join", room_id, invite_token? }          → LiveKit token
// { action: "leave" | "end" | "reset_invite", room_id }
// { action: "invite", room_id, invitees: uuid[] }
// { action: "mute" | "unmute" | "remove", room_id, target_id }
//
// The 10-participant limit is enforced by public.join_room() (row lock,
// server side) AND by the LiveKit room's maxParticipants.
import { admin, getProfile, requireUser, userClient } from "../_shared/clients.ts";
import { corsHeaders, errorResponse, json, requireString } from "../_shared/http.ts";
import {
  createToken,
  deleteRoom,
  ensureRoom,
  groupRoomName,
  livekitUrl,
  MAX_GROUP_PARTICIPANTS,
  muteMicrophone,
  removeParticipant,
} from "../_shared/livekit.ts";
import { pushNotification } from "../_shared/push.ts";

function uuidArray(v: unknown): string[] {
  if (!Array.isArray(v)) return [];
  return v.filter((x) => typeof x === "string" && /^[0-9a-f-]{36}$/i.test(x)).slice(0, 9);
}

async function notifyInvitees(inviterName: string, room: { id: string; room_name: string; room_code: string; call_type: string }, invitees: string[]) {
  await Promise.all(invitees.map((uid) =>
    pushNotification(uid, inviterName, room.room_name, {
      type: "room_invite",
      room_id: room.id,
      room_code: room.room_code,
      room_name: room.room_name,
      call_type: room.call_type,
    })
  ));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const sb = userClient(req);
    const user = await requireUser(sb);
    const body = await req.json().catch(() => ({}));
    const action = requireString(body.action, "action");

    if (action === "create") {
      const name = requireString(String(body.room_name ?? "").trim(), "room_name");
      const type = body.call_type === "audio" ? "audio" : "video";
      const invitees = uuidArray(body.invitees);
      const { data: room, error } = await sb.rpc("create_room", { p_name: name, p_type: type, p_invitees: invitees });
      if (error) throw error;
      await ensureRoom(groupRoomName(room.id), MAX_GROUP_PARTICIPANTS);
      const me = await getProfile(user.id);
      notifyInvitees(me.full_name, room, invitees).catch(console.error);
      const { data: invite } = await sb.rpc("get_room_invite", { p_room: room.id });
      return json({ room, invite: invite?.[0] ?? null });
    }

    const roomId = requireString(body.room_id, "room_id");
    const lkRoom = groupRoomName(roomId);

    switch (action) {
      case "join": {
        const tok = typeof body.invite_token === "string" ? body.invite_token : null;
        const { data: room, error } = await sb.rpc("join_room", { p_room: roomId, p_token: tok });
        if (error) throw error; // room_full → 409
        await ensureRoom(lkRoom, Math.min(room.max_participants, MAX_GROUP_PARTICIPANTS));
        const me = await getProfile(user.id);
        const token = await createToken(me, lkRoom);
        return json({ room, token, url: livekitUrl });
      }
      case "leave": {
        const { error } = await sb.rpc("leave_room", { p_room: roomId });
        if (error) throw error;
        return json({ ok: true });
      }
      case "invite": {
        const invitees = uuidArray(body.invitees);
        const { error } = await sb.rpc("invite_to_room", { p_room: roomId, p_invitees: invitees });
        if (error) throw error;
        const { data: room } = await admin.from("group_rooms")
          .select("id, room_name, room_code, call_type").eq("id", roomId).single();
        const me = await getProfile(user.id);
        if (room) notifyInvitees(me.full_name, room, invitees).catch(console.error);
        return json({ ok: true });
      }
      case "reset_invite": {
        const hours = Number.isFinite(body.valid_hours) ? Number(body.valid_hours) : 24;
        const { data, error } = await sb.rpc("reset_room_invite", { p_room: roomId, p_valid_hours: hours });
        if (error) throw error;
        return json({ invite: data?.[0] ?? null });
      }
      case "mute":
      case "unmute": {
        const target = requireString(body.target_id, "target_id");
        const muted = action === "mute";
        const { error } = await sb.rpc("admin_set_muted", { p_room: roomId, p_target: target, p_muted: muted });
        if (error) throw error; // not_room_admin → 403
        if (muted) await muteMicrophone(lkRoom, target, true);
        return json({ ok: true });
      }
      case "remove": {
        const target = requireString(body.target_id, "target_id");
        const { error } = await sb.rpc("admin_remove_participant", { p_room: roomId, p_target: target });
        if (error) throw error;
        await removeParticipant(lkRoom, target);
        return json({ ok: true });
      }
      case "end": {
        const { error } = await sb.rpc("admin_end_room", { p_room: roomId });
        if (error) throw error;
        await deleteRoom(lkRoom); // disconnects everybody
        return json({ ok: true });
      }
      default:
        return json({ error: "bad_request" }, 400);
    }
  } catch (e) {
    return errorResponse(e);
  }
});

// LiveKit → Supabase webhook. Configure in LiveKit:
//   URL: https://<project>.supabase.co/functions/v1/livekit-webhook
// Requests are signed with the LiveKit API secret; unsigned calls are rejected.
import { admin } from "../_shared/clients.ts";
import { webhookReceiver } from "../_shared/livekit.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  const body = await req.text();
  let event;
  try {
    event = await webhookReceiver.receive(body, req.headers.get("Authorization") ?? "");
  } catch (_) {
    return new Response("invalid signature", { status: 401 });
  }

  const roomName = event.room?.name ?? "";
  try {
    if (event.event === "participant_left" && roomName.startsWith("room_")) {
      const roomId = roomName.slice("room_".length);
      const userId = event.participant?.identity;
      if (userId) {
        await admin.rpc("webhook_participant_left", { p_room: roomId, p_user: userId });
      }
    }
    if (event.event === "room_finished" && roomName.startsWith("call_")) {
      await admin.rpc("webhook_call_room_finished", { p_livekit_room: roomName });
    }
  } catch (e) {
    console.error("webhook", event.event, e);
    return new Response("error", { status: 500 });
  }
  return new Response("ok");
});

// LiveKit server helpers. The API key/secret live only in Edge Function
// secrets — they are never shipped inside the mobile app.
import {
  AccessToken,
  RoomServiceClient,
  TrackType,
  WebhookReceiver,
} from "npm:livekit-server-sdk@2";
import type { PublicProfile } from "./clients.ts";

const LIVEKIT_URL = Deno.env.get("LIVEKIT_URL")!; // wss://xxx.livekit.cloud
const API_KEY = Deno.env.get("LIVEKIT_API_KEY")!;
const API_SECRET = Deno.env.get("LIVEKIT_API_SECRET")!;

export const MAX_GROUP_PARTICIPANTS = 10;

export const livekitUrl = LIVEKIT_URL;
const httpUrl = LIVEKIT_URL.replace(/^wss:/, "https:").replace(/^ws:/, "http:");
export const roomService = new RoomServiceClient(httpUrl, API_KEY, API_SECRET);
export const webhookReceiver = new WebhookReceiver(API_KEY, API_SECRET);

export async function createToken(
  user: PublicProfile,
  room: string,
  opts: { ttl?: string } = {},
): Promise<string> {
  const at = new AccessToken(API_KEY, API_SECRET, {
    identity: user.id,
    name: user.full_name,
    metadata: JSON.stringify({ username: user.username, avatar: user.profile_image }),
    ttl: opts.ttl ?? "4h",
  });
  at.addGrant({
    room,
    roomJoin: true,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });
  return await at.toJwt();
}

/** Creates the LiveKit room with a hard participant cap (second line of
 *  defence after the database gate). createRoom is idempotent. */
export async function ensureRoom(name: string, maxParticipants: number) {
  await roomService.createRoom({
    name,
    maxParticipants,
    emptyTimeout: 5 * 60,
  });
}

export async function muteMicrophone(room: string, identity: string, muted: boolean) {
  const p = await roomService.getParticipant(room, identity);
  for (const t of p.tracks) {
    if (t.type === TrackType.AUDIO) {
      await roomService.mutePublishedTrack(room, identity, t.sid, muted);
    }
  }
}

export async function removeParticipant(room: string, identity: string) {
  try {
    await roomService.removeParticipant(room, identity);
  } catch (e) {
    // participant may already be gone — the DB state is authoritative
    console.warn("removeParticipant", e);
  }
}

export async function deleteRoom(room: string) {
  try {
    await roomService.deleteRoom(room);
  } catch (e) {
    console.warn("deleteRoom", e);
  }
}

export const groupRoomName = (roomId: string) => `room_${roomId}`;

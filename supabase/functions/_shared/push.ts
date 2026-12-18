// Push delivery:
//  * Android  → Firebase Cloud Messaging HTTP v1 (data-only, high priority,
//               so the app's background handler can show the full-screen
//               incoming-call UI even when the app is closed).
//  * iOS call → APNs VoIP push (PushKit) → CallKit. Apple requires every
//               VoIP push to report a call to CallKit; this is the only
//               reliable way to ring a closed iOS app.
//  * iOS other notifications → FCM with an alert payload.
import { importPKCS8, SignJWT } from "npm:jose@5";
import { admin } from "./clients.ts";

// ---------------------------------------------------------------- FCM ---
interface ServiceAccount { project_id: string; client_email: string; private_key: string }

let sa: ServiceAccount | null = null;
function serviceAccount(): ServiceAccount | null {
  if (sa) return sa;
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
  if (!raw) return null;
  sa = JSON.parse(raw);
  return sa;
}

let cachedToken: { token: string; exp: number } | null = null;
async function googleAccessToken(acc: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.exp - 60 > now) return cachedToken.token;
  const key = await importPKCS8(acc.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(acc.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!res.ok) throw new Error(`google oauth ${res.status} ${await res.text()}`);
  const body = await res.json();
  cachedToken = { token: body.access_token, exp: now + body.expires_in };
  return cachedToken.token;
}

export interface FcmMessage {
  data: Record<string, string>;
  /** Visible alert (used for iOS and for non-call notifications). */
  notification?: { title: string; body: string };
  /** Seconds the message is useful; calls expire fast. */
  ttlSeconds?: number;
}

async function sendFcm(token: string, msg: FcmMessage): Promise<"ok" | "invalid" | "error"> {
  const acc = serviceAccount();
  if (!acc) { console.warn("FCM_SERVICE_ACCOUNT_JSON not set — push skipped"); return "error"; }
  const access = await googleAccessToken(acc);
  const ttl = msg.ttlSeconds ?? 3600;
  const body = {
    message: {
      token,
      data: msg.data,
      notification: msg.notification,
      android: {
        priority: "HIGH",
        ttl: `${ttl}s`,
        notification: msg.notification ? { channel_id: "asim_call_general" } : undefined,
      },
      apns: {
        headers: {
          "apns-priority": "10",
          "apns-expiration": String(Math.floor(Date.now() / 1000) + ttl),
        },
        payload: { aps: msg.notification ? { sound: "default" } : { "content-available": 1 } },
      },
    },
  };
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${acc.project_id}/messages:send`, {
    method: "POST",
    headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (res.ok) return "ok";
  const text = await res.text();
  if (res.status === 404 || text.includes("UNREGISTERED") || text.includes("INVALID_ARGUMENT")) return "invalid";
  console.error("FCM", res.status, text);
  return "error";
}

// --------------------------------------------------------- APNs VoIP ---
let apnsJwt: { token: string; iat: number } | null = null;
async function apnsToken(): Promise<string | null> {
  const keyP8 = Deno.env.get("APNS_KEY_P8");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  if (!keyP8 || !keyId || !teamId) return null;
  const now = Math.floor(Date.now() / 1000);
  if (apnsJwt && now - apnsJwt.iat < 50 * 60) return apnsJwt.token;
  const key = await importPKCS8(keyP8.replace(/\\n/g, "\n"), "ES256");
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(teamId)
    .setIssuedAt(now)
    .sign(key);
  apnsJwt = { token, iat: now };
  return token;
}

async function sendVoip(voipToken: string, payload: Record<string, unknown>): Promise<"ok" | "invalid" | "error"> {
  const jwt = await apnsToken();
  const bundleId = Deno.env.get("APNS_BUNDLE_ID");
  if (!jwt || !bundleId) return "error";
  const host = Deno.env.get("APNS_PRODUCTION") === "true"
    ? "https://api.push.apple.com" : "https://api.sandbox.push.apple.com";
  const res = await fetch(`${host}/3/device/${voipToken}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${jwt}`,
      "apns-topic": `${bundleId}.voip`,
      "apns-push-type": "voip",
      "apns-priority": "10",
      "apns-expiration": "0",
    },
    body: JSON.stringify(payload),
  });
  if (res.ok) return "ok";
  const text = await res.text();
  if (res.status === 410 || text.includes("BadDeviceToken") || text.includes("Unregistered")) return "invalid";
  console.error("APNs", res.status, text);
  return "error";
}

// ------------------------------------------------------------ public ---
interface Device { id: string; platform: "android" | "ios"; fcm_token: string | null; voip_token: string | null }

async function devicesOf(userId: string): Promise<Device[]> {
  const { data } = await admin.from("user_devices").select("id, platform, fcm_token, voip_token").eq("user_id", userId);
  return (data ?? []) as Device[];
}

async function dropDevice(id: string) {
  await admin.from("user_devices").delete().eq("id", id);
}

export interface IncomingCallPush {
  call_id: string;
  caller_id: string;
  caller_name: string;
  caller_username: string;
  caller_avatar: string | null;
  call_type: "audio" | "video";
}

/** Rings every device of the receiver. */
export async function pushIncomingCall(receiverId: string, c: IncomingCallPush) {
  const data: Record<string, string> = {
    type: "incoming_call",
    call_id: c.call_id,
    caller_id: c.caller_id,
    caller_name: c.caller_name,
    caller_username: c.caller_username,
    caller_avatar: c.caller_avatar ?? "",
    call_type: c.call_type,
  };
  await Promise.all((await devicesOf(receiverId)).map(async (d) => {
    let r: "ok" | "invalid" | "error" = "error";
    if (d.platform === "ios" && d.voip_token) {
      r = await sendVoip(d.voip_token, {
        // read by AppDelegate.swift → flutter_callkit_incoming
        id: c.call_id,
        nameCaller: c.caller_name,
        handle: `@${c.caller_username}`,
        isVideo: c.call_type === "video",
        avatar: c.caller_avatar ?? "",
        extra: data,
      });
      if (r === "invalid") await dropDevice(d.id);
      if (r === "ok") return;
    }
    if (d.fcm_token) {
      const ios = d.platform === "ios";
      r = await sendFcm(d.fcm_token, {
        data,
        ttlSeconds: 45,
        // iOS without VoIP: at least show an alert
        notification: ios ? { title: c.caller_name, body: c.call_type === "video" ? "📹 Asim Call" : "📞 Asim Call" } : undefined,
      });
      if (r === "invalid") await dropDevice(d.id);
    }
  }));
}

/** Tells a user's devices to stop ringing (cancelled / answered elsewhere). */
export async function pushCallEnded(userId: string, callId: string, reason: string) {
  await Promise.all((await devicesOf(userId)).map(async (d) => {
    if (!d.fcm_token) return;
    const r = await sendFcm(d.fcm_token, { data: { type: "call_ended", call_id: callId, reason }, ttlSeconds: 60 });
    if (r === "invalid") await dropDevice(d.id);
  }));
}

/** Generic visible notification (friend request, room invite, missed call). */
export async function pushNotification(userId: string, title: string, body: string, data: Record<string, string>) {
  await Promise.all((await devicesOf(userId)).map(async (d) => {
    if (!d.fcm_token) return;
    const r = await sendFcm(d.fcm_token, { data, notification: { title, body } });
    if (r === "invalid") await dropDevice(d.id);
  }));
}

export interface GroupInvitePush {
  room_id: string;
  room_name: string;
  room_code: string;
  inviter_name: string;
  call_type: string;
}

/**
 * Rings an invitee like an incoming call: VoIP push → CallKit on iOS,
 * data-only high-priority FCM → full-screen call notification on Android.
 * Expires after 45 s so a late push never rings for an old invitation.
 */
export async function pushGroupInvite(userId: string, g: GroupInvitePush) {
  const data: Record<string, string> = { type: "group_invite", kind: "group", ...g };
  await Promise.all((await devicesOf(userId)).map(async (d) => {
    let r: "ok" | "invalid" | "error" = "error";
    if (d.platform === "ios" && d.voip_token) {
      r = await sendVoip(d.voip_token, {
        id: g.room_id,
        nameCaller: g.inviter_name ? `${g.inviter_name} · ${g.room_name}` : g.room_name,
        handle: g.room_name,
        isVideo: g.call_type === "video",
        avatar: "",
        extra: data,
      });
      if (r === "invalid") await dropDevice(d.id);
      if (r === "ok") return;
    }
    if (d.fcm_token) {
      const ios = d.platform === "ios";
      r = await sendFcm(d.fcm_token, {
        data,
        ttlSeconds: 45,
        notification: ios ? { title: g.inviter_name || g.room_name, body: `👥 ${g.room_name}` } : undefined,
      });
      if (r === "invalid") await dropDevice(d.id);
    }
  }));
}

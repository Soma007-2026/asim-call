// Database Webhook target: INSERT on public.notifications.
// Sends a visible push for social / missed-call notifications.
// Incoming-call pushes are sent directly by the `call` function.
// Secured by a shared secret: the Database Webhook must send the header
//   x-webhook-secret: <PUSH_WEBHOOK_SECRET>   (see README → "Database webhook").
import { admin } from "../_shared/clients.ts";
import { pushNotification } from "../_shared/push.ts";

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

const TEXT: Record<string, { en: string; ar: string }> = {
  friend_request: { en: "sent you a friend request", ar: "أرسل لك طلب صداقة" },
  friend_accepted: { en: "accepted your friend request", ar: "قبل طلب الصداقة" },
  room_invite: { en: "invited you to a group call", ar: "دعاك إلى مكالمة جماعية" },
  missed_call: { en: "Missed call", ar: "مكالمة فائتة" },
};

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";
  if (!secret || !timingSafeEqual(req.headers.get("x-webhook-secret") ?? "", secret)) {
    return new Response("forbidden", { status: 403 });
  }
  const payload = await req.json();
  const n = payload.record;
  if (!n || payload.type !== "INSERT") return new Response("ignored");
  if (n.notification_type === "room_invite") return new Response("sent by room function");

  const { data: target } = await admin.from("users")
    .select("notify_calls, notify_social").eq("id", n.user_id).single();
  if (!target) return new Response("no user");
  const isCall = n.notification_type === "missed_call";
  if (isCall ? !target.notify_calls : !target.notify_social) return new Response("muted by user");

  const t = TEXT[n.notification_type];
  if (!t) return new Response("ignored");
  const actorName: string = n.message ?? "";
  await pushNotification(
    n.user_id,
    isCall ? `${t.en} · ${t.ar}` : actorName,
    isCall ? actorName : `${t.en} · ${t.ar}`,
    { type: n.notification_type, notification_id: n.id, ...Object.fromEntries(
      Object.entries(n.payload ?? {}).map(([k, v]) => [k, String(v)]),
    ) },
  );
  return new Response("ok");
});

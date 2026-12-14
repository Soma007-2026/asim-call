// Shared HTTP helpers for all Edge Functions.

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** Error codes raised by SQL functions are passed to the app unchanged
 *  (e.g. room_full, user_busy) so it can show a translated message. */
const KNOWN_ERRORS = new Set([
  "not_authenticated", "email_not_verified", "cannot_call_self", "user_not_found", "blocked",
  "calls_not_allowed", "user_busy", "call_not_found", "call_not_ringing", "call_expired",
  "room_not_found", "room_ended", "room_full", "not_authorized_for_room", "removed_from_room",
  "not_room_member", "not_room_admin", "participant_not_found", "cannot_remove_self",
  "too_many_invitees", "bad_request", "not_conversation_member", "not_group_admin",
  "message_not_found", "cannot_delete", "too_many_members", "invalid_phone", "phone_taken",
]);

export function errorResponse(e: unknown): Response {
  const msg = (e as { message?: string })?.message ?? String(e);
  const code = [...KNOWN_ERRORS].find((k) => msg.includes(k));
  if (code) {
    const status = code === "not_authenticated" ? 401
      : code === "email_not_verified" || code.startsWith("not_") || code === "blocked" ||
          code === "calls_not_allowed" || code === "removed_from_room" ? 403
      : code === "room_full" || code === "user_busy" ? 409
      : 400;
    return json({ error: code }, status);
  }
  console.error(e);
  return json({ error: "server_error" }, 500);
}

export class BadRequest extends Error {
  constructor(detail: string) { super(`bad_request: ${detail}`); }
}

export function requireString(v: unknown, name: string): string {
  if (typeof v !== "string" || v.length === 0 || v.length > 200) throw new BadRequest(name);
  return v;
}

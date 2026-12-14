// POST /functions/v1/auth-phone   (verify_jwt = false: used before sign-in)
// { action: "login",  phone, password }  → { session } | { error }
// { action: "resend", phone }            → { ok: true }   (verification email)
// { action: "reset",  phone }            → { ok: true }   (password-reset email)
//
// The phone number is only an identifier. The account's email is looked up
// here, server-side, and is never returned to the app. "resend" / "reset"
// always answer ok so nobody can probe which numbers are registered.
import { createClient } from "npm:@supabase/supabase-js@2";
import { admin } from "../_shared/clients.ts";
import { corsHeaders, json } from "../_shared/http.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const REDIRECT = Deno.env.get("AUTH_REDIRECT_URL") ?? "asimcall://auth-callback";
const MAX_FAILS = 8; // per phone number per 15 minutes

function anonClient() {
  return createClient(SUPABASE_URL, ANON_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
}

function normalize(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const t = raw.trim();
  if (!/^(\+|00)/.test(t)) return null;
  const x = "+" + t.replace(/^00/, "").replace(/[^0-9]/g, "");
  return /^\+[1-9][0-9]{6,14}$/.test(x) ? x : null;
}

async function emailFor(phone: string): Promise<string | null> {
  const { data, error } = await admin.rpc("auth_email_for_phone", { p_phone: phone });
  if (error) throw error;
  return (data as string | null) ?? null;
}

async function recentFailures(phone: string): Promise<number> {
  const since = new Date(Date.now() - 15 * 60 * 1000).toISOString();
  const { count } = await admin
    .from("login_attempts")
    .select("id", { count: "exact", head: true })
    .eq("phone", phone)
    .eq("success", false)
    .gte("created_at", since);
  return count ?? 0;
}

async function record(phone: string, success: boolean) {
  await admin.from("login_attempts").insert({ phone, success });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const body = await req.json().catch(() => ({}));
    const phone = normalize(body.phone);
    if (!phone) return json({ error: "invalid_phone" }, 400);

    switch (body.action) {
      case "login": {
        const password = typeof body.password === "string" ? body.password : "";
        if (password.length === 0 || password.length > 200) return json({ error: "invalid_login" }, 400);
        if (await recentFailures(phone) >= MAX_FAILS) return json({ error: "too_many_attempts" }, 429);
        const email = await emailFor(phone);
        if (!email) {
          await record(phone, false);
          return json({ error: "invalid_login" }, 400);
        }
        const { data, error } = await anonClient().auth.signInWithPassword({ email, password });
        if (error || !data.session) {
          const msg = (error?.message ?? "").toLowerCase();
          if (msg.includes("not confirmed")) return json({ error: "email_not_confirmed" }, 403);
          await record(phone, false);
          return json({ error: "invalid_login" }, 400);
        }
        await record(phone, true);
        const s = data.session;
        return json({
          session: {
            access_token: s.access_token,
            refresh_token: s.refresh_token,
            expires_in: s.expires_in,
            expires_at: s.expires_at,
            token_type: s.token_type,
          },
        });
      }

      case "resend": {
        const email = await emailFor(phone);
        if (email) {
          await anonClient().auth.resend({ type: "signup", email, options: { emailRedirectTo: REDIRECT } })
            .catch((e) => console.error("resend", e));
        }
        return json({ ok: true });
      }

      case "reset": {
        const email = await emailFor(phone);
        if (email) {
          await anonClient().auth.resetPasswordForEmail(email, { redirectTo: REDIRECT })
            .catch((e) => console.error("reset", e));
        }
        return json({ ok: true });
      }

      default:
        return json({ error: "bad_request" }, 400);
    }
  } catch (e) {
    console.error(e);
    return json({ error: "server_error" }, 500);
  }
});

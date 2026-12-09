import { createClient, SupabaseClient, User } from "npm:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/** Client acting as the calling user: RLS and auth.uid() apply. */
export function userClient(req: Request): SupabaseClient {
  return createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** Service-role client. Server-side only, never exposed to the app. */
export const admin: SupabaseClient = createClient(SUPABASE_URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

export async function requireUser(sb: SupabaseClient): Promise<User> {
  const { data, error } = await sb.auth.getUser();
  if (error || !data.user) throw new Error("not_authenticated");
  if (!data.user.email_confirmed_at) throw new Error("email_not_verified");
  return data.user;
}

export interface PublicProfile {
  id: string;
  full_name: string;
  username: string;
  profile_image: string | null;
}

export async function getProfile(id: string): Promise<PublicProfile> {
  const { data, error } = await admin
    .from("users")
    .select("id, full_name, username, profile_image")
    .eq("id", id)
    .single();
  if (error || !data) throw new Error("user_not_found");
  return data as PublicProfile;
}

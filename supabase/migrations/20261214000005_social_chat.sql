-- =====================================================================
-- Asim Call — 0005
--   * phone number as a second account identifier (unique, E.164)
--   * contact sync (hashed numbers / emails) + automatic mutual friends
--   * live status: online / offline / busy / in_call
--   * more privacy settings (last seen, photo, phone, email, sync)
--   * user reports
--   * chat: 1:1 + groups, media, voice, location, receipts, reply,
--     forward, delete, search, pin
--   * 1:1 call → group call upgrade ("add participant")
-- Every write goes through SECURITY DEFINER functions that re-check
-- auth.uid(), membership and blocking themselves.
-- =====================================================================

-- pgcrypto lives in the "extensions" schema on Supabase.
alter function public.reset_room_invite(uuid, int) set search_path = public, extensions;

create or replace function public.sha256_hex(t text)
returns text language sql immutable set search_path = public, extensions as $$
  select encode(extensions.digest(convert_to(t, 'UTF8'), 'sha256'), 'hex');
$$;

-- "+9665xxxxxxx" / "009665xxxxxxx" / "+966 5x xxx xxxx" → "+9665xxxxxxxx".
-- Numbers without a country prefix are rejected (the app adds it).
create or replace function public.normalize_phone(p text)
returns text language sql immutable as $$
  select case when a.t ~ '^(\+|00)' and b.x ~ '^\+[1-9][0-9]{6,14}$' then b.x end
  from (select trim(coalesce(p, '')) as t) a,
       lateral (select '+' || regexp_replace(regexp_replace(a.t, '^00', ''), '[^0-9]', '', 'g') as x) b;
$$;

-- ---------------------------------------------------------------------
-- Users: new columns
-- ---------------------------------------------------------------------
alter table public.users
  add column phone text unique check (phone ~ '^\+[1-9][0-9]{6,14}$'),
  add column phone_hash text unique,
  add column email_hash text,
  add column busy boolean not null default false,
  add column show_last_seen public.privacy_level not null default 'everyone',
  add column who_sees_avatar public.privacy_level not null default 'everyone',
  add column show_phone public.privacy_level not null default 'friends',
  add column show_email public.privacy_level not null default 'nobody',
  add column allow_phone_search boolean not null default true,
  add column contact_sync_enabled boolean not null default true,
  add column contact_auto_sync boolean not null default true;

create index users_email_hash_idx on public.users (email_hash);

create or replace function public.users_identity_hashes()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  new.phone_hash := case when new.phone is null then null else public.sha256_hex(new.phone) end;
  new.email_hash := public.sha256_hex(lower(trim(new.email::text)));
  return new;
end $$;

create trigger users_identity_hashes before insert or update of phone, email on public.users
  for each row execute function public.users_identity_hashes();

update public.users set email = email; -- backfill hashes

-- Profile row from sign-up metadata, now with the optional phone number.
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_username text := coalesce(new.raw_user_meta_data->>'username', 'user_' || substr(new.id::text, 1, 8));
  v_phone text := public.normalize_phone(new.raw_user_meta_data->>'phone');
begin
  if v_phone is not null and exists (select 1 from public.users where phone = v_phone) then
    raise exception 'phone_taken';
  end if;
  insert into public.users (id, full_name, username, email, profile_image, phone)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), v_username),
    v_username,
    new.email,
    new.raw_user_meta_data->>'profile_image',
    v_phone
  );
  return new;
end $$;

create or replace function public.is_phone_available(p_phone text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.normalize_phone(p_phone) is not null
     and not exists (select 1 from public.users where phone = public.normalize_phone(p_phone));
$$;
grant execute on function public.is_phone_available(text) to anon, authenticated;

-- Server-side only (phone sign-in Edge Function). Never callable by the app.
create or replace function public.auth_email_for_phone(p_phone text)
returns text language sql stable security definer set search_path = public as $$
  select email::text from public.users where phone = public.normalize_phone(p_phone);
$$;
revoke execute on function public.auth_email_for_phone(text) from public, anon, authenticated;

-- Failed phone sign-ins (rate limiting in the Edge Function).
create table public.login_attempts (
  id bigserial primary key,
  phone text not null,
  success boolean not null default false,
  created_at timestamptz not null default now()
);
create index login_attempts_phone_idx on public.login_attempts (phone, created_at desc);
alter table public.login_attempts enable row level security;
revoke all on public.login_attempts from anon, authenticated;

-- ---------------------------------------------------------------------
-- Privacy helpers
-- ---------------------------------------------------------------------
create or replace function public.privacy_allows(p_level public.privacy_level, target uuid, viewer uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select target = viewer
      or (not public.is_blocked_between(target, viewer)
          and (p_level = 'everyone' or (p_level = 'friends' and public.are_friends(target, viewer))));
$$;

create or replace function public.visible_avatar(target uuid, viewer uuid)
returns text language sql stable security definer set search_path = public as $$
  select case when public.privacy_allows(u.who_sees_avatar, target, viewer) then u.profile_image end
  from public.users u where u.id = target;
$$;

create or replace function public.visible_last_seen(target uuid, viewer uuid)
returns timestamptz language sql stable security definer set search_path = public as $$
  select case when public.privacy_allows(u.show_last_seen, target, viewer) then u.last_seen end
  from public.users u where u.id = target;
$$;

-- online / offline / busy / in_call, as `viewer` may see it.
create or replace function public.user_status(target uuid, viewer uuid)
returns text language sql stable security definer set search_path = public as $$
  select case
    when not coalesce(public.visible_online(target, viewer), false) then 'offline'
    when exists (select 1 from public.calls c
                  where c.call_status = 'accepted' and (c.caller_id = target or c.receiver_id = target))
      or exists (select 1 from public.group_participants p
                   join public.group_rooms g on g.id = p.room_id
                  where p.user_id = target and p.participant_status = 'joined' and g.room_status = 'active'
                    and coalesce(p.heartbeat_at, p.joined_at) > now() - interval '90 seconds') then 'in_call'
    when (select u.busy from public.users u where u.id = target) then 'busy'
    else 'online'
  end;
$$;

-- profile_image is served through visible_avatar() only.
revoke select (profile_image) on public.users from authenticated;
grant update (busy, show_last_seen, who_sees_avatar, show_phone, show_email, allow_phone_search,
              contact_sync_enabled, contact_auto_sync) on public.users to authenticated;

-- Avatar files: public URL for whoever is allowed to know it, but nobody
-- can list another user's folder.
drop policy if exists avatars_read on storage.objects;
create policy avatars_read on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------------
-- Friends: automatic, mutual; "removed" pairs are not re-added by sync
-- ---------------------------------------------------------------------
create table public.friend_dismissals (
  user_id uuid not null references public.users(id) on delete cascade,
  other_id uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, other_id)
);
alter table public.friend_dismissals enable row level security;
revoke all on public.friend_dismissals from anon, authenticated;

create or replace function public._make_friends(a uuid, b uuid)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if a = b or public.is_blocked_between(a, b) or public.are_friends(a, b)
     or exists (select 1 from friend_dismissals d
                 where (d.user_id = a and d.other_id = b) or (d.user_id = b and d.other_id = a)) then
    return false;
  end if;
  update friend_requests set status = 'accepted', responded_at = now()
   where least(sender_id, receiver_id) = least(a, b) and greatest(sender_id, receiver_id) = greatest(a, b);
  if not found then
    insert into friend_requests (sender_id, receiver_id, status, responded_at) values (a, b, 'accepted', now());
  end if;
  insert into contacts (user_id, contact_user_id) values (a, b), (b, a) on conflict do nothing;
  return true;
end $$;
revoke execute on function public._make_friends(uuid, uuid) from public, anon, authenticated;

create or replace function public.remove_friend(target uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  delete from friend_requests
   where least(sender_id, receiver_id) = least(me, target)
     and greatest(sender_id, receiver_id) = greatest(me, target);
  delete from contacts where user_id = me and contact_user_id = target;
  insert into friend_dismissals (user_id, other_id) values (me, target) on conflict do nothing;
end $$;

create or replace function public.block_user(target uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if target = me then raise exception 'cannot_block_self'; end if;
  insert into blocked_users (user_id, blocked_user_id) values (me, target) on conflict do nothing;
  delete from friend_requests
   where least(sender_id, receiver_id) = least(me, target)
     and greatest(sender_id, receiver_id) = greatest(me, target);
  delete from contacts where user_id = me and contact_user_id = target;
  insert into friend_dismissals (user_id, other_id) values (me, target) on conflict do nothing;
end $$;

-- An explicit friend request undoes an earlier "remove".
create or replace function public.send_friend_request(target uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); rid uuid; existing friend_requests%rowtype; my_name text;
begin
  if target = me then raise exception 'cannot_friend_self'; end if;
  if public.is_blocked_between(me, target) then raise exception 'blocked'; end if;
  delete from friend_dismissals where user_id = me and other_id = target;
  select * into existing from friend_requests
   where least(sender_id, receiver_id) = least(me, target)
     and greatest(sender_id, receiver_id) = greatest(me, target);
  select full_name into my_name from users where id = me;

  if found then
    if existing.status = 'accepted' then return existing.id; end if;
    if existing.status = 'pending' and existing.receiver_id = me then
      perform public.respond_friend_request(existing.id, true);
      return existing.id;
    end if;
    update friend_requests set sender_id = me, receiver_id = target, status = 'pending',
           created_at = now(), responded_at = null
     where id = existing.id returning id into rid;
  else
    insert into friend_requests (sender_id, receiver_id) values (me, target) returning id into rid;
  end if;

  insert into notifications (user_id, notification_type, message, actor_id, payload)
  values (target, 'friend_request', my_name, me, jsonb_build_object('request_id', rid));
  return rid;
end $$;

-- ---------------------------------------------------------------------
-- Contact sync. The app sends SHA-256 hashes of the E.164 numbers and
-- lower-case emails in the address book, never the raw values.
-- ---------------------------------------------------------------------
create table public.contact_hashes (
  user_id uuid not null references public.users(id) on delete cascade,
  hash text not null check (hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  primary key (user_id, hash)
);
create index contact_hashes_hash_idx on public.contact_hashes (hash);
alter table public.contact_hashes enable row level security;
revoke all on public.contact_hashes from anon, authenticated;

create or replace function public.sync_contacts(p_hashes text[], p_replace boolean default true)
returns table (id uuid, full_name text, username text, profile_image text, status text,
               matched_hash text, is_new boolean)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_verified(); enabled boolean;
begin
  select u.contact_sync_enabled into enabled from users u where u.id = me;
  if not coalesce(enabled, false) then raise exception 'contact_sync_disabled'; end if;
  if coalesce(array_length(p_hashes, 1), 0) > 10000 then raise exception 'too_many_contacts'; end if;
  if p_replace then delete from contact_hashes ch where ch.user_id = me; end if;
  insert into contact_hashes (user_id, hash)
  select me, lower(h) from unnest(coalesce(p_hashes, '{}')) as h where lower(h) ~ '^[0-9a-f]{64}$'
  on conflict do nothing;

  return query
  with m as (
    select distinct on (x.id) x.id as uid, ch.hash as h
    from contact_hashes ch
    join users x on (x.phone_hash = ch.hash and x.allow_phone_search)
                 or (x.email_hash = ch.hash and x.allow_email_search)
    join auth.users au on au.id = x.id and au.email_confirmed_at is not null
    where ch.user_id = me and x.id <> me and not public.is_blocked_between(x.id, me)
    order by x.id
  )
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, me), public.user_status(u.id, me),
         m.h, public._make_friends(me, u.id)
  from m join users u on u.id = m.uid
  order by u.full_name;
end $$;

create or replace function public.delete_synced_contacts()
returns void language sql security definer set search_path = public as $$
  delete from contact_hashes where user_id = auth.uid();
$$;

-- People whose address book contains `p_user` become friends with them
-- (runs when an account is verified or a phone number is added).
create or replace function public._match_new_identity(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare u users%rowtype; r record;
begin
  select * into u from users where id = p_user;
  if not found then return; end if;
  for r in
    select distinct ch.user_id
    from contact_hashes ch join users o on o.id = ch.user_id and o.contact_sync_enabled
    where ch.user_id <> p_user
      and ((u.phone_hash is not null and u.allow_phone_search and ch.hash = u.phone_hash)
           or (u.allow_email_search and ch.hash = u.email_hash))
  loop
    perform public._make_friends(r.user_id, p_user);
  end loop;
end $$;
revoke execute on function public._match_new_identity(uuid) from public, anon, authenticated;

create or replace function public.handle_auth_user_confirmed()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is not null and old.email_confirmed_at is null then
    perform public._match_new_identity(new.id);
  end if;
  return new;
end $$;

create trigger on_auth_user_confirmed
  after update of email_confirmed_at on auth.users
  for each row execute function public.handle_auth_user_confirmed();

-- Turning contact sync off deletes what was uploaded.
create or replace function public.users_contact_sync_off()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.contact_sync_enabled and not new.contact_sync_enabled then
    delete from contact_hashes where user_id = new.id;
  end if;
  return new;
end $$;
create trigger users_contact_sync_off after update of contact_sync_enabled on public.users
  for each row execute function public.users_contact_sync_off();

-- Add / change / remove my phone number (null or '' removes it).
create or replace function public.set_my_phone(p_phone text)
returns text language plpgsql security definer set search_path = public, auth as $$
declare me uuid := public.require_uid(); v text; verified boolean;
begin
  if p_phone is null or trim(p_phone) = '' then
    update public.users set phone = null where id = me;
    return null;
  end if;
  v := public.normalize_phone(p_phone);
  if v is null then raise exception 'invalid_phone'; end if;
  if exists (select 1 from public.users where phone = v and id <> me) then raise exception 'phone_taken'; end if;
  update public.users set phone = v where id = me;
  select email_confirmed_at is not null into verified from auth.users where id = me;
  if verified then perform public._match_new_identity(me); end if;
  return v;
end $$;

-- ---------------------------------------------------------------------
-- Profiles / search / friends with status + privacy
-- ---------------------------------------------------------------------
drop function if exists public.search_users(text);
create function public.search_users(q text)
returns table (
  id uuid, full_name text, username text, profile_image text,
  online_status boolean, status text, is_friend boolean, is_contact boolean,
  request_status text, request_outgoing boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  me uuid := public.require_uid();
  term text := trim(coalesce(q, ''));
  ph text := public.normalize_phone(q);
  esc text;
begin
  if char_length(term) < 2 then return; end if;
  esc := replace(replace(replace(term, '\', '\\'), '%', '\%'), '_', '\_');
  return query
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, me),
         public.visible_online(u.id, me), public.user_status(u.id, me),
         public.are_friends(u.id, me),
         exists (select 1 from contacts c where c.user_id = me and c.contact_user_id = u.id),
         fr.status::text, (fr.sender_id = me)
  from users u
  left join friend_requests fr
    on least(fr.sender_id, fr.receiver_id) = least(u.id, me)
   and greatest(fr.sender_id, fr.receiver_id) = greatest(u.id, me)
  where u.id <> me
    and not public.is_blocked_between(u.id, me)
    and (
      u.username ilike esc || '%'
      or u.full_name ilike '%' || esc || '%'
      or (u.allow_email_search and position('@' in term) > 0 and u.email = term::citext)
      or (ph is not null and u.allow_phone_search and u.phone = ph)
    )
  order by public.are_friends(u.id, me) desc, u.full_name
  limit 30;
end $$;

drop function if exists public.get_profile(uuid);
create function public.get_profile(target uuid)
returns table (
  id uuid, full_name text, username text, profile_image text,
  online_status boolean, status text, last_seen timestamptz, is_friend boolean, is_contact boolean,
  is_blocked boolean, request_id uuid, request_status text, request_outgoing boolean,
  phone text, email text
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_uid();
begin
  return query
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, me),
         public.visible_online(u.id, me), public.user_status(u.id, me),
         public.visible_last_seen(u.id, me),
         public.are_friends(u.id, me),
         exists (select 1 from contacts c where c.user_id = me and c.contact_user_id = u.id),
         exists (select 1 from blocked_users b where b.user_id = me and b.blocked_user_id = u.id),
         fr.id, fr.status::text, (fr.sender_id = me),
         case when public.privacy_allows(u.show_phone, u.id, me) then u.phone end,
         case when public.privacy_allows(u.show_email, u.id, me) then u.email::text end
  from users u
  left join friend_requests fr
    on least(fr.sender_id, fr.receiver_id) = least(u.id, me)
   and greatest(fr.sender_id, fr.receiver_id) = greatest(u.id, me)
  where u.id = target
    and (u.id = me or not exists (select 1 from blocked_users b where b.user_id = u.id and b.blocked_user_id = me));
end $$;

drop function if exists public.get_friends();
create function public.get_friends()
returns table (id uuid, full_name text, username text, profile_image text,
               online_status boolean, status text, last_seen timestamptz)
language sql stable security definer set search_path = public as $$
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, auth.uid()),
         public.visible_online(u.id, auth.uid()), public.user_status(u.id, auth.uid()),
         public.visible_last_seen(u.id, auth.uid())
  from friend_requests fr
  join users u on u.id = case when fr.sender_id = auth.uid() then fr.receiver_id else fr.sender_id end
  where fr.status = 'accepted'
    and (fr.sender_id = auth.uid() or fr.receiver_id = auth.uid())
    and not public.is_blocked_between(u.id, auth.uid())
  order by u.full_name;
$$;

drop function if exists public.get_contacts();
create function public.get_contacts()
returns table (id uuid, full_name text, username text, profile_image text,
               online_status boolean, status text, is_friend boolean)
language sql stable security definer set search_path = public as $$
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, auth.uid()),
         public.visible_online(u.id, auth.uid()), public.user_status(u.id, auth.uid()),
         public.are_friends(u.id, auth.uid())
  from contacts c join users u on u.id = c.contact_user_id
  where c.user_id = auth.uid() and not public.is_blocked_between(u.id, auth.uid())
  order by u.full_name;
$$;

-- ---------------------------------------------------------------------
-- Reports
-- ---------------------------------------------------------------------
create table public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.users(id) on delete cascade,
  reported_id uuid not null references public.users(id) on delete cascade,
  reason text not null check (reason in ('spam', 'harassment', 'impersonation', 'inappropriate', 'other')),
  details text check (details is null or char_length(details) <= 1000),
  status text not null default 'open',
  created_at timestamptz not null default now(),
  check (reporter_id <> reported_id)
);
alter table public.user_reports enable row level security;
revoke all on public.user_reports from anon, authenticated;

create or replace function public.report_user(target uuid, p_reason text, p_details text default null,
                                              p_block boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if target = me then raise exception 'bad_request'; end if;
  if (select count(*) from user_reports where reporter_id = me and created_at > now() - interval '1 day') >= 20 then
    raise exception 'too_many_reports';
  end if;
  insert into user_reports (reporter_id, reported_id, reason, details)
  values (me, target, p_reason, nullif(trim(coalesce(p_details, '')), ''));
  if p_block then perform public.block_user(target); end if;
end $$;

-- =====================================================================
-- Chat
-- =====================================================================
create type public.conversation_kind as enum ('direct', 'group');
create type public.message_kind as enum ('text', 'image', 'video', 'file', 'audio', 'location', 'system');

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  kind public.conversation_kind not null,
  title text check (title is null or char_length(title) between 1 and 80),
  direct_key text unique,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  check ((kind = 'direct') = (direct_key is not null))
);

create table public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  role text not null default 'member' check (role in ('admin', 'member')),
  joined_at timestamptz not null default clock_timestamp(),
  last_read_at timestamptz not null default now(),
  last_delivered_at timestamptz not null default now(),
  pinned_at timestamptz,
  muted boolean not null default false,
  cleared_at timestamptz,
  primary key (conversation_id, user_id)
);
create index conversation_members_user_idx on public.conversation_members (user_id);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid references public.users(id) on delete set null,
  kind public.message_kind not null default 'text',
  body text check (body is null or char_length(body) <= 4000),
  media_path text,
  media_name text,
  media_size bigint,
  media_mime text,
  duration_ms int,
  latitude double precision,
  longitude double precision,
  reply_to uuid references public.messages(id) on delete set null,
  forwarded boolean not null default false,
  deleted_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create index messages_conv_idx on public.messages (conversation_id, created_at desc);

create table public.message_hides (
  user_id uuid not null references public.users(id) on delete cascade,
  message_id uuid not null references public.messages(id) on delete cascade,
  primary key (user_id, message_id)
);

create or replace function public.is_conversation_member(p_conv uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from conversation_members m where m.conversation_id = p_conv and m.user_id = auth.uid());
$$;

create or replace function public.is_conversation_member_text(p text)
returns boolean language sql stable security definer set search_path = public as $$
  select case when p ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then public.is_conversation_member(p::uuid) else false end;
$$;

alter table public.conversations        enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages             enable row level security;
alter table public.message_hides        enable row level security;

revoke all on public.conversations, public.conversation_members, public.messages, public.message_hides
  from anon, authenticated;
grant select on public.conversations, public.conversation_members, public.messages, public.message_hides
  to authenticated;

create policy conv_select on public.conversations for select to authenticated
  using (public.is_conversation_member(id));
create policy conv_members_select on public.conversation_members for select to authenticated
  using (public.is_conversation_member(conversation_id));
create policy messages_select on public.messages for select to authenticated
  using (public.is_conversation_member(conversation_id));
create policy hides_select on public.message_hides for select to authenticated
  using (user_id = auth.uid());

alter publication supabase_realtime add table public.messages;
alter publication supabase_realtime add table public.conversation_members;

-- Media: chat-media/<conversation_id>/<file>, members only.
insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-media', 'chat-media', false, 52428800)
on conflict (id) do nothing;

create policy chat_media_read on storage.objects for select to authenticated
  using (bucket_id = 'chat-media' and public.is_conversation_member_text((storage.foldername(name))[1]));
create policy chat_media_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-media' and public.is_conversation_member_text((storage.foldername(name))[1]));
create policy chat_media_delete on storage.objects for delete to authenticated
  using (bucket_id = 'chat-media' and owner = auth.uid());

create or replace function public.require_member(p_conv uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if not exists (select 1 from conversation_members where conversation_id = p_conv and user_id = me) then
    raise exception 'not_conversation_member';
  end if;
  return me;
end $$;

create or replace function public.get_or_create_direct(target uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); k text; cid uuid;
begin
  if target = me then raise exception 'bad_request'; end if;
  if not exists (select 1 from users where id = target) then raise exception 'user_not_found'; end if;
  if public.is_blocked_between(me, target) then raise exception 'blocked'; end if;
  k := least(me, target)::text || ':' || greatest(me, target)::text;
  select id into cid from conversations where direct_key = k;
  if cid is null then
    insert into conversations (kind, direct_key, created_by) values ('direct', k, me)
    on conflict (direct_key) do nothing returning id into cid;
    if cid is null then select id into cid from conversations where direct_key = k; end if;
  end if;
  insert into conversation_members (conversation_id, user_id) values (cid, me), (cid, target)
  on conflict do nothing;
  return cid;
end $$;

create or replace function public._system_message(p_conv uuid, p_actor uuid, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into messages (conversation_id, sender_id, kind, body) values (p_conv, p_actor, 'system', p_body);
  update conversations set last_message_at = now() where id = p_conv;
end $$;
revoke execute on function public._system_message(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.create_group_chat(p_title text, p_members uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); cid uuid; m uuid; n int := 0;
begin
  if char_length(trim(coalesce(p_title, ''))) not between 1 and 80 then raise exception 'bad_request'; end if;
  if coalesce(array_length(p_members, 1), 0) > 255 then raise exception 'too_many_members'; end if;
  insert into conversations (kind, title, created_by) values ('group', trim(p_title), me) returning id into cid;
  insert into conversation_members (conversation_id, user_id, role) values (cid, me, 'admin');
  foreach m in array coalesce(p_members, '{}') loop
    if m <> me and exists (select 1 from users where id = m) and not public.is_blocked_between(me, m) then
      insert into conversation_members (conversation_id, user_id) values (cid, m) on conflict do nothing;
      n := n + 1;
    end if;
  end loop;
  perform public._system_message(cid, me, 'group_created');
  return cid;
end $$;

create or replace function public.add_group_members(p_conv uuid, p_members uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv); m uuid;
begin
  if not exists (select 1 from conversation_members where conversation_id = p_conv and user_id = me and role = 'admin') then
    raise exception 'not_group_admin';
  end if;
  if (select count(*) from conversation_members where conversation_id = p_conv)
     + coalesce(array_length(p_members, 1), 0) > 256 then
    raise exception 'too_many_members';
  end if;
  foreach m in array coalesce(p_members, '{}') loop
    if m <> me and exists (select 1 from users where id = m) and not public.is_blocked_between(me, m) then
      insert into conversation_members (conversation_id, user_id) values (p_conv, m) on conflict do nothing;
      if found then perform public._system_message(p_conv, m, 'member_added'); end if;
    end if;
  end loop;
end $$;

create or replace function public.remove_group_member(p_conv uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  if not exists (select 1 from conversation_members where conversation_id = p_conv and user_id = me and role = 'admin') then
    raise exception 'not_group_admin';
  end if;
  if p_user = me then raise exception 'bad_request'; end if;
  delete from conversation_members where conversation_id = p_conv and user_id = p_user;
  if found then perform public._system_message(p_conv, p_user, 'member_removed'); end if;
end $$;

-- Group: leave (admin role passes to the longest member). Direct: clear.
create or replace function public.leave_conversation(p_conv uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv); c conversations%rowtype; was_admin boolean;
begin
  select * into c from conversations where id = p_conv;
  if c.kind = 'direct' then
    update conversation_members set cleared_at = now(), pinned_at = null
     where conversation_id = p_conv and user_id = me;
    return;
  end if;
  select role = 'admin' into was_admin from conversation_members where conversation_id = p_conv and user_id = me;
  delete from conversation_members where conversation_id = p_conv and user_id = me;
  if not exists (select 1 from conversation_members where conversation_id = p_conv) then
    delete from conversations where id = p_conv;
    return;
  end if;
  perform public._system_message(p_conv, me, 'member_left');
  if was_admin and not exists (select 1 from conversation_members where conversation_id = p_conv and role = 'admin') then
    update conversation_members set role = 'admin'
     where conversation_id = p_conv
       and user_id = (select user_id from conversation_members where conversation_id = p_conv order by joined_at limit 1);
  end if;
end $$;

create or replace function public.rename_group(p_conv uuid, p_title text)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  if char_length(trim(coalesce(p_title, ''))) not between 1 and 80 then raise exception 'bad_request'; end if;
  update conversations set title = trim(p_title) where id = p_conv and kind = 'group';
  perform public._system_message(p_conv, me, 'group_renamed');
end $$;

create or replace function public.send_message(
  p_conv uuid,
  p_kind public.message_kind default 'text',
  p_body text default null,
  p_media_path text default null,
  p_media_name text default null,
  p_media_size bigint default null,
  p_media_mime text default null,
  p_duration_ms int default null,
  p_latitude double precision default null,
  p_longitude double precision default null,
  p_reply_to uuid default null,
  p_forwarded boolean default false
)
returns public.messages language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); c conversations%rowtype; other uuid; msg messages%rowtype;
begin
  perform public.require_member(p_conv);
  select * into c from conversations where id = p_conv;
  if c.kind = 'direct' then
    select user_id into other from conversation_members where conversation_id = p_conv and user_id <> me;
    if other is null or public.is_blocked_between(me, other) then raise exception 'blocked'; end if;
  end if;
  if p_kind = 'system' then raise exception 'bad_request'; end if;
  if p_kind = 'text' and char_length(trim(coalesce(p_body, ''))) = 0 then raise exception 'bad_request'; end if;
  if p_kind in ('image', 'video', 'file', 'audio')
     and (p_media_path is null or p_media_path not like p_conv::text || '/%' or p_media_path like '%..%') then
    raise exception 'bad_request';
  end if;
  if p_kind = 'location' and (p_latitude is null or p_longitude is null
       or abs(p_latitude) > 90 or abs(p_longitude) > 180) then
    raise exception 'bad_request';
  end if;
  if p_reply_to is not null and not exists (select 1 from messages where id = p_reply_to and conversation_id = p_conv) then
    raise exception 'message_not_found';
  end if;

  insert into messages (conversation_id, sender_id, kind, body, media_path, media_name, media_size, media_mime,
                        duration_ms, latitude, longitude, reply_to, forwarded)
  values (p_conv, me, p_kind, nullif(trim(coalesce(p_body, '')), ''), p_media_path, p_media_name, p_media_size,
          p_media_mime, p_duration_ms, p_latitude, p_longitude, p_reply_to, coalesce(p_forwarded, false))
  returning * into msg;

  update conversations set last_message_at = msg.created_at where id = p_conv;
  update conversation_members set last_read_at = msg.created_at, last_delivered_at = msg.created_at
   where conversation_id = p_conv and user_id = me;
  return msg;
end $$;

-- p_for_everyone: sender only, within 2 days; otherwise hidden for me.
create or replace function public.delete_message(p_message uuid, p_for_everyone boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); m messages%rowtype;
begin
  select * into m from messages where id = p_message;
  if not found then raise exception 'message_not_found'; end if;
  perform public.require_member(m.conversation_id);
  if p_for_everyone then
    if m.sender_id is distinct from me or m.created_at < now() - interval '2 days' or m.kind = 'system' then
      raise exception 'cannot_delete';
    end if;
    update messages set deleted_at = now(), body = null, media_path = null, media_name = null,
                        media_size = null, media_mime = null, latitude = null, longitude = null
     where id = p_message;
  else
    insert into message_hides (user_id, message_id) values (me, p_message) on conflict do nothing;
  end if;
end $$;

create or replace function public.mark_conversation_read(p_conv uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  update conversation_members set last_read_at = now(), last_delivered_at = now()
   where conversation_id = p_conv and user_id = me;
end $$;

-- App opened / messages fetched: everything waiting has been delivered.
create or replace function public.mark_all_delivered()
returns void language sql security definer set search_path = public as $$
  update conversation_members set last_delivered_at = now() where user_id = auth.uid();
$$;

create or replace function public.pin_conversation(p_conv uuid, p_pin boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  update conversation_members set pinned_at = case when p_pin then now() end
   where conversation_id = p_conv and user_id = me;
end $$;

create or replace function public.mute_conversation(p_conv uuid, p_mute boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  update conversation_members set muted = p_mute where conversation_id = p_conv and user_id = me;
end $$;

create or replace function public.clear_conversation(p_conv uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_member(p_conv);
begin
  update conversation_members set cleared_at = now() where conversation_id = p_conv and user_id = me;
end $$;

create or replace function public.get_conversations()
returns table (
  id uuid, kind text, title text, avatar text, other_user_id uuid, other_status text,
  last_message_id uuid, last_kind text, last_body text, last_sender_id uuid, last_at timestamptz,
  last_deleted boolean, unread int, pinned_at timestamptz, muted boolean, role text, member_count int
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_uid();
begin
  return query
  select c.id, c.kind::text,
         case when c.kind = 'direct' then o.full_name else c.title end,
         case when c.kind = 'direct' then public.visible_avatar(o.id, me) end,
         o.id,
         case when c.kind = 'direct' then public.user_status(o.id, me) end,
         lm.id, lm.kind::text, case when lm.deleted_at is null then left(lm.body, 200) end,
         lm.sender_id, lm.created_at, lm.deleted_at is not null,
         (select count(*) from messages m2
           where m2.conversation_id = c.id and m2.created_at > cm.last_read_at
             and m2.sender_id is distinct from me and m2.deleted_at is null and m2.kind <> 'system'
             and m2.created_at > coalesce(cm.cleared_at, '-infinity'::timestamptz))::int,
         cm.pinned_at, cm.muted, cm.role,
         (select count(*) from conversation_members x where x.conversation_id = c.id)::int
  from conversation_members cm
  join conversations c on c.id = cm.conversation_id
  left join lateral (
    select u.id, u.full_name from conversation_members x join users u on u.id = x.user_id
     where x.conversation_id = c.id and x.user_id <> me limit 1
  ) o on c.kind = 'direct'
  left join lateral (
    select m.* from messages m
     where m.conversation_id = c.id
       and m.created_at > coalesce(cm.cleared_at, '-infinity'::timestamptz)
       and not exists (select 1 from message_hides h where h.message_id = m.id and h.user_id = me)
     order by m.created_at desc limit 1
  ) lm on true
  where cm.user_id = me and (c.kind = 'group' or lm.id is not null)
  order by cm.pinned_at desc nulls last, coalesce(lm.created_at, c.created_at) desc;
end $$;

create or replace function public.get_conversation(p_conv uuid)
returns table (
  id uuid, kind text, title text, avatar text, other_user_id uuid, other_status text,
  other_last_seen timestamptz, role text, pinned_at timestamptz, muted boolean, member_count int,
  others_read_at timestamptz, others_delivered_at timestamptz, can_send boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_member(p_conv);
begin
  return query
  select c.id, c.kind::text,
         case when c.kind = 'direct' then o.full_name else c.title end,
         case when c.kind = 'direct' then public.visible_avatar(o.id, me) end,
         o.id,
         case when c.kind = 'direct' then public.user_status(o.id, me) end,
         case when c.kind = 'direct' then public.visible_last_seen(o.id, me) end,
         cm.role, cm.pinned_at, cm.muted,
         (select count(*) from conversation_members x where x.conversation_id = c.id)::int,
         (select min(x.last_read_at) from conversation_members x where x.conversation_id = c.id and x.user_id <> me),
         (select min(x.last_delivered_at) from conversation_members x where x.conversation_id = c.id and x.user_id <> me),
         (c.kind = 'group' or (o.id is not null and not public.is_blocked_between(me, o.id)))
  from conversations c
  join conversation_members cm on cm.conversation_id = c.id and cm.user_id = me
  left join lateral (
    select u.id, u.full_name from conversation_members x join users u on u.id = x.user_id
     where x.conversation_id = c.id and x.user_id <> me limit 1
  ) o on c.kind = 'direct'
  where c.id = p_conv;
end $$;

create or replace function public.get_conversation_members(p_conv uuid)
returns table (user_id uuid, full_name text, username text, profile_image text, role text, status text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_member(p_conv);
begin
  return query
  select u.id, u.full_name, u.username::text, public.visible_avatar(u.id, me), m.role, public.user_status(u.id, me)
  from conversation_members m join users u on u.id = m.user_id
  where m.conversation_id = p_conv
  order by (m.role = 'admin') desc, u.full_name;
end $$;

create or replace function public.get_messages(p_conv uuid, p_before timestamptz default null, p_limit int default 50)
returns table (
  id uuid, conversation_id uuid, sender_id uuid, sender_name text, kind text, body text,
  media_path text, media_name text, media_size bigint, media_mime text, duration_ms int,
  latitude double precision, longitude double precision, reply_to uuid, reply_kind text, reply_body text,
  reply_sender_name text, forwarded boolean, deleted boolean, created_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_member(p_conv); cleared timestamptz;
begin
  select cm.cleared_at into cleared from conversation_members cm where cm.conversation_id = p_conv and cm.user_id = me;
  return query
  select m.id, m.conversation_id, m.sender_id, su.full_name, m.kind::text, m.body,
         m.media_path, m.media_name, m.media_size, m.media_mime, m.duration_ms,
         m.latitude, m.longitude, m.reply_to, r.kind::text,
         case when r.deleted_at is null then left(r.body, 200) end, ru.full_name,
         m.forwarded, m.deleted_at is not null, m.created_at
  from messages m
  left join users su on su.id = m.sender_id
  left join messages r on r.id = m.reply_to
  left join users ru on ru.id = r.sender_id
  where m.conversation_id = p_conv
    and m.created_at > coalesce(cleared, '-infinity'::timestamptz)
    and (p_before is null or m.created_at < p_before)
    and not exists (select 1 from message_hides h where h.message_id = m.id and h.user_id = me)
  order by m.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

create or replace function public.search_messages(q text, p_conv uuid default null)
returns table (id uuid, conversation_id uuid, conversation_title text, sender_name text, body text,
               created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me uuid := public.require_uid(); term text := trim(coalesce(q, '')); esc text;
begin
  if char_length(term) < 2 then return; end if;
  esc := replace(replace(replace(term, '\', '\\'), '%', '\%'), '_', '\_');
  return query
  select m.id, m.conversation_id,
         case when c.kind = 'direct' then
           (select u.full_name from conversation_members x join users u on u.id = x.user_id
             where x.conversation_id = c.id and x.user_id <> me limit 1)
         else c.title end,
         su.full_name, left(m.body, 300), m.created_at
  from messages m
  join conversation_members cm on cm.conversation_id = m.conversation_id and cm.user_id = me
  join conversations c on c.id = m.conversation_id
  left join users su on su.id = m.sender_id
  where (p_conv is null or m.conversation_id = p_conv)
    and m.deleted_at is null and m.kind <> 'system'
    and m.body ilike '%' || esc || '%'
    and m.created_at > coalesce(cm.cleared_at, '-infinity'::timestamptz)
    and not exists (select 1 from message_hides h where h.message_id = m.id and h.user_id = me)
  order by m.created_at desc
  limit 50;
end $$;

revoke execute on function public.require_member(uuid) from anon;

-- =====================================================================
-- Calls: "add participant" turns a 1:1 call into a group room
-- =====================================================================
alter table public.calls add column upgraded_room_id uuid references public.group_rooms(id) on delete set null;

create or replace function public.upgrade_call(p_call_id uuid, p_name text, p_invitees uuid[])
returns public.group_rooms language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); c calls%rowtype; other uuid; r group_rooms%rowtype;
begin
  select * into c from calls where id = p_call_id for update;
  if not found or (c.caller_id <> me and c.receiver_id <> me) then raise exception 'call_not_found'; end if;
  if c.call_status <> 'accepted' then raise exception 'call_not_ringing'; end if;
  other := case when c.caller_id = me then c.receiver_id else c.caller_id end;
  if coalesce(array_length(p_invitees, 1), 0) > 8 then raise exception 'too_many_invitees'; end if;
  r := public.create_room(coalesce(nullif(trim(p_name), ''), 'Asim Call'), c.call_type,
                          array[other] || coalesce(p_invitees, '{}'));
  update calls set upgraded_room_id = r.id, call_status = 'ended', end_time = now(),
                   duration = greatest(0, extract(epoch from (now() - start_time))::int)
   where id = c.id;
  perform public.finalize_call_history(c.id);
  return r;
end $$;

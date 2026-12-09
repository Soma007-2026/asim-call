-- =====================================================================
-- Asim Call | عاصم كول — initial schema
-- Tables: users, contacts, friend_requests, blocked_users, user_devices,
--         calls, call_history, group_rooms, room_invites,
--         group_participants, notifications
-- All tables have Row Level Security enabled. Privileged state changes
-- (calls, rooms, capacity) go through SECURITY DEFINER functions or
-- Edge Functions using the service role, never direct client writes.
-- =====================================================================

create extension if not exists pgcrypto;
create extension if not exists citext;

-- ---------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------
create type public.call_type as enum ('audio', 'video');
create type public.call_status as enum ('ringing', 'accepted', 'rejected', 'missed', 'cancelled', 'ended', 'failed');
create type public.call_result as enum ('answered', 'missed', 'rejected', 'cancelled', 'failed');
create type public.call_direction as enum ('incoming', 'outgoing', 'group');
create type public.room_status as enum ('active', 'ended');
create type public.participant_status as enum ('joined', 'left', 'removed');
create type public.friend_request_status as enum ('pending', 'accepted', 'declined');
create type public.privacy_level as enum ('everyone', 'friends', 'nobody');
create type public.notification_type as enum (
  'incoming_audio_call', 'incoming_video_call', 'group_call', 'room_invite',
  'missed_call', 'friend_request', 'friend_accepted'
);

-- ---------------------------------------------------------------------
-- Users (public profile, 1:1 with auth.users)
-- ---------------------------------------------------------------------
create table public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (char_length(full_name) between 2 and 80),
  username citext not null unique
    check (username ~ '^[a-zA-Z0-9_.]{3,24}$'),
  email citext not null unique,
  profile_image text,
  online_status boolean not null default false,
  last_seen timestamptz,
  show_online_status public.privacy_level not null default 'everyone',
  who_can_call public.privacy_level not null default 'everyone',
  allow_email_search boolean not null default true,
  notify_calls boolean not null default true,
  notify_social boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Create the profile automatically when an auth user signs up.
-- full_name / username come from signUp(data: {...}).
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_username text := coalesce(new.raw_user_meta_data->>'username', 'user_' || substr(new.id::text, 1, 8));
begin
  insert into public.users (id, full_name, username, email, profile_image)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), v_username),
    v_username,
    new.email,
    new.raw_user_meta_data->>'profile_image'
  );
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_auth_user();

-- Keep email in sync if the user changes it through Supabase Auth.
create or replace function public.handle_auth_user_email_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.email is distinct from old.email then
    update public.users set email = new.email where id = new.id;
  end if;
  return new;
end $$;

create trigger on_auth_user_email_changed
  after update of email on auth.users
  for each row execute function public.handle_auth_user_email_change();

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

create trigger users_touch before update on public.users
  for each row execute function public.touch_updated_at();

-- Users may not change their own id/email/created_at through the API.
create or replace function public.users_guard_columns()
returns trigger language plpgsql as $$
begin
  if auth.role() = 'authenticated' then
    new.id := old.id;
    new.email := old.email;
    new.created_at := old.created_at;
  end if;
  return new;
end $$;

create trigger users_guard before update on public.users
  for each row execute function public.users_guard_columns();

-- Username availability check usable before sign-up (anon).
create or replace function public.is_username_available(p_username text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.users where username = p_username::citext);
$$;
grant execute on function public.is_username_available(text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- Blocking
-- ---------------------------------------------------------------------
create table public.blocked_users (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  blocked_user_id uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, blocked_user_id),
  check (user_id <> blocked_user_id)
);

create or replace function public.is_blocked_between(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.blocked_users
    where (user_id = a and blocked_user_id = b) or (user_id = b and blocked_user_id = a)
  );
$$;

-- ---------------------------------------------------------------------
-- Contacts (personal address book, one-directional)
-- ---------------------------------------------------------------------
create table public.contacts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  contact_user_id uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (user_id, contact_user_id),
  check (user_id <> contact_user_id)
);

-- ---------------------------------------------------------------------
-- Friend requests / friendships
-- ---------------------------------------------------------------------
create table public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.users(id) on delete cascade,
  receiver_id uuid not null references public.users(id) on delete cascade,
  status public.friend_request_status not null default 'pending',
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (sender_id <> receiver_id)
);
-- Only one request per unordered pair.
create unique index friend_requests_pair_uidx
  on public.friend_requests (least(sender_id, receiver_id), greatest(sender_id, receiver_id));

create or replace function public.are_friends(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.friend_requests
    where status = 'accepted'
      and ((sender_id = a and receiver_id = b) or (sender_id = b and receiver_id = a))
  );
$$;

-- ---------------------------------------------------------------------
-- Devices (push tokens). One row per device token.
-- ---------------------------------------------------------------------
create table public.user_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  platform text not null check (platform in ('android', 'ios')),
  fcm_token text,
  voip_token text,
  updated_at timestamptz not null default now(),
  unique (fcm_token),
  unique (voip_token)
);

-- ---------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  notification_type public.notification_type not null,
  message text not null,
  actor_id uuid references public.users(id) on delete set null,
  payload jsonb not null default '{}'::jsonb,
  read_status boolean not null default false,
  created_at timestamptz not null default now()
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

-- ---------------------------------------------------------------------
-- 1:1 calls
-- ---------------------------------------------------------------------
create table public.calls (
  id uuid primary key default gen_random_uuid(),
  caller_id uuid not null references public.users(id) on delete cascade,
  receiver_id uuid not null references public.users(id) on delete cascade,
  call_type public.call_type not null,
  call_status public.call_status not null default 'ringing',
  livekit_room text not null unique,
  created_at timestamptz not null default now(),
  start_time timestamptz,
  end_time timestamptz,
  duration integer not null default 0, -- seconds
  check (caller_id <> receiver_id)
);
create index calls_receiver_idx on public.calls (receiver_id, created_at desc);
create index calls_caller_idx on public.calls (caller_id, created_at desc);

-- ---------------------------------------------------------------------
-- Group rooms
-- ---------------------------------------------------------------------
create table public.group_rooms (
  id uuid primary key default gen_random_uuid(),
  room_name text not null check (char_length(room_name) between 1 and 60),
  room_code text not null unique,
  invite_token text not null default encode(gen_random_bytes(18), 'hex'),
  invite_expires_at timestamptz not null default now() + interval '24 hours',
  creator_id uuid not null references public.users(id) on delete cascade,
  admin_id uuid references public.users(id) on delete set null,
  call_type public.call_type not null default 'video',
  max_participants integer not null default 10 check (max_participants between 2 and 10),
  current_participants integer not null default 0 check (current_participants >= 0 and current_participants <= 10),
  room_status public.room_status not null default 'active',
  created_at timestamptz not null default now(),
  ended_at timestamptz
);

create table public.room_invites (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.group_rooms(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  invited_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (room_id, user_id)
);

create table public.group_participants (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.group_rooms(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  -- clock_timestamp: distinct even inside one transaction (admin hand-over order)
  joined_at timestamptz not null default clock_timestamp(),
  heartbeat_at timestamptz,         -- refreshed every ~30 s by the client while connected
  left_at timestamptz,
  participant_status public.participant_status not null default 'joined',
  muted_by_admin boolean not null default false
);
-- A user holds at most one active seat per room (multiple devices share it).
create unique index group_participants_active_uidx
  on public.group_participants (room_id, user_id) where participant_status = 'joined';
create index group_participants_room_idx on public.group_participants (room_id);

-- ---------------------------------------------------------------------
-- Call history (per-user log; written only by server functions)
-- ---------------------------------------------------------------------
create table public.call_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  call_id uuid references public.calls(id) on delete set null,
  room_id uuid references public.group_rooms(id) on delete set null,
  peer_user_id uuid references public.users(id) on delete set null,
  direction public.call_direction not null,
  call_type public.call_type not null,
  call_result public.call_result not null,
  duration integer not null default 0,
  created_at timestamptz not null default now()
);
create index call_history_user_idx on public.call_history (user_id, created_at desc);
-- one history row per user per 1:1 call
create unique index call_history_call_uidx on public.call_history (user_id, call_id) where call_id is not null;

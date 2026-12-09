-- =====================================================================
-- Asim Call — Row Level Security, column privileges, realtime, storage
-- =====================================================================

alter table public.users              enable row level security;
alter table public.contacts           enable row level security;
alter table public.friend_requests    enable row level security;
alter table public.blocked_users      enable row level security;
alter table public.user_devices       enable row level security;
alter table public.notifications      enable row level security;
alter table public.calls              enable row level security;
alter table public.call_history       enable row level security;
alter table public.group_rooms        enable row level security;
alter table public.room_invites       enable row level security;
alter table public.group_participants enable row level security;

-- Nothing is readable by anonymous visitors.
revoke all on all tables in schema public from anon;

-- ---------------------------------------------------------------------
-- users: everybody signed-in can read public columns; email is hidden
-- by column privileges. Only the owner may update their own row, and
-- only the editable columns.
-- ---------------------------------------------------------------------
revoke all on public.users from authenticated;
grant select (id, full_name, username, profile_image, created_at) on public.users to authenticated;
grant update (full_name, username, profile_image, show_online_status, who_can_call,
              allow_email_search, notify_calls, notify_social) on public.users to authenticated;

create policy users_select on public.users for select to authenticated
  using (not public.is_blocked_between(id, auth.uid()) or id = auth.uid());
create policy users_update_own on public.users for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Owner reads their own full row (email, privacy settings) through this.
create or replace function public.get_my_profile()
returns setof public.users language sql stable security definer set search_path = public as $$
  select * from public.users where id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- contacts: own rows only
-- ---------------------------------------------------------------------
revoke all on public.contacts from authenticated;
grant select, insert, delete on public.contacts to authenticated;
create policy contacts_select on public.contacts for select to authenticated using (user_id = auth.uid());
create policy contacts_insert on public.contacts for insert to authenticated
  with check (user_id = auth.uid() and not public.is_blocked_between(user_id, contact_user_id));
create policy contacts_delete on public.contacts for delete to authenticated using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- friend_requests: read the ones I'm part of; writes only via RPC
-- ---------------------------------------------------------------------
revoke all on public.friend_requests from authenticated;
grant select on public.friend_requests to authenticated;
create policy fr_select on public.friend_requests for select to authenticated
  using (sender_id = auth.uid() or receiver_id = auth.uid());

-- ---------------------------------------------------------------------
-- blocked_users: own rows
-- ---------------------------------------------------------------------
revoke all on public.blocked_users from authenticated;
grant select, insert, delete on public.blocked_users to authenticated;
create policy blocked_select on public.blocked_users for select to authenticated using (user_id = auth.uid());
create policy blocked_insert on public.blocked_users for insert to authenticated with check (user_id = auth.uid());
create policy blocked_delete on public.blocked_users for delete to authenticated using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- user_devices: own rows
-- ---------------------------------------------------------------------
revoke all on public.user_devices from authenticated;
grant select, insert, update, delete on public.user_devices to authenticated;
create policy devices_all on public.user_devices for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Register / refresh a device token; a token moves to the current user
-- if the phone changes account.
create or replace function public.register_device(p_platform text, p_fcm text, p_voip text default null)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if p_fcm is not null then
    delete from user_devices where fcm_token = p_fcm and user_id <> me;
  end if;
  if p_voip is not null then
    delete from user_devices where voip_token = p_voip and user_id <> me;
  end if;
  if p_fcm is not null and exists (select 1 from user_devices where fcm_token = p_fcm) then
    update user_devices set voip_token = coalesce(p_voip, voip_token), platform = p_platform, updated_at = now()
     where fcm_token = p_fcm;
  elsif p_voip is not null and exists (select 1 from user_devices where voip_token = p_voip) then
    update user_devices set fcm_token = coalesce(p_fcm, fcm_token), platform = p_platform, updated_at = now()
     where voip_token = p_voip;
  else
    insert into user_devices (user_id, platform, fcm_token, voip_token) values (me, p_platform, p_fcm, p_voip);
  end if;
end $$;

create or replace function public.unregister_device(p_fcm text, p_voip text default null)
returns void language sql security definer set search_path = public as $$
  delete from user_devices
   where user_id = auth.uid()
     and ((p_fcm is not null and fcm_token = p_fcm) or (p_voip is not null and voip_token = p_voip));
$$;

-- ---------------------------------------------------------------------
-- notifications: read own, mark read, delete own
-- ---------------------------------------------------------------------
revoke all on public.notifications from authenticated;
grant select, delete on public.notifications to authenticated;
grant update (read_status) on public.notifications to authenticated;
create policy notif_select on public.notifications for select to authenticated using (user_id = auth.uid());
create policy notif_update on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notif_delete on public.notifications for delete to authenticated using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- calls: participants may read; all writes through RPC / Edge Functions
-- ---------------------------------------------------------------------
revoke all on public.calls from authenticated;
grant select on public.calls to authenticated;
create policy calls_select on public.calls for select to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid());

-- ---------------------------------------------------------------------
-- call_history: own rows, read + delete (clear history)
-- ---------------------------------------------------------------------
revoke all on public.call_history from authenticated;
grant select, delete on public.call_history to authenticated;
create policy history_select on public.call_history for select to authenticated using (user_id = auth.uid());
create policy history_delete on public.call_history for delete to authenticated using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- group_rooms: visible to creator, admin, invitees and participants.
-- invite_token is NOT selectable (use get_room_invite()).
-- ---------------------------------------------------------------------
create or replace function public.is_room_member(p_room uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from group_rooms g where g.id = p_room and (g.creator_id = auth.uid() or g.admin_id = auth.uid()))
      or exists (select 1 from room_invites i where i.room_id = p_room and i.user_id = auth.uid())
      or exists (select 1 from group_participants p where p.room_id = p_room and p.user_id = auth.uid());
$$;

revoke all on public.group_rooms from authenticated;
grant select (id, room_name, room_code, creator_id, admin_id, call_type, max_participants,
              current_participants, room_status, created_at, ended_at, invite_expires_at)
  on public.group_rooms to authenticated;
create policy rooms_select on public.group_rooms for select to authenticated
  using (public.is_room_member(id));

revoke all on public.room_invites from authenticated;
grant select on public.room_invites to authenticated;
create policy invites_select on public.room_invites for select to authenticated
  using (user_id = auth.uid() or public.is_room_member(room_id));

revoke all on public.group_participants from authenticated;
grant select on public.group_participants to authenticated;
create policy participants_select on public.group_participants for select to authenticated
  using (public.is_room_member(room_id));

-- ---------------------------------------------------------------------
-- Realtime (postgres_changes respects RLS)
-- ---------------------------------------------------------------------
alter publication supabase_realtime add table public.calls;
alter publication supabase_realtime add table public.notifications;
alter publication supabase_realtime add table public.group_participants;
-- group_rooms is not published: it uses column privileges (hidden invite
-- token); clients watch group_participants and re-fetch the room instead.
alter publication supabase_realtime add table public.friend_requests;

-- ---------------------------------------------------------------------
-- Storage: avatars bucket. Public read; each user writes only into
-- the folder named after their own id:  avatars/<uid>/<file>
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy avatars_read on storage.objects for select
  using (bucket_id = 'avatars');
create policy avatars_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

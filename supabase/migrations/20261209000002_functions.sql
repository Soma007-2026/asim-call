-- =====================================================================
-- Asim Call — business logic (SECURITY DEFINER RPCs)
-- Every function re-checks auth.uid() and permissions itself.
-- =====================================================================

-- Helpers --------------------------------------------------------------

create or replace function public.require_uid()
returns uuid language plpgsql stable as $$
declare v uuid := auth.uid();
begin
  if v is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  return v;
end $$;

-- Unverified accounts may not place or join calls.
create or replace function public.require_verified()
returns uuid language plpgsql stable security definer set search_path = public, auth as $$
declare v uuid := public.require_uid(); ok boolean;
begin
  select email_confirmed_at is not null into ok from auth.users where id = v;
  if not coalesce(ok, false) then
    raise exception 'email_not_verified' using errcode = 'P0001';
  end if;
  return v;
end $$;

-- Online status as seen by `viewer` (respects privacy). The app refreshes
-- last_seen every minute while in the foreground, so a crashed / killed app
-- shows as offline after 3 minutes even if it never sent "offline".
create or replace function public.visible_online(target uuid, viewer uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when not coalesce(u.online_status and u.last_seen > now() - interval '3 minutes', false) then false
    when u.id = viewer then true
    when public.is_blocked_between(target, viewer) then false
    when u.show_online_status = 'everyone' then true
    when u.show_online_status = 'friends' and public.are_friends(target, viewer) then true
    else false
  end
  from public.users u where u.id = target;
$$;

-- Users / search -------------------------------------------------------

-- Search by username (prefix, case-insensitive) or by exact email.
-- Email is matched but never returned.
create or replace function public.search_users(q text)
returns table (
  id uuid, full_name text, username text, profile_image text,
  online_status boolean, is_friend boolean, is_contact boolean,
  request_status text, request_outgoing boolean
)
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.require_uid(); term text := trim(coalesce(q, ''));
begin
  if char_length(term) < 2 then return; end if;
  return query
  select u.id, u.full_name, u.username::text, u.profile_image,
         public.visible_online(u.id, me),
         public.are_friends(u.id, me),
         exists (select 1 from contacts c where c.user_id = me and c.contact_user_id = u.id),
         fr.status::text,
         (fr.sender_id = me)
  from users u
  left join friend_requests fr
    on least(fr.sender_id, fr.receiver_id) = least(u.id, me)
   and greatest(fr.sender_id, fr.receiver_id) = greatest(u.id, me)
  where u.id <> me
    and not public.is_blocked_between(u.id, me)
    and (
      u.username ilike replace(replace(term, '%', ''), '_', '\_') || '%'
      or (u.allow_email_search and position('@' in term) > 0 and u.email = term::citext)
    )
  order by u.username
  limit 30;
end $$;

create or replace function public.get_profile(target uuid)
returns table (
  id uuid, full_name text, username text, profile_image text,
  online_status boolean, last_seen timestamptz, is_friend boolean, is_contact boolean,
  is_blocked boolean, request_id uuid, request_status text, request_outgoing boolean
)
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  return query
  select u.id, u.full_name, u.username::text, u.profile_image,
         public.visible_online(u.id, me),
         case when u.id = me or u.show_online_status = 'everyone'
                   or (u.show_online_status = 'friends' and public.are_friends(u.id, me))
              then u.last_seen end,
         public.are_friends(u.id, me),
         exists (select 1 from contacts c where c.user_id = me and c.contact_user_id = u.id),
         exists (select 1 from blocked_users b where b.user_id = me and b.blocked_user_id = u.id),
         fr.id, fr.status::text, (fr.sender_id = me)
  from users u
  left join friend_requests fr
    on least(fr.sender_id, fr.receiver_id) = least(u.id, me)
   and greatest(fr.sender_id, fr.receiver_id) = greatest(u.id, me)
  where u.id = target
    and (u.id = me or not exists (select 1 from blocked_users b where b.user_id = u.id and b.blocked_user_id = me));
end $$;

create or replace function public.get_friends()
returns table (id uuid, full_name text, username text, profile_image text, online_status boolean)
language sql stable security definer set search_path = public as $$
  select u.id, u.full_name, u.username::text, u.profile_image, public.visible_online(u.id, auth.uid())
  from friend_requests fr
  join users u on u.id = case when fr.sender_id = auth.uid() then fr.receiver_id else fr.sender_id end
  where fr.status = 'accepted'
    and (fr.sender_id = auth.uid() or fr.receiver_id = auth.uid())
    and not public.is_blocked_between(u.id, auth.uid())
  order by u.full_name;
$$;

create or replace function public.get_contacts()
returns table (id uuid, full_name text, username text, profile_image text, online_status boolean, is_friend boolean)
language sql stable security definer set search_path = public as $$
  select u.id, u.full_name, u.username::text, u.profile_image,
         public.visible_online(u.id, auth.uid()), public.are_friends(u.id, auth.uid())
  from contacts c join users u on u.id = c.contact_user_id
  where c.user_id = auth.uid() and not public.is_blocked_between(u.id, auth.uid())
  order by u.full_name;
$$;

create or replace function public.set_online(p_online boolean)
returns void language sql security definer set search_path = public as $$
  update users set online_status = p_online, last_seen = now() where id = auth.uid();
$$;

-- Friends --------------------------------------------------------------

create or replace function public.send_friend_request(target uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); rid uuid; existing friend_requests%rowtype; my_name text;
begin
  if target = me then raise exception 'cannot_friend_self'; end if;
  if public.is_blocked_between(me, target) then raise exception 'blocked'; end if;
  select * into existing from friend_requests
   where least(sender_id, receiver_id) = least(me, target)
     and greatest(sender_id, receiver_id) = greatest(me, target);
  select full_name into my_name from users where id = me;

  if found then
    if existing.status = 'accepted' then return existing.id; end if;
    -- they already asked me: accept instead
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

create or replace function public.respond_friend_request(p_request_id uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); r friend_requests%rowtype; my_name text;
begin
  select * into r from friend_requests where id = p_request_id for update;
  if not found or r.receiver_id <> me or r.status <> 'pending' then
    raise exception 'request_not_found';
  end if;
  update friend_requests
     set status = case when p_accept then 'accepted'::friend_request_status else 'declined'::friend_request_status end,
         responded_at = now()
   where id = p_request_id;
  if p_accept then
    select full_name into my_name from users where id = me;
    insert into contacts (user_id, contact_user_id) values (me, r.sender_id), (r.sender_id, me)
      on conflict do nothing;
    insert into notifications (user_id, notification_type, message, actor_id, payload)
    values (r.sender_id, 'friend_accepted', my_name, me, jsonb_build_object('request_id', r.id));
  end if;
  update notifications set read_status = true
   where user_id = me and notification_type = 'friend_request' and payload->>'request_id' = p_request_id::text;
end $$;

create or replace function public.remove_friend(target uuid)
returns void language sql security definer set search_path = public as $$
  delete from friend_requests
   where least(sender_id, receiver_id) = least(auth.uid(), target)
     and greatest(sender_id, receiver_id) = greatest(auth.uid(), target);
$$;

create or replace function public.block_user(target uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if target = me then raise exception 'cannot_block_self'; end if;
  insert into blocked_users (user_id, blocked_user_id) values (me, target) on conflict do nothing;
  delete from friend_requests
   where least(sender_id, receiver_id) = least(me, target)
     and greatest(sender_id, receiver_id) = greatest(me, target);
  delete from contacts where (user_id = me and contact_user_id = target);
end $$;

create or replace function public.get_blocked_users()
returns table (id uuid, full_name text, username text, profile_image text)
language sql stable security definer set search_path = public as $$
  select u.id, u.full_name, u.username::text, u.profile_image
  from blocked_users b join users u on u.id = b.blocked_user_id
  where b.user_id = auth.uid() order by u.full_name;
$$;

-- 1:1 calls ------------------------------------------------------------

-- Write the per-user history rows for a finished 1:1 call (idempotent).
create or replace function public.finalize_call_history(p_call_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare c calls%rowtype; caller_res call_result; receiver_res call_result;
begin
  select * into c from calls where id = p_call_id;
  if not found then return; end if;
  case c.call_status
    when 'ended' then caller_res := 'answered'; receiver_res := 'answered';
    when 'rejected' then caller_res := 'rejected'; receiver_res := 'rejected';
    when 'missed' then caller_res := 'missed'; receiver_res := 'missed';
    when 'cancelled' then caller_res := 'cancelled'; receiver_res := 'missed';
    when 'failed' then caller_res := 'failed'; receiver_res := 'failed';
    else return;
  end case;
  insert into call_history (user_id, call_id, peer_user_id, direction, call_type, call_result, duration, created_at)
  values (c.caller_id, c.id, c.receiver_id, 'outgoing', c.call_type, caller_res, c.duration, c.created_at),
         (c.receiver_id, c.id, c.caller_id, 'incoming', c.call_type, receiver_res, c.duration, c.created_at)
  on conflict do nothing;
  if receiver_res = 'missed' then
    insert into notifications (user_id, notification_type, message, actor_id, payload)
    select c.receiver_id, 'missed_call', u.full_name, c.caller_id,
           jsonb_build_object('call_id', c.id, 'call_type', c.call_type)
    from users u where u.id = c.caller_id;
  end if;
end $$;

-- Calls left ringing longer than 60 s become missed.
create or replace function public.expire_stale_calls()
returns void language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in
    update calls set call_status = 'missed', end_time = now()
     where call_status = 'ringing' and created_at < now() - interval '60 seconds'
    returning id
  loop
    perform public.finalize_call_history(r.id);
  end loop;
  -- accepted calls nobody ended (app crash) are closed after 6 h
  for r in
    update calls set call_status = 'ended', end_time = now(),
                     duration = extract(epoch from (now() - start_time))::int
     where call_status = 'accepted' and start_time < now() - interval '6 hours'
    returning id
  loop
    perform public.finalize_call_history(r.id);
  end loop;
end $$;

create or replace function public.create_call(p_receiver uuid, p_type call_type)
returns calls language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); rcv users%rowtype; c calls%rowtype; new_id uuid := gen_random_uuid();
begin
  perform public.expire_stale_calls();
  if p_receiver = me then raise exception 'cannot_call_self'; end if;
  select * into rcv from users where id = p_receiver;
  if not found then raise exception 'user_not_found'; end if;
  if public.is_blocked_between(me, p_receiver) then raise exception 'blocked'; end if;
  if rcv.who_can_call = 'nobody'
     or (rcv.who_can_call = 'friends' and not public.are_friends(me, p_receiver)) then
    raise exception 'calls_not_allowed';
  end if;
  if exists (select 1 from calls where call_status in ('ringing', 'accepted')
             and (caller_id = p_receiver or receiver_id = p_receiver)) then
    raise exception 'user_busy';
  end if;
  -- close any call of mine still hanging
  update calls set call_status = 'cancelled', end_time = now()
   where call_status = 'ringing' and caller_id = me;

  insert into calls (id, caller_id, receiver_id, call_type, livekit_room)
  values (new_id, me, p_receiver, p_type, 'call_' || replace(new_id::text, '-', ''))
  returning * into c;
  return c;
end $$;

create or replace function public.answer_call(p_call_id uuid, p_accept boolean)
returns calls language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); c calls%rowtype;
begin
  select * into c from calls where id = p_call_id for update;
  if not found or c.receiver_id <> me then raise exception 'call_not_found'; end if;
  if c.call_status <> 'ringing' then raise exception 'call_not_ringing'; end if;
  if c.created_at < now() - interval '60 seconds' then
    update calls set call_status = 'missed', end_time = now() where id = c.id returning * into c;
    perform public.finalize_call_history(c.id);
    raise exception 'call_expired';
  end if;
  if p_accept then
    update calls set call_status = 'accepted', start_time = now() where id = c.id returning * into c;
  else
    update calls set call_status = 'rejected', end_time = now() where id = c.id returning * into c;
    perform public.finalize_call_history(c.id);
  end if;
  return c;
end $$;

-- Ends / cancels a call. Either party may call it.
create or replace function public.end_call(p_call_id uuid)
returns calls language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); c calls%rowtype;
begin
  select * into c from calls where id = p_call_id for update;
  if not found or (c.caller_id <> me and c.receiver_id <> me) then raise exception 'call_not_found'; end if;
  if c.call_status = 'ringing' then
    update calls set call_status = case when me = c.caller_id then 'cancelled'::call_status else 'rejected'::call_status end,
                     end_time = now()
     where id = c.id returning * into c;
  elsif c.call_status = 'accepted' then
    update calls set call_status = 'ended', end_time = now(),
                     duration = greatest(0, extract(epoch from (now() - start_time))::int)
     where id = c.id returning * into c;
  else
    return c; -- already finished
  end if;
  perform public.finalize_call_history(c.id);
  return c;
end $$;

-- Group rooms ----------------------------------------------------------

create or replace function public.gen_room_code()
returns text language plpgsql as $$
declare code text; alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  loop
    code := '';
    for i in 1..8 loop
      code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from group_rooms where room_code = code);
  end loop;
  return code;
end $$;

-- A participant row counts as an occupied seat while its heartbeat is fresh.
create or replace function public.room_active_count(p_room uuid)
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from group_participants
   where room_id = p_room and participant_status = 'joined';
$$;

-- Releases seats whose client stopped sending heartbeats (crash, lost network).
create or replace function public.room_release_stale(p_room uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update group_participants
     set participant_status = 'left', left_at = now()
   where room_id = p_room and participant_status = 'joined'
     and coalesce(heartbeat_at, joined_at) < now() - interval '90 seconds';
end $$;

create or replace function public.create_room(p_name text, p_type call_type, p_invitees uuid[] default '{}')
returns group_rooms language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); r group_rooms%rowtype; inv uuid; my_name text;
begin
  if coalesce(array_length(p_invitees, 1), 0) > 9 then raise exception 'too_many_invitees'; end if;
  insert into group_rooms (room_name, room_code, creator_id, admin_id, call_type)
  values (trim(p_name), public.gen_room_code(), me, me, p_type)
  returning * into r;
  select full_name into my_name from users where id = me;
  foreach inv in array coalesce(p_invitees, '{}') loop
    if inv <> me and not public.is_blocked_between(me, inv) then
      insert into room_invites (room_id, user_id, invited_by) values (r.id, inv, me) on conflict do nothing;
      insert into notifications (user_id, notification_type, message, actor_id, payload)
      values (inv, 'room_invite', my_name, me,
              jsonb_build_object('room_id', r.id, 'room_name', r.room_name, 'room_code', r.room_code, 'call_type', r.call_type));
    end if;
  end loop;
  return r;
end $$;

create or replace function public.invite_to_room(p_room uuid, p_invitees uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); r group_rooms%rowtype; inv uuid; my_name text;
begin
  select * into r from group_rooms where id = p_room;
  if not found or r.room_status <> 'active' then raise exception 'room_not_found'; end if;
  if not exists (select 1 from group_participants where room_id = p_room and user_id = me and participant_status = 'joined')
     and r.admin_id <> me then
    raise exception 'not_room_member';
  end if;
  select full_name into my_name from users where id = me;
  foreach inv in array coalesce(p_invitees, '{}') loop
    if inv <> me and not public.is_blocked_between(me, inv) then
      insert into room_invites (room_id, user_id, invited_by) values (r.id, inv, me) on conflict do nothing;
      insert into notifications (user_id, notification_type, message, actor_id, payload)
      values (inv, 'room_invite', my_name, me,
              jsonb_build_object('room_id', r.id, 'room_name', r.room_name, 'room_code', r.room_code, 'call_type', r.call_type));
    end if;
  end loop;
end $$;

-- Invite link (room code + secret token). Members only.
create or replace function public.get_room_invite(p_room uuid)
returns table (room_code text, invite_token text, invite_expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if not exists (select 1 from group_rooms g where g.id = p_room and (g.admin_id = me or g.creator_id = me))
     and not exists (select 1 from group_participants p where p.room_id = p_room and p.user_id = me and p.participant_status = 'joined') then
    raise exception 'not_room_member';
  end if;
  return query select g.room_code, g.invite_token, g.invite_expires_at from group_rooms g where g.id = p_room;
end $$;

-- Admin: new link, old one stops working.
create or replace function public.reset_room_invite(p_room uuid, p_valid_hours int default 24)
returns table (room_code text, invite_token text, invite_expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  if not exists (select 1 from group_rooms g where g.id = p_room and g.admin_id = me) then
    raise exception 'not_room_admin';
  end if;
  return query
  update group_rooms g
     set invite_token = encode(gen_random_bytes(18), 'hex'),
         invite_expires_at = now() + make_interval(hours => greatest(1, least(p_valid_hours, 168)))
   where g.id = p_room
  returning g.room_code, g.invite_token, g.invite_expires_at;
end $$;

-- Preview a room before joining (by code + token, or by invitation).
create or replace function public.preview_room(p_code text, p_token text default null)
returns table (id uuid, room_name text, call_type call_type, current_participants int,
               max_participants int, room_status room_status, creator_name text, authorized boolean)
language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid();
begin
  return query
  select g.id, g.room_name, g.call_type, public.room_active_count(g.id), g.max_participants, g.room_status,
         u.full_name,
         (g.creator_id = me or g.admin_id = me
          or exists (select 1 from room_invites i where i.room_id = g.id and i.user_id = me)
          or (p_token is not null and g.invite_token = p_token and g.invite_expires_at > now()))
  from group_rooms g join users u on u.id = g.creator_id
  where g.room_code = upper(trim(p_code));
end $$;

-- THE capacity gate. Row lock on the room serialises concurrent joins
-- (any number of devices / requests at the same moment), so the 11th
-- join can never slip through.
create or replace function public.join_room(p_room uuid, p_token text default null)
returns group_rooms language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_verified(); r group_rooms%rowtype; cnt int; already boolean;
begin
  select * into r from group_rooms where id = p_room for update;
  if not found then raise exception 'room_not_found'; end if;
  if r.room_status <> 'active' then raise exception 'room_ended'; end if;

  if not (r.creator_id = me or r.admin_id = me
          or exists (select 1 from room_invites i where i.room_id = r.id and i.user_id = me)
          or (p_token is not null and r.invite_token = p_token and r.invite_expires_at > now())) then
    raise exception 'not_authorized_for_room';
  end if;
  -- removed by the admin → may only come back if invited again afterwards
  if exists (select 1 from group_participants gp where gp.room_id = r.id and gp.user_id = me
             and gp.participant_status = 'removed'
             and not exists (select 1 from room_invites i where i.room_id = r.id and i.user_id = me
                             and i.created_at > gp.left_at)) then
    raise exception 'removed_from_room';
  end if;
  already := exists (select 1 from group_participants gp
                     where gp.room_id = r.id and gp.user_id = me and gp.participant_status = 'joined');

  perform public.room_release_stale(r.id);
  cnt := public.room_active_count(r.id);

  if not already then
    if cnt >= least(r.max_participants, 10) then
      raise exception 'room_full' using detail = 'max_participants_reached';
    end if;
    insert into group_participants (room_id, user_id, heartbeat_at) values (r.id, me, now());
    cnt := cnt + 1;
  else
    update group_participants set heartbeat_at = now()
     where room_id = r.id and user_id = me and participant_status = 'joined';
  end if;

  -- room had no admin (admin left) → this user becomes admin
  update group_rooms set current_participants = cnt,
         admin_id = coalesce(admin_id, me)
   where id = r.id returning * into r;
  return r;
end $$;

create or replace function public.room_heartbeat(p_room uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update group_participants set heartbeat_at = now()
   where room_id = p_room and user_id = auth.uid() and participant_status = 'joined';
  get diagnostics n = row_count;
  return n > 0;  -- false → seat lost (removed / room ended)
end $$;

-- Internal: mark a user as gone and hand over admin if needed.
create or replace function public._room_participant_gone(p_room uuid, p_user uuid, p_status participant_status)
returns void language plpgsql security definer set search_path = public as $$
declare r group_rooms%rowtype; next_admin uuid; dur int; started timestamptz;
begin
  select * into r from group_rooms where id = p_room for update;
  if not found then return; end if;

  update group_participants set participant_status = p_status, left_at = now()
   where room_id = p_room and user_id = p_user and participant_status = 'joined'
  returning joined_at into started;

  if started is not null then
    dur := greatest(0, extract(epoch from (now() - started))::int);
    insert into call_history (user_id, room_id, direction, call_type, call_result, duration)
    values (p_user, p_room, 'group', r.call_type, 'answered', dur);
  end if;

  if r.admin_id = p_user then
    select user_id into next_admin from group_participants
     where room_id = p_room and participant_status = 'joined'
     order by joined_at limit 1;
    -- call continues; admin passes to the longest-present participant
    update group_rooms set admin_id = next_admin where id = p_room;
  end if;
  update group_rooms set current_participants = public.room_active_count(p_room) where id = p_room;
end $$;

create or replace function public.leave_room(p_room uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_uid();
  perform public._room_participant_gone(p_room, auth.uid(), 'left');
end $$;

-- Admin checks used by the room-admin Edge Function before it calls LiveKit.
create or replace function public.assert_room_admin(p_room uuid)
returns group_rooms language plpgsql security definer set search_path = public as $$
declare r group_rooms%rowtype;
begin
  select * into r from group_rooms where id = p_room;
  if not found or r.room_status <> 'active' then raise exception 'room_not_found'; end if;
  if r.admin_id is distinct from auth.uid() then raise exception 'not_room_admin'; end if;
  return r;
end $$;

create or replace function public.admin_set_muted(p_room uuid, p_target uuid, p_muted boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.assert_room_admin(p_room);
  update group_participants set muted_by_admin = p_muted
   where room_id = p_room and user_id = p_target and participant_status = 'joined';
  if not found then raise exception 'participant_not_found'; end if;
end $$;

create or replace function public.admin_remove_participant(p_room uuid, p_target uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.assert_room_admin(p_room);
  if p_target = auth.uid() then raise exception 'cannot_remove_self'; end if;
  perform public._room_participant_gone(p_room, p_target, 'removed');
  delete from room_invites where room_id = p_room and user_id = p_target;
end $$;

create or replace function public.admin_end_room(p_room uuid)
returns void language plpgsql security definer set search_path = public as $$
declare p record;
begin
  perform public.assert_room_admin(p_room);
  for p in select user_id from group_participants where room_id = p_room and participant_status = 'joined' loop
    perform public._room_participant_gone(p_room, p.user_id, 'left');
  end loop;
  update group_rooms set room_status = 'ended', ended_at = now(), current_participants = 0,
         invite_expires_at = now()
   where id = p_room;
end $$;

-- Used by the LiveKit webhook (service role) when a participant disconnects.
create or replace function public.webhook_participant_left(p_room uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._room_participant_gone(p_room, p_user, 'left');
end $$;

create or replace function public.get_room_participants(p_room uuid)
returns table (user_id uuid, full_name text, username text, profile_image text,
               joined_at timestamptz, muted_by_admin boolean, is_admin boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from group_participants gp where gp.room_id = p_room and gp.user_id = auth.uid()) then
    raise exception 'not_room_member';
  end if;
  return query
  select u.id, u.full_name, u.username::text, u.profile_image, p.joined_at, p.muted_by_admin,
         (g.admin_id = u.id)
  from group_participants p
  join users u on u.id = p.user_id
  join group_rooms g on g.id = p.room_id
  where p.room_id = p_room and p.participant_status = 'joined'
  order by p.joined_at;
end $$;

-- Rooms I created / was invited to and that are still active.
create or replace function public.get_my_rooms()
returns table (id uuid, room_name text, room_code text, call_type call_type,
               current_participants int, is_admin boolean, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select g.id, g.room_name, g.room_code, g.call_type, g.current_participants,
         g.admin_id = auth.uid(), g.created_at
  from group_rooms g
  where g.room_status = 'active'
    and (g.creator_id = auth.uid()
         or exists (select 1 from room_invites i where i.room_id = g.id and i.user_id = auth.uid())
         or exists (select 1 from group_participants p where p.room_id = g.id and p.user_id = auth.uid()))
    and g.created_at > now() - interval '7 days'
  order by g.created_at desc;
$$;

-- Call history with peer profile.
create or replace function public.get_call_history(p_limit int default 100)
returns table (id uuid, call_id uuid, room_id uuid, room_name text, direction call_direction,
               call_type call_type, call_result call_result, duration int, created_at timestamptz,
               peer_id uuid, peer_name text, peer_username text, peer_image text)
language sql stable security definer set search_path = public as $$
  select h.id, h.call_id, h.room_id, g.room_name, h.direction, h.call_type, h.call_result,
         h.duration, h.created_at, u.id, u.full_name, u.username::text, u.profile_image
  from call_history h
  left join users u on u.id = h.peer_user_id
  left join group_rooms g on g.id = h.room_id
  where h.user_id = auth.uid()
  order by h.created_at desc
  limit least(p_limit, 500);
$$;

-- Grants ---------------------------------------------------------------
revoke execute on function public._room_participant_gone(uuid, uuid, participant_status) from public, anon, authenticated;
revoke execute on function public.webhook_participant_left(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.finalize_call_history(uuid) from public, anon, authenticated;
revoke execute on function public.room_release_stale(uuid) from public, anon, authenticated;
revoke execute on function public.expire_stale_calls() from public, anon;

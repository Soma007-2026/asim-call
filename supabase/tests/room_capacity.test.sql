-- pgTAP tests — run with:  supabase test db
-- Verifies the server-side 10-participant cap, authorization, admin
-- hand-over and RLS on private data.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

-- 12 verified users + 1 unverified
do $$
declare i int;
begin
  for i in 1..13 loop
    insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_user_meta_data, created_at, updated_at)
    values (('00000000-0000-0000-0000-0000000000' || lpad(i::text, 2, '0'))::uuid,
            '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
            'user' || i || '@test.local', 'x',
            case when i = 13 then null else now() end,
            jsonb_build_object('username', 'tester' || i, 'full_name', 'Tester ' || i), now(), now());
  end loop;
end $$;

create or replace function pg_temp.login(n int) returns void language plpgsql as $$
begin
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', ('00000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0')), 'role', 'authenticated')::text, true);
end $$;

select is((select count(*)::int from public.users where username like 'tester%'), 13, 'profiles created by trigger');

-- user 1 creates the room
select pg_temp.login(1);
create temp table t_room as select * from public.create_room('Team', 'video', '{}');
grant select on t_room to authenticated;
select is((select admin_id from t_room), '00000000-0000-0000-0000-000000000001'::uuid, 'creator is admin');

-- join without invite/token is refused
select pg_temp.login(2);
select throws_like($$ select public.join_room((select id from t_room), null) $$, '%not_authorized_for_room%',
                   'join without invite is refused');

-- wrong token refused
select throws_like($$ select public.join_room((select id from t_room), 'bad-token') $$, '%not_authorized_for_room%',
                   'join with wrong token is refused');

-- fetch the real token as the admin
reset role;
create temp table t_tok as select invite_token from public.group_rooms where id = (select id from t_room);
grant select on t_tok to authenticated;

-- users 1..10 join
do $$
declare i int;
begin
  for i in 1..10 loop
    perform pg_temp.login(i);
    perform public.join_room((select id from t_room), (select invite_token from t_tok));
  end loop;
end $$;

reset role;
select is(public.room_active_count((select id from t_room)), 10, '10 participants joined');

-- 11th is refused
select pg_temp.login(11);
select throws_like($$ select public.join_room((select id from t_room), (select invite_token from t_tok)) $$,
                   '%room_full%', '11th participant is refused');

-- same user joining again (second device) does not take another seat
select pg_temp.login(5);
select lives_ok($$ select public.join_room((select id from t_room), (select invite_token from t_tok)) $$,
                'rejoin from a second device is allowed');
reset role;
select is(public.room_active_count((select id from t_room)), 10, 'second device does not take a seat');

-- creator leaves: call continues, admin passes to next participant
select pg_temp.login(1);
select public.leave_room((select id from t_room));
reset role;
select is((select admin_id from public.group_rooms where id = (select id from t_room)),
          '00000000-0000-0000-0000-000000000002'::uuid, 'admin handed over when creator leaves');
select is((select room_status::text from public.group_rooms where id = (select id from t_room)), 'active',
          'room stays active after creator leaves');

-- unverified account may not call
select pg_temp.login(13);
select throws_like($$ select public.create_call('00000000-0000-0000-0000-000000000001', 'audio') $$,
                   '%email_not_verified%', 'unverified user cannot call');

-- email column is not readable by other users
select pg_temp.login(2);
select throws_like($$ select email from public.users limit 1 $$, '%permission denied%',
                   'other users'' emails are not readable');

select * from finish();
rollback;

-- pgTAP tests for the 1:1 call states the app's sounds and screens follow:
-- cancel while ringing, timeout → missed, reject, double accept, late hang-up,
-- busy, and the unique call id per call.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

create or replace function pg_temp.uid(n int) returns uuid language sql as $$
  select ('20000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'))::uuid;
$$;

create or replace function pg_temp.mk(n int) returns void language plpgsql as $$
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_user_meta_data, created_at, updated_at)
  values (pg_temp.uid(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'call' || n || '@test.local', 'x', now(),
          jsonb_build_object('username', 'callflow' || n, 'full_name', 'Call ' || n), now(), now());
end $$;

create or replace function pg_temp.login(n int) returns void language plpgsql as $$
begin
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.uid(n), 'role', 'authenticated')::text, true);
end $$;

create or replace function pg_temp.logout() returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
end $$;

select pg_temp.mk(1);
select pg_temp.mk(2);
select pg_temp.mk(3);
update public.users set who_can_call = 'everyone' where id in (pg_temp.uid(1), pg_temp.uid(2), pg_temp.uid(3));

-- 1. caller hangs up while it rings → CANCELLED
select pg_temp.login(1);
create temp table t_calls (label text, id uuid) on commit drop;
grant all on t_calls to authenticated;
insert into t_calls select 'a', (public.create_call(pg_temp.uid(2), 'audio')).id;
select is((select call_status::text from calls where id = (select id from t_calls where label = 'a')), 'ringing',
          'new call rings');
select is((public.end_call((select id from t_calls where label = 'a'))).call_status::text, 'cancelled',
          'caller hanging up early cancels the call');

-- 2. nobody answers: the caller gives up after the timeout → MISSED
insert into t_calls select 'b', (public.create_call(pg_temp.uid(2), 'video')).id;
select pg_temp.logout();
update calls set created_at = now() - interval '46 seconds' where id = (select id from t_calls where label = 'b');
select pg_temp.login(1);
select is((public.end_call((select id from t_calls where label = 'b'))).call_status::text, 'missed',
          'caller giving up after the timeout marks the call missed');

-- 3. receiver rejects → REJECTED; the caller's late hang-up changes nothing
insert into t_calls select 'c', (public.create_call(pg_temp.uid(2), 'audio')).id;
select pg_temp.login(2);
select is((public.answer_call((select id from t_calls where label = 'c'), false)).call_status::text, 'rejected',
          'receiver rejects');
select pg_temp.login(1);
select is((public.end_call((select id from t_calls where label = 'c'))).call_status::text, 'rejected',
          'a late hang-up after the end changes nothing');

-- 4. accepted once; a second accept (another device) is refused
insert into t_calls select 'd', (public.create_call(pg_temp.uid(2), 'audio')).id;
select pg_temp.login(2);
select is((public.answer_call((select id from t_calls where label = 'd'), true)).call_status::text, 'accepted',
          'receiver accepts');
select throws_like(format('select public.answer_call(%L, true)', (select id from t_calls where label = 'd')),
                   '%call_not_ringing%', 'a second accept (other device) is refused');

-- 5. a third person calling someone in a call gets BUSY
select pg_temp.login(3);
select throws_like(format('select public.create_call(%L, %L)', pg_temp.uid(2), 'audio'),
                   '%user_busy%', 'calling someone already in a call → busy');

-- 6. hang-up during the call → ENDED with a duration
select pg_temp.login(2);
select is((public.end_call((select id from t_calls where label = 'd'))).call_status::text, 'ended',
          'hang-up ends the call');

-- 7. every call has its own id; a call that is too old can no longer be answered
select pg_temp.login(1);
insert into t_calls select 'e', (public.create_call(pg_temp.uid(2), 'audio')).id;
select is((select count(distinct id)::int from t_calls), 5, 'each call has a unique call id');
select pg_temp.logout();
update calls set created_at = now() - interval '70 seconds' where id = (select id from t_calls where label = 'e');
select pg_temp.login(2);
select throws_like(format('select public.answer_call(%L, true)', (select id from t_calls where label = 'e')),
                   '%call_expired%', 'a late accept after the ringing window is refused');

select * from finish();
rollback;

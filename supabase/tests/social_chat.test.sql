-- pgTAP tests for 0005: unique phone, contact sync + automatic friends,
-- privacy of phone numbers, blocking, chat membership and deletion rules.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

create or replace function pg_temp.mk(n int, phone text, verified boolean) returns void language plpgsql as $$
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_user_meta_data, created_at, updated_at)
  values (('10000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'))::uuid,
          '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          'chat' || n || '@test.local', 'x', case when verified then now() end,
          jsonb_build_object('username', 'chat' || n, 'full_name', 'Chat ' || n, 'phone', phone), now(), now());
end $$;

create or replace function pg_temp.uid(n int) returns uuid language sql as $$
  select ('10000000-0000-0000-0000-0000000000' || lpad(n::text, 2, '0'))::uuid;
$$;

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

select pg_temp.mk(1, '+966500000001', true);
select pg_temp.mk(2, '+966 50 000 0002', true);
select pg_temp.mk(3, null, true);
select pg_temp.mk(4, '+966500000004', false);

select is((select phone from public.users where id = pg_temp.uid(2)), '+966500000002', 'phone stored in E.164');
select is((select phone_hash from public.users where id = pg_temp.uid(1)), public.sha256_hex('+966500000001'),
          'phone hash computed');
select throws_like($$ select pg_temp.mk(5, '00966500000001', true) $$, '%phone_taken%', 'phone numbers are unique');
select ok(not public.is_phone_available('+966500000001') and public.is_phone_available('+966500000099'),
          'is_phone_available');

-- user 1 syncs an address book with 2's phone, 3's email and 4's phone (4 is unverified)
select pg_temp.login(1);
select is(
  (select count(*)::int from public.sync_contacts(array[
     public.sha256_hex('+966500000002'), public.sha256_hex('chat3@test.local'), public.sha256_hex('+966500000004')])),
  2, 'sync matches verified users only');
select ok(public.are_friends(pg_temp.uid(1), pg_temp.uid(2)) and public.are_friends(pg_temp.uid(1), pg_temp.uid(3)),
          'matched contacts become mutual friends');

-- removing a friend is respected by the next sync
select public.remove_friend(pg_temp.uid(3));
create temp table t_sync2 as
  select * from public.sync_contacts(array[public.sha256_hex('+966500000002'), public.sha256_hex('chat3@test.local')]);
select ok(not public.are_friends(pg_temp.uid(1), pg_temp.uid(3)), 'removed friend is not re-added by sync');

-- privacy: phone is visible to friends only (default)
select pg_temp.login(3);
select is((select phone from public.get_profile(pg_temp.uid(2))), null, 'phone hidden from non-friends');
select is((select count(*)::int from public.search_users('+966500000002')), 1, 'search by exact phone');
select pg_temp.login(1);
select is((select phone from public.get_profile(pg_temp.uid(2))), '+966500000002', 'phone visible to friends');

-- chat between 1 and 2
create temp table t_conv as select public.get_or_create_direct(pg_temp.uid(2)) as id;
grant select on t_conv to authenticated;
create temp table t_msg as select (public.send_message((select id from t_conv), 'text', 'hello')).id as id;
grant select on t_msg to authenticated;

select pg_temp.login(2);
select is((select count(*)::int from public.messages where conversation_id = (select id from t_conv)), 1,
          'recipient reads the message');
select throws_like($$ select public.delete_message((select id from t_msg), true) $$, '%cannot_delete%',
                   'only the sender can delete for everyone');

select pg_temp.login(3);
select is((select count(*)::int from public.messages where conversation_id = (select id from t_conv)), 0,
          'non-members cannot read the conversation');
select throws_like($$ select public.send_message((select id from t_conv), 'text', 'hi') $$,
                   '%not_conversation_member%', 'non-members cannot send');

-- blocking stops messages
select pg_temp.login(2);
select public.block_user(pg_temp.uid(1));
select pg_temp.login(1);
select throws_like($$ select public.send_message((select id from t_conv), 'text', 'still there?') $$, '%blocked%',
                   'blocked users cannot message');
select throws_like($$ select public.get_or_create_direct(pg_temp.uid(2)) $$, '%blocked%',
                   'blocked users cannot open a chat');

select pg_temp.logout();
select * from finish();
rollback;

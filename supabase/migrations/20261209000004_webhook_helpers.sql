-- Service-role helpers used by the LiveKit webhook Edge Function.

-- When the LiveKit room of a 1:1 call closes (both sides gone / network
-- lost for good), close the call record too.
create or replace function public.webhook_call_room_finished(p_livekit_room text)
returns void language plpgsql security definer set search_path = public as $$
declare c calls%rowtype;
begin
  select * into c from calls where livekit_room = p_livekit_room for update;
  if not found then return; end if;
  if c.call_status = 'accepted' then
    update calls set call_status = 'ended', end_time = now(),
                     duration = greatest(0, extract(epoch from (now() - start_time))::int)
     where id = c.id;
    perform public.finalize_call_history(c.id);
  elsif c.call_status = 'ringing' then
    update calls set call_status = 'cancelled', end_time = now() where id = c.id;
    perform public.finalize_call_history(c.id);
  end if;
end $$;

revoke execute on function public.webhook_call_room_finished(text) from public, anon, authenticated;

-- Asim Call 1.2: call timeout state.
-- When the caller gives up because nobody answered (the app does this after
-- 45 s), the call is MISSED, not CANCELLED: the receiver sees "missed call"
-- and the history shows a missed call. A caller who hangs up sooner still
-- cancels it.
create or replace function public.end_call(p_call_id uuid)
returns calls language plpgsql security definer set search_path = public as $$
declare me uuid := public.require_uid(); c calls%rowtype;
begin
  select * into c from calls where id = p_call_id for update;
  if not found or (c.caller_id <> me and c.receiver_id <> me) then raise exception 'call_not_found'; end if;
  if c.call_status = 'ringing' then
    update calls set call_status = case
                       when me <> c.caller_id then 'rejected'::call_status
                       when c.created_at < now() - interval '40 seconds' then 'missed'::call_status
                       else 'cancelled'::call_status
                     end,
                     end_time = now()
     where id = c.id returning * into c;
  elsif c.call_status = 'accepted' then
    update calls set call_status = 'ended', end_time = now(),
                     duration = greatest(0, extract(epoch from (now() - start_time))::int)
     where id = c.id returning * into c;
  else
    return c; -- already finished: a late hang-up changes nothing
  end if;
  perform public.finalize_call_history(c.id);
  return c;
end $$;

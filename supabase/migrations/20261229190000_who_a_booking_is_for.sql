-- The calendar of bookings says who hired a member's student, by the name that member sees elsewhere.

create or replace function sbs_sits(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sits', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'asked', r.from_id = p_me, 'sitter_id', r.sitter_id, 'sitter', coalesce(s.first_name, r.sitter_name),
      'for', case when r.to_id = p_me then sbs_named(p_me, r.from_id) end,
      'avatar', s.avatar, 'color', s.color, 'open', s.id is not null and sbs_sees(p_me, s),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'kids', r.kids, 'rate', r.rate) order by r.day desc, r.start_time desc), '[]'::jsonb)
    from (select * from requests where p_me in (from_id, to_id) and status = 'accepted' and day is not null order by day desc limit 1000) r
    left join sitters s on s.id = r.sitter_id));
end $$;

-- Only the service key runs any of this.
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'sbs\_%'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to service_role', f.sig);
  end loop;
end $$;

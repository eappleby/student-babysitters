-- A parent who says they know the member comes with where the member may know them from, as in sbs_may_know(). See ADR 40.

-- The same grade, or else the same school, or else within about a mile of the moved point. Empty when it is none of them.
create function sbs_why(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('why', case when c.school is not null then 'class' when s.name is not null then 'school'
      when sbs_miles(a.area_lat, a.area_lng, me.lat, me.lng) <= 1 then 'near' else '' end,
    'at', coalesce(c.school, s.name, ''), 'grade', c.grade)
  from accounts me join accounts a on a.id = p_other
    left join lateral (select k.school, k.grade from sbs_classes(p_me, p_other) k order by k.grade, k.school limit 1) c on true
    left join lateral (select min(h.name) as name from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id
      where m.account_id = p_me and t.account_id = p_other and not h.pending) s on true
  where me.id = p_me
$$;

create or replace function sbs_classmates(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  return jsonb_build_object('ok', true, 'says', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) || sbs_why(p_me, x.id) order by x.at desc, x.id), '[]'::jsonb) from (select * from sbs_says(p_me) order by at desc, id limit 100) x), 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) order by sbs_named(p_me, x.id), x.id), '[]'::jsonb)
    from (select distinct id from sbs_classes(p_me) where id not in (select y.id from sbs_says(p_me) y) order by id limit 300) x)) || sbs_look_mail(p_me, v_looks);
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

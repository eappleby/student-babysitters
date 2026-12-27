-- Two of the friends in common by name, and how many there are. See ADR 29.

create or replace function sbs_friends(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('friends', coalesce(jsonb_agg(sbs_person(p_me, id) order by name, id) filter (where n <= 2), '[]'::jsonb), 'friend_count', count(*)) from (
    select a.id, a.name, row_number() over (order by a.name, a.id) as n from (select sbs_circle(p_me) as x intersect select sbs_circle(p_other)) c join accounts a on a.id = c.x
    where p_me <> p_other and not sbs_guest(p_me) and a.status = 'active' and not a.by_link and a.id not in (p_me, p_other)
      and not sbs_blocked(p_me, a.id) and not sbs_blocked(p_other, a.id)) f
$$;

create or replace function sbs_tie(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('known', p_me <> p_other and sbs_knows(p_me, p_other),
    -- Said by a tap, which can be taken back. An invitation cannot.
    'tapped', exists (select 1 from connections where account_id = p_me and other_id = p_other), 'class', sbs_class_say(p_me, p_other)) || sbs_friends(p_me, p_other)
$$;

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

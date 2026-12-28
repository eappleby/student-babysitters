-- The parents a member knows come with what the two have in common, as those who say they know the member do.

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me, p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, case when sbs_newcomer(p_me) then 10 else 100 end - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', case when i.approved then '' else i.email end,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    -- Everyone they know, however it came about: said, invited, invited by, or a sit.
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'second', sbs_second(p_me, a.id),
        'tapped', exists (select 1 from connections c where c.account_id = p_me and c.other_id = a.id),
        'how', case when exists (select 1 from invitations i where i.inviter_id = p_me and i.account_id = a.id and not i.by_admin) then 'invited'
          when exists (select 1 from invitations i where i.inviter_id = a.id and i.account_id = p_me and not i.by_admin) then 'invited_by' else '' end,
        'tie', sbs_tie(p_me, a.id), 'common', coalesce(o.n, 0)) || sbs_why(p_me, a.id) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
      from accounts a left join sbs_common(p_me) o on o.id = a.id where a.status = 'active' and not sbs_blocked(p_me, a.id) and sbs_knows(p_me, a.id)
        and a.id in (select other_id from connections where account_id = p_me union select sbs_circle(p_me))));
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

-- What there has been between a member and one parent, the newest first, for that parent's page. Nothing here is new to the member:
-- a request to a family they cannot name yet stays out, or the parent's page would say whose student it was. See ADR 57 and ADR 63.
create function sbs_activity(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'at', x.at, 'sitter', x.sitter, 'booking', x.booking) order by x.at desc, x.kind), '[]'::jsonb) from (
    select e.* from (
      select 'says' as kind, c.created_at as at, null::jsonb as sitter, null::jsonb as booking from connections c where c.account_id = p_id and c.other_id = p_me and (sbs_knows(p_me, p_id) or p_id in (select y.id from sbs_says(p_me) y))
      union all select 'said', c.created_at, null, null from connections c where c.account_id = p_me and c.other_id = p_id
      union all select 'invited', i.created_at, null, null from invitations i where i.inviter_id = p_me and i.account_id = p_id and not i.by_admin
      union all select 'here', a.welcomed_at, null, null from invitations i join accounts a on a.id = i.account_id where i.inviter_id = p_me and i.account_id = p_id and not i.by_admin and a.welcomed_at > i.created_at
      union all select 'invited_by', i.created_at, null, null from invitations i where i.inviter_id = p_id and i.account_id = p_me and not i.by_admin
      union all select 'joined', v.created_at, jsonb_build_object('id', s.id, 'name', s.first_name), null from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = p_id
      union all select 'referral', r.created_at, jsonb_build_object('id', s.id, 'name', s.first_name), null from recommendations r join sitters s on s.id = r.sitter_id where s.account_id = p_me and r.author_id = p_id
      union all select 'referred', r.created_at, jsonb_build_object('id', s.id, 'name', s.first_name), null from recommendations r join sitters s on s.id = r.sitter_id where s.account_id = p_id and r.author_id = p_me and sbs_sees(p_me, s)
      union all select 'ask', r.created_at, jsonb_build_object('id', s.id, 'name', s.first_name), null from referral_asks r join sitters s on s.id = r.sitter_id where s.account_id = p_id and r.account_id = p_me and sbs_sees(p_me, s)
      union all select 'asked', r.created_at, jsonb_build_object('id', s.id, 'name', s.first_name), null from referral_asks r join sitters s on s.id = r.sitter_id where s.account_id = p_me and r.account_id = p_id
      union all select 'booking', (r.day + r.start_time) at time zone 'America/New_York', null, jsonb_build_object('id', r.id, 'asked', r.from_id = p_me, 'sitter', sbs_called(p_me, r), 'avatar', s.avatar, 'color', s.color, 'day', r.day,
          'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end)
        from requests r left join sitters s on s.id = r.sitter_id where (r.from_id, r.to_id) in ((p_me, p_id), (p_id, p_me)) and r.day is not null and not sbs_hidden(p_me, r)
    ) e where p_me <> p_id and not sbs_blocked(p_me, p_id) order by e.at desc, e.kind limit 50) x
$$;

create or replace function sbs_member(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select * into a from accounts where id = sbs_key(p ->> 'id') and status = 'active'
    and not exists (select 1 from blocks b where b.account_id = accounts.id and b.other_id = p_me);
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'member', sbs_person(p_me, a.id) || jsonb_build_object(
    'since', a.created_at, 'joined', (select s.first_name from sbs_notices(p_me) n join sitters s on s.id = n.sitter where n.kind = 'joined' and n.who = a.id), 'tie', sbs_tie(p_me, a.id), 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(p_me, a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'activity', sbs_activity(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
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

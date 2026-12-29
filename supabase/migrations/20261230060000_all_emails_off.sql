-- Unsubscribing from all emails leaves the switches where they are and shows them off. Turning one on
-- from there gets that one alone. See ADR 69.

create or replace function sbs_save_mail(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := p ->> 'key';
  v_on boolean := sbs_bool(p, 'on');
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
  v_keys text[] := array['requests', 'messages', 'reminders', 'after', 'referrals', 'links', 'admin_school', 'admin_report', 'admin_looks'];
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_on and v_key = any (v_keys || array['daily', 'weekly', 'monthly'])
    and exists (select 1 from mail_addresses where email = lower(p ->> '_by') and stopped_at is not null) then
    update mail_addresses set stopped_at = null where email = lower(p ->> '_by');
    if v_second then
      update partners set mail_off = v_keys, digest = '{}' where account_id = p_me;
    else
      update accounts set mail_off = v_keys, digest = '{}' where id = p_me;
    end if;
  end if;
  if v_key = 'all' then
    insert into mail_addresses (email, stopped_at) values (lower(p ->> '_by'), case when not v_on then now() end)
    on conflict (email) do update set stopped_at = excluded.stopped_at;
  elsif v_key = any (v_keys) then
    if v_second then
      update partners set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where account_id = p_me;
    else
      update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
    end if;
  elsif v_key in ('daily', 'weekly', 'monthly') then
    if v_second then
      update partners set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where account_id = p_me;
    else
      update accounts set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where id = p_me;
    end if;
  else
    return sbs_no('not_found');
  end if;
  return (select jsonb_build_object('ok', true, 'mail_off', m -> 'mail_off', 'digest', m -> 'digest') from sbs_me_as(p_me, p ->> '_by') m);
end $$;

-- Who invited a parent is on the admin's list alone.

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
    'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'activity', sbs_activity(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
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

drop function sbs_invited_by(text, text);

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

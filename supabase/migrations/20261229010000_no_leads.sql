-- Schools have no leads. Every approved member may send as many invitations as a lead could. See ADR 44.

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me, p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, 100 - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', case when i.approved then '' else i.email end,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    -- Everyone they know, however it came about: said, invited, invited by, or a sit.
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'second', sbs_second(p_me, a.id),
        'tapped', exists (select 1 from connections c where c.account_id = p_me and c.other_id = a.id),
        'how', case when exists (select 1 from invitations i where i.inviter_id = p_me and i.account_id = a.id and not i.by_admin) then 'invited'
          when exists (select 1 from invitations i where i.inviter_id = a.id and i.account_id = p_me and not i.by_admin) then 'invited_by' else '' end) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
      from accounts a where a.status = 'active' and not sbs_blocked(p_me, a.id)
        and a.id in (select other_id from connections where account_id = p_me union select sbs_circle(p_me))));
end $$;

create or replace function sbs_invite(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_me accounts;
  v_there text;
  v_mail jsonb;
begin
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  if v_me.by_link then return sbs_no('by_link'); end if;
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email or exists (select 1 from partners where account_id = p_me and email = v_email) then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= 100 then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null)) and id <> p_me;
  if found then
    insert into connections (account_id, other_id) values (p_me, v_there) on conflict do nothing;
    if sbs_guest(v_there) then
      perform sbs_bring_in(p_me, v_there);
      v_mail := sbs_approved_mail(p_me, v_there);
    end if;
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there), '_mail', v_mail);
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name));
end $$;

create or replace function sbs_admin_decide_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from schools where id = v_id and pending) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'approve') then update schools set pending = false where id = v_id; else delete from schools where id = v_id; end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, case when sbs_bool(p, 'approve') then 'admin_approve_school' else 'admin_decline_school' end, jsonb_build_object('school', v_id));
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'school_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'school', q.name, 'city', q.city, 'state', q.state, 'zip', q.zip,
        'by', sbs_person(q.added_by), 'families', (select count(*) from account_schools x where x.school_id = q.id)) order by q.created_at), '[]'::jsonb)
      from schools q where q.pending),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'role', a.role, 'zip', a.zip,
        'at', a.created_at, 'schools', (select coalesce(string_agg(s.name, ', ' order by s.name), '') from account_schools m join schools s on s.id = m.school_id where m.account_id = a.id),
        'school_ids', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = a.id),
        'links', (select coalesce(string_agg(s.first_name, ', ' order by s.first_name), '') from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = a.id)) order by a.created_at), '[]'::jsonb)
      from (select * from accounts where by_link and status = 'active' and name <> '' order by created_at limit 200) a),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id,
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'waiting', a.by_link, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip,
        'by', sbs_person(s.added_by),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
end $$;

create or replace function sbs_standing(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'pending', s.pending) order by s.name), '[]'::jsonb)
    from account_schools m join schools s on s.id = m.school_id where m.account_id = p_me));
end $$;

drop function sbs_offer_lead(text, jsonb);
drop function sbs_admin_set_lead(text, jsonb);
drop function sbs_invites_a_day(text);
drop table lead_offers;
drop table school_leads;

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

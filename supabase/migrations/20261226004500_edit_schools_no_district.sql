-- Schools go by name, city, state and ZIP code. The district was never used to
-- sort or choose by, so it is gone. The platform admin can correct the rest.

create or replace function sbs_family_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id
  where x.account_id = p_id and not s.pending
$$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'school_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'school', q.name, 'city', q.city, 'state', q.state, 'zip', q.zip,
        'by', sbs_person(q.added_by), 'families', (select count(*) from account_schools x where x.school_id = q.id)) order by q.created_at), '[]'::jsonb)
      from schools q where q.pending),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'role', a.role, 'zip', a.zip,
        'at', a.created_at, 'schools', (select coalesce(string_agg(s.name, ', ' order by s.name), '') from account_schools m join schools s on s.id = m.school_id where m.account_id = a.id),
        'links', (select coalesce(string_agg(s.first_name, ', ' order by s.first_name), '') from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = a.id)) order by a.created_at), '[]'::jsonb)
      from (select * from accounts where by_link and status = 'active' and name <> '' order by created_at limit 200) a),
    'offers', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(f.account_id), 'school_id', f.school_id,
        'school', (select name from schools where id = f.school_id)) order by f.created_at), '[]'::jsonb)
      from lead_offers f join accounts a on a.id = f.account_id where f.declined_at is null and a.status = 'active'),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'at', r.created_at,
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
        'leads', (select coalesce(jsonb_agg(sbs_person(l.account_id) order by l.created_at), '[]'::jsonb) from school_leads l where l.school_id = s.id),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
end $$;

create or replace function sbs_admin_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  select id into v_id from schools where lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state;
  if not found then
    insert into schools (name, city, state, zip, lat, lng)
    values (v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'))
    returning id into v_id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_add_school', jsonb_build_object('school', v_id));
  else
    update schools set pending = false, zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- Corrects a school, listed or pending. Everyone who has it keeps it.
create function sbs_admin_edit_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_name text := sbs_line(p, 'name', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  if exists (select 1 from schools where id <> v_id and lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state) then
    return sbs_no('same_school');
  end if;
  update schools set name = v_name, city = v_city, state = v_state, zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_edit_school', jsonb_build_object('school', v_id));
  return jsonb_build_object('ok', true);
end $$;

alter table schools drop column district;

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

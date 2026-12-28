-- Joining asks for an email and what someone is here for. Where they live, their kids and
-- where families may know them come after, a page each. Groups such as a church or a soccer league
-- sit beside schools. See ADR 53.

alter table join_requests drop column zip, drop column school_id, drop column school, drop column city, drop column state, drop column school_zip, drop column school_lat, drop column school_lng;


drop index schools_name_place;
alter table schools add column kind text not null default 'school' check (kind in ('school', 'faith', 'sports', 'other'));
-- A church and its school may have one name.
create unique index schools_name_place on schools (lower(name), lower(city), state, kind);

create or replace function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
begin
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if p ->> 'role' is null or p ->> 'role' not in ('sitter', 'family') then return sbs_no('role'); end if;
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  if not exists (select 1 from accounts where email = e) then
    insert into join_requests (email, role) values (e, p ->> 'role') on conflict (email) do update set created_at = now(), role = excluded.role;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_session(p_email text, p_admin boolean) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v accounts;
  j join_requests;
  x partners;
begin
  -- A second parent signs in to the family's account with an email of their own.
  select * into x from partners where email = e;
  if found then
    if not sbs_active(x.account_id) then return sbs_no('suspended'); end if;
    update accounts set seen_at = now() where id = x.account_id and (seen_at is null or seen_at < now() - interval '10 minutes');
    return jsonb_build_object('ok', true, 'me', sbs_me_as(x.account_id, e));
  end if;
  select * into v from accounts where email = e;
  if not found then
    if not coalesce(p_admin, false) and not sbs_invited(e) and not sbs_came(e) and not sbs_applied(e) then return sbs_no('not_invited'); end if;
    insert into accounts (email, name, by_link)
    values (e, coalesce((select name from invitations where email = e and name <> '' order by created_at limit 1), ''),
      not coalesce(p_admin, false) and not sbs_invited(e))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    -- What they wrote on the Join page starts their profile.
    delete from join_requests where email = e returning * into j;
    if found then
      update accounts set role = j.role where id = v.id;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me_as(v.id, v.email));
end $$;

drop function sbs_schools_near(double precision, double precision);
-- p_only leaves out every other kind.
create function sbs_schools_near(p_lat double precision, p_lng double precision, p_only text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state, 'kind', kind) order by miles nulls last, name), '[]'::jsonb)
  from (select id, name, city, state, kind, case when lat is not null then sbs_miles(p_lat, p_lng, lat, lng) end as miles
    from schools where not pending and (p_only is null or kind = p_only) and p_lat is not null and p_lng is not null order by 6 nulls last, name limit 60) s
  where miles is null or miles <= 20
$$;

create or replace function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_find text := sbs_line(p, 'find', 80);
  v_key text := sbs_school_key(v_find);
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if not p ? 'find' then return jsonb_build_object('ok', true, 'schools', sbs_schools_near(sbs_num(p, 'lat'), sbs_num(p, 'lng'), p ->> 'only')); end if;
  if length(v_key) < 2 then return jsonb_build_object('ok', true, 'schools', '[]'::jsonb); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state, 'kind', kind) order by same desc, miles nulls last, name), '[]'::jsonb)
    from (select id, name, city, state, kind, sbs_school_key(name) ~ ('(^|[^0-9])' || v_key || '([^0-9]|$)') as same,
        sbs_miles(coalesce(sbs_num(p, 'lat'), a.lat), coalesce(sbs_num(p, 'lng'), a.lng), lat, lng) as miles
      from schools where not pending and (p ->> 'only' is null or kind = p ->> 'only') and sbs_school_found(v_find, name, city)
      order by 6 desc, 7 nulls last, name limit 8) s));
end $$;

drop function sbs_school_named(text, text, text, text, text, double precision, double precision);
create function sbs_school_named(p_by text, p_name text, p_city text, p_state text, p_zip text, p_lat double precision, p_lng double precision, p_kind text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  select id into v_id from schools where kind = p_kind and state = p_state and (lower(city) = lower(p_city) or zip = p_zip)
    and (sbs_school_key(name) = sbs_school_key(p_name) and sbs_school_key(p_name) <> '' or lower(name) = lower(p_name)) order by pending, id limit 1;
  if v_id is not null then return v_id; end if;
  insert into schools (kind, name, city, state, zip, lat, lng, pending, added_by) values (p_kind, p_name, p_city, p_state, p_zip, p_lat, p_lng, true, p_by)
  on conflict do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from schools where lower(name) = lower(p_name) and lower(city) = lower(p_city) and state = p_state and kind = p_kind;
  end if;
  return v_id;
end $$;

-- A group is shown only to someone who has it too, however well the two families know each other.
create or replace function sbs_family_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id
  where x.account_id = p_id and not s.pending
$$;

create or replace function sbs_family_schools(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(sbs_family_schools(p_id)) x
  where (x ->> 'kind' = 'school' and sbs_open_to(p_me, p_id)) or exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x ->> 'id')
$$;

create or replace function sbs_own_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind, 'pending', s.pending, 'by_kid', x.by_kid,
    'grades', (select coalesce(jsonb_agg(sbs_school_year() + 12 - y order by y desc), '[]'::jsonb) from unnest(x.class_years) y where y >= sbs_school_year())) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id where x.account_id = p_id
$$;

create or replace function sbs_kids_out(p_kids jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter', (select t.id from sitters t where t.kid_id = k ->> 'id'), 'id', k -> 'id', 'name', k -> 'name', 'born', k -> 'born', 'usual', k -> 'usual',
    'school', (select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'kind', s.kind, 'pending', s.pending) from schools s where s.id = k ->> 'school_id'),
    'grade', case when (k ->> 'class_year')::int >= sbs_school_year() then sbs_school_year() + 12 - (k ->> 'class_year')::int end) order by n), '[]'::jsonb)
  from jsonb_array_elements(p_kids) with ordinality t(k, n)
$$;

create or replace function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
  s schools;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_school' and created_at > now() - interval '1 day') >= 5
    or (select count(*) from account_schools where account_id = p_me) >= 12 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= 8 then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'), case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end);
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind, 'pending', s.pending), 'schools', sbs_own_schools(p_me),
    '_mail', case when s.pending and s.added_by = p_me then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'from_id', p_me, 'school', s.name, 'what', s.kind, 'city', s.city, 'state', s.state, 'zip', s.zip) end);
end $$;

create or replace function sbs_save_kids(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_id text := p ->> 'id';
  v_name text := sbs_line(p, 'name', 40);
  v_born text := p ->> 'born';
  v_school text := sbs_key(p ->> 'school_id');
  v_year int := case when p ->> 'grade' ~ '^(-1|[0-9]|1[0-2])$' then sbs_school_year() + 12 - (p ->> 'grade')::int end;
  v_was jsonb;
  v_no text;
  v_kid jsonb;
begin
  -- One at a time, so two parents with the page open do not undo each other.
  select * into a from accounts where id = p_me and status = 'active' for update;
  if not found then return sbs_no('signed_out'); end if;
  if v_id is not null then
    select x into v_was from jsonb_array_elements(a.kids) x where x ->> 'id' = v_id;
    if v_was is null then return sbs_no('not_found'); end if;
  end if;
  if sbs_bool(p, 'checked') then
    -- They looked at every kid this school year.
    update accounts set kids = (select coalesce(jsonb_agg(x || jsonb_build_object('year', sbs_school_year()) order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n)) where id = p_me;
  elsif sbs_bool(p, 'remove') then
    if v_id is null then return sbs_no('not_found'); end if;
    if exists (select 1 from sitters where account_id = p_me and kid_id = v_id) then return sbs_no('kid_page'); end if;
    update accounts set kids = (select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n) where x ->> 'id' <> v_id) where id = p_me;
  else
    if v_name = '' then return sbs_no('name'); end if;
    if coalesce(v_born, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return sbs_no('born'); end if;
    if sbs_months(v_born, sbs_today()) not between 0 and 215 then return sbs_no('born'); end if;
    if exists (select 1 from sitters where account_id = p_me and kid_id = v_id) then
      -- One who has finished school stays finished.
      if v_year is null and (v_was ->> 'class_year')::int < sbs_school_year() then v_year := (v_was ->> 'class_year')::int; end if;
      if v_year is null or v_year > sbs_school_year() + 6 then return sbs_no('kid_grade'); end if;
      -- The name is on a page others read.
      if sbs_reach(v_name) then return sbs_no('reach'); end if;
      if position(' ' in v_name) > 0 and position(' ' in a.name) > 0 and lower(split_part(a.name, ' ', -1)) = any (string_to_array(lower(v_name), ' ')) then return sbs_no('last_name'); end if;
    end if;
    if v_id is null and jsonb_array_length(a.kids) >= 8 then return sbs_no('many_kids'); end if;
    if v_school is not null then
      if not exists (select 1 from schools where id = v_school and kind = 'school') then return sbs_no('not_found'); end if;
      v_no := sbs_school_refused(p_me, v_school);
      if v_no is not null then return sbs_no(v_no); end if;
      -- A member cannot go through the grades of a school one after another.
      if v_year is not null and not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = v_school and v_year = any (m.class_years)) then
        if (select count(*) from audit_log where actor_id = p_me and action = 'claim_grade' and created_at > now() - interval '30 days') >= 10 then return sbs_no('grades'); end if;
        insert into audit_log (actor_id, action) values (p_me, 'claim_grade');
      end if;
    end if;
    -- The school a kid leaves for another stays, as one the family is still known at.
    if v_was ->> 'school_id' is not null and v_school is not null and v_school <> v_was ->> 'school_id' then
      update account_schools set by_kid = false, class_years = '{}' where account_id = p_me and school_id = v_was ->> 'school_id';
    end if;
    v_kid := jsonb_build_object('id', coalesce(v_id, sbs_id('kidd')), 'name', v_name, 'born', v_born, 'usual', sbs_bool(p, 'usual'),
      'school_id', v_school, 'class_year', v_year, 'year', sbs_school_year());
    update accounts set kids = case when v_id is null then a.kids || v_kid
      else (select jsonb_agg(case when x ->> 'id' = v_id then v_kid else x end order by n) from jsonb_array_elements(a.kids) with ordinality t(x, n)) end where id = p_me;
    update sitters set first_name = v_name, class_year = v_year, updated_at = now() where account_id = p_me and kid_id = v_id;
  end if;
  perform sbs_kid_schools(p_me);
  return jsonb_build_object('ok', true, 'kids', (select sbs_kids_out(kids) from accounts where id = p_me), 'schools', sbs_own_schools(p_me));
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
  select id into v_id from schools where lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state and kind = case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end;
  if not found then
    insert into schools (kind, name, city, state, zip, lat, lng)
    values (case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'))
    returning id into v_id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_add_school', jsonb_build_object('school', v_id));
  else
    update schools set pending = false, zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function sbs_admin_edit_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_name text := sbs_line(p, 'name', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_kind text := case when p ? 'what' then case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end else (select kind from schools where id = sbs_key(p ->> 'id')) end;
  v_state text := upper(sbs_line(p, 'state', 2));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  -- A kid goes to a school, never to a group.
  if v_kind <> 'school' and exists (select 1 from account_schools where school_id = v_id and by_kid) then return sbs_no('kids_school'); end if;
  if exists (select 1 from schools where id <> v_id and lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state and kind = v_kind) then
    return sbs_no('same_school');
  end if;
  update schools set kind = coalesce(v_kind, kind), name = v_name, city = v_city, state = v_state, zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_edit_school', jsonb_build_object('school', v_id));
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'school_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'school', q.name, 'city', q.city, 'state', q.state, 'zip', q.zip, 'kind', q.kind,
        'by', sbs_person(q.added_by), 'families', (select count(*) from account_schools x where x.school_id = q.id)) order by q.created_at), '[]'::jsonb)
      from schools q where q.pending),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'role', a.role, 'zip', a.zip,
        'at', a.created_at, 'schools', (select coalesce(string_agg(s.name, ', ' order by s.name), '') from account_schools m join schools s on s.id = m.school_id where m.account_id = a.id),
        'school_ids', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = a.id),
        'links', (select coalesce(string_agg(s.first_name, ', ' order by s.first_name), '') from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = a.id)) order by a.created_at), '[]'::jsonb)
      from (select * from accounts where by_link and status = 'active' and name <> '' order by created_at limit 200) a),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'waiting', a.by_link, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip, 'kind', s.kind,
        'by', sbs_person(s.added_by),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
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

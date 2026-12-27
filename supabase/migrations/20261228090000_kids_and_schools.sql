-- A kid has a school and a grade, and the schools a family is known at come
-- from its kids. Schools with no kid at them now, such as one they used to go
-- to, are kept beside those. See ADR 33.

-- Whether a kid goes there now. The rest were added by themselves: when joining, or as one they used to go to.
alter table account_schools add column by_kid boolean not null default false;

-- The kids as their own family sees them. The year a class finishes is kept, so a grade moves up every summer.
create function sbs_kids_out(p_kids jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', k -> 'id', 'name', k -> 'name', 'born', k -> 'born', 'usual', k -> 'usual',
    'school', (select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'pending', s.pending) from schools s where s.id = k ->> 'school_id'),
    'grade', case when (k ->> 'class_year')::int >= sbs_school_year() then sbs_school_year() + 12 - (k ->> 'class_year')::int end) order by n), '[]'::jsonb)
  from jsonb_array_elements(p_kids) with ordinality t(k, n)
$$;

-- Makes account_schools say what the kids do. A school without a kid now is left as it is.
create function sbs_kid_schools(p_me text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  delete from account_schools m using accounts a where a.id = p_me and m.account_id = p_me and m.by_kid
    and not exists (select 1 from jsonb_array_elements(a.kids) k where k ->> 'school_id' = m.school_id);
  insert into account_schools (account_id, school_id, by_kid, class_years)
  select p_me, s.id, true, coalesce(array_agg(distinct (k ->> 'class_year')::int) filter (where (k ->> 'class_year')::int >= sbs_school_year()), '{}')
  from accounts a, jsonb_array_elements(a.kids) k join schools s on s.id = k ->> 'school_id' where a.id = p_me group by s.id
  on conflict (account_id, school_id) do update set by_kid = true, class_years = excluded.class_years;
end $$;

-- Why a member may not add this school, or null when they may. A pending one is only for whoever has it.
create function sbs_school_refused(p_me text, p_school text) returns text language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from account_schools where account_id = p_me and school_id = p_school) then return null; end if;
  if not exists (select 1 from schools where id = p_school and not pending) then return 'not_found'; end if;
  if (select count(*) from account_schools where account_id = p_me) >= 8 then return 'schools'; end if;
  -- One taken off by mistake can be put back.
  if exists (select 1 from accounts where id = p_me and created_at < now() - interval '1 day')
    and not exists (select 1 from audit_log where actor_id = p_me and action = 'claim_school' and detail ->> 'school' = p_school and created_at > now() - interval '30 days') then
    if (select count(*) from audit_log where actor_id = p_me and action = 'claim_school' and created_at > now() - interval '30 days') >= 3 then return 'schools'; end if;
    insert into audit_log (actor_id, action, detail) values (p_me, 'claim_school', jsonb_build_object('school', p_school));
  end if;
  return null;
end $$;

-- Adds or removes a school no kid is at now.
create function sbs_save_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_no text;
begin
  perform 1 from accounts where id = p_me and status = 'active' for update;
  if not found then return sbs_no('signed_out'); end if;
  if sbs_bool(p, 'remove') then
    delete from account_schools where account_id = p_me and school_id = v_id and not by_kid;
  else
    v_no := sbs_school_refused(p_me, v_id);
    if v_no is not null then return sbs_no(v_no); end if;
    insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  end if;
  return jsonb_build_object('ok', true, 'schools', sbs_own_schools(p_me));
end $$;

create function sbs_show_grades(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  update accounts set show_grades = sbs_bool(p, 'on') where id = p_me;
  return jsonb_build_object('ok', true);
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
    update accounts set kids = (select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n) where x ->> 'id' <> v_id) where id = p_me;
  else
    if v_name = '' then return sbs_no('name'); end if;
    if coalesce(v_born, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return sbs_no('born'); end if;
    if sbs_months(v_born, sbs_today()) not between 0 and 215 then return sbs_no('born'); end if;
    if v_id is null and jsonb_array_length(a.kids) >= 8 then return sbs_no('many_kids'); end if;
    if v_school is not null then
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
  end if;
  perform sbs_kid_schools(p_me);
  return jsonb_build_object('ok', true, 'kids', (select sbs_kids_out(kids) from accounts where id = p_me), 'schools', sbs_own_schools(p_me));
end $$;

create or replace function sbs_own_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending, 'by_kid', x.by_kid,
    'grades', (select coalesce(jsonb_agg(sbs_school_year() + 12 - y order by y desc), '[]'::jsonb) from unnest(x.class_years) y where y >= sbs_school_year())) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id where x.account_id = p_id
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'show_grades', a.show_grades, 'kids', sbs_kids_out(a.kids),
    -- A new school year has begun since a kid's grade was last looked at.
    'new_year', exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year()), 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by sbs_named(p_id, o.id), o.id), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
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
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'));
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending), 'schools', sbs_own_schools(p_me),
    '_mail', case when s.pending and s.added_by = p_me then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'school', s.name) end);
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  -- Each parent of a sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_agg(m) into v_one from (select distinct on (a.id) jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) as m
      from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
      where v.account_id = p_me and v.declined_at is null and a.notify order by a.id, v.created_at desc) x;
    update link_visits set told_at = now() where account_id = p_me and declined_at is null;
    -- The admin hears of anyone who has no such parent to confirm them.
    v_mail := coalesce(v_one, jsonb_build_object('kind', 'waiting', 'admins', true, 'from', v_name,
      'school', (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = p_me and not h.pending)));
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

drop function sbs_class_years(jsonb);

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

-- What a parent chose in place of a school for a kid is kept, so the form shows it again.
-- no_school in accounts.kids is private, for homeschool or prefer not to say, or none, for not in school.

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
  v_had bigint := (select count(*) from account_schools where account_id = p_me);
  v_kid jsonb;
  -- Only a page that says who babysits can change it.
  v_stops boolean := p ? 'babysits' and not sbs_bool(p, 'babysits');
begin
  perform sbs_in_turn(p_me);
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
    if exists (select 1 from sitters where account_id = p_me and kid_id = v_id and not draft) then return sbs_no('kid_page'); end if;
    delete from sitters where account_id = p_me and kid_id = v_id and draft;
    update accounts set kids = (select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n) where x ->> 'id' <> v_id) where id = p_me;
  else
    if v_name = '' then return sbs_no('name'); end if;
    if coalesce(v_born, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return sbs_no('born'); end if;
    if sbs_months(v_born, sbs_today()) not between 0 and 215 then return sbs_no('born'); end if;
    if v_stops and exists (select 1 from sitters where account_id = p_me and kid_id = v_id and not draft) then return sbs_no('kid_page'); end if;
    if not v_stops and exists (select 1 from sitters where account_id = p_me and kid_id = v_id) then
      -- One who has finished school stays finished.
      if v_year is null and (v_was ->> 'class_year')::int < sbs_school_year() then v_year := (v_was ->> 'class_year')::int; end if;
      if v_year is null or v_year > sbs_school_year() + 6 then return sbs_no('kid_grade'); end if;
      -- The name is on a page others read.
      if sbs_reach(v_name) then return sbs_no('reach'); end if;
      if position(' ' in v_name) > 0 and position(' ' in a.name) > 0 and lower(split_part(a.name, ' ', -1)) = any (string_to_array(lower(v_name), ' ')) then return sbs_no('last_name'); end if;
    end if;
    if sbs_bool(p, 'babysits') and (v_year is null or v_year > sbs_school_year() + 6) then return sbs_no('kid_young'); end if;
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
      'babysits', case when p ? 'babysits' then sbs_bool(p, 'babysits') else coalesce((v_was ->> 'babysits')::boolean, false) end,
      'school_id', v_school, 'class_year', v_year, 'year', sbs_school_year(),
      'no_school', case when v_school is null and p ->> 'no_school' in ('private', 'none') then p ->> 'no_school' end);
    update accounts set kids = case when v_id is null then a.kids || v_kid
      else (select jsonb_agg(case when x ->> 'id' = v_id then v_kid else x end order by n) from jsonb_array_elements(a.kids) with ordinality t(x, n)) end where id = p_me;
    if v_stops then delete from sitters where account_id = p_me and kid_id = v_id and draft; end if;
    update sitters set first_name = v_name, class_year = v_year, updated_at = now() where account_id = p_me and kid_id = v_id;
  end if;
  perform sbs_kid_schools(p_me);
  return jsonb_build_object('ok', true, 'kids', (select sbs_kids_out(kids) from accounts where id = p_me), 'schools', sbs_own_schools(p_me), '_mail', sbs_claims_mail(p_me, v_had));
end $$;

create or replace function sbs_kids_out(p_kids jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter', (select t.id from sitters t where t.kid_id = k ->> 'id'), 'id', k -> 'id', 'name', k -> 'name', 'born', k -> 'born', 'usual', k -> 'usual',
    'babysits', coalesce((k ->> 'babysits')::boolean, false) or exists (select 1 from sitters t where t.kid_id = k ->> 'id'),
    'draft', exists (select 1 from sitters t where t.kid_id = k ->> 'id' and t.draft),
    'school', (select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'kind', s.kind) from schools s where s.id = k ->> 'school_id'),
    'no_school', k -> 'no_school',
    'grade', case when (k ->> 'class_year')::int >= sbs_school_year() then sbs_school_year() + 12 - (k ->> 'class_year')::int end) order by n), '[]'::jsonb)
  from jsonb_array_elements(p_kids) with ordinality t(k, n)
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

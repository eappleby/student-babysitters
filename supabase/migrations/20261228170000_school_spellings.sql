-- PS 107, PS107, P.S. 107 and Public School 107 are one school. See ADR 34.

-- A name in plain letters and numbers: no dots, and one space between words.
create function sbs_plain(p_text text) returns text language sql immutable security definer set search_path = public, pg_temp as $$
  select trim(regexp_replace(regexp_replace(lower(p_text), '[.''’]', '', 'g'), '[^a-z0-9]+', ' ', 'g'))
$$;

-- The same with the words schools shorten.
create function sbs_shortened(p_text text) returns text language sql immutable security definer set search_path = public, pg_temp as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(sbs_plain(p_text),
    '\mpublic school\M', 'ps', 'g'), '\mmiddle school\M', 'ms', 'g'), '\mintermediate school\M', 'is', 'g'), '\mhigh school\M', 'hs', 'g'), '\msaint\M', 'st', 'g'), '\mmount\M', 'mt', 'g')
$$;

-- What two spellings of one name have in common.
create function sbs_school_key(p_name text) returns text language sql immutable security definer set search_path = public, pg_temp as $$
  select replace(sbs_shortened(p_name), ' ', '')
$$;

-- Whether every word typed is somewhere in the name, written long or short, or the name is the start of what was typed.
create function sbs_school_found(p_find text, p_name text, p_city text) returns boolean language sql immutable security definer set search_path = public, pg_temp as $$
  select not exists (select 1 from regexp_split_to_table(sbs_plain(p_find), ' ') w where position(w in replace(sbs_plain(p_name), ' ', '') || ' ' || sbs_plain(p_city)) = 0)
    or not exists (select 1 from regexp_split_to_table(sbs_shortened(p_find), ' ') w where position(w in sbs_school_key(p_name) || ' ' || sbs_plain(p_city)) = 0)
    or (length(sbs_school_key(p_name)) >= 4 and sbs_school_key(p_find) ~ ('^' || sbs_school_key(p_name) || '[a-z]'))
$$;

-- The schools near a point, or the ones found by name: PS 107 before PS 1070, then the nearest.
create or replace function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_find text := sbs_line(p, 'find', 80);
  v_key text := sbs_school_key(v_find);
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if not p ? 'find' then return jsonb_build_object('ok', true, 'schools', sbs_schools_near(sbs_num(p, 'lat'), sbs_num(p, 'lng'))); end if;
  if length(v_key) < 2 then return jsonb_build_object('ok', true, 'schools', '[]'::jsonb); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state) order by same desc, miles nulls last, name), '[]'::jsonb)
    from (select id, name, city, state, sbs_school_key(name) ~ ('(^|[^0-9])' || v_key || '([^0-9]|$)') as same,
        sbs_miles(coalesce(sbs_num(p, 'lat'), a.lat), coalesce(sbs_num(p, 'lng'), a.lng), lat, lng) as miles
      from schools where not pending and sbs_school_found(v_find, name, city)
      order by 5 desc, 6 nulls last, name limit 8) s));
end $$;

-- The school with this name in this place, however it is spelled, or a new one for the admin to look at.
create or replace function sbs_school_named(p_by text, p_name text, p_city text, p_state text, p_zip text, p_lat double precision, p_lng double precision)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  select id into v_id from schools where state = p_state and (lower(city) = lower(p_city) or zip = p_zip)
    and (sbs_school_key(name) = sbs_school_key(p_name) and sbs_school_key(p_name) <> '' or lower(name) = lower(p_name)) order by pending, id limit 1;
  if v_id is not null then return v_id; end if;
  insert into schools (name, city, state, zip, lat, lng, pending, added_by) values (p_name, p_city, p_state, p_zip, p_lat, p_lng, true, p_by)
  on conflict do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from schools where lower(name) = lower(p_name) and lower(city) = lower(p_city) and state = p_state;
  end if;
  return v_id;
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

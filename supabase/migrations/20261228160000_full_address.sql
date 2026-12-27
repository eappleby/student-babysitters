-- A home is a whole address, kept in its parts, and a school can be found by
-- name however far away it is. See ADR 34.

-- street, apt, city, state and zip. accounts.address is the same on one line.
alter table accounts add column home jsonb;

create function sbs_home_line(p_home jsonb, p_apt boolean) returns text language sql immutable security definer set search_path = public, pg_temp as $$
  select (p_home ->> 'street') || case when p_apt and p_home ->> 'apt' <> '' then ', ' || (p_home ->> 'apt') else '' end
    || ', ' || (p_home ->> 'city') || ', ' || (p_home ->> 'state') || ' ' || (p_home ->> 'zip')
$$;

-- The ones already whole. Anyone else is asked for theirs.
update accounts a set home = jsonb_build_object('street', x.m[1], 'apt', '', 'city', x.m[2], 'state', upper(x.m[3]), 'zip', x.m[4])
from (select id, regexp_match(address, '^(.*[^\s,]),\s*([^,\d]+),\s*([A-Za-z]{2}),?\s+(\d{5})(?:-\d{4})?$') as m from accounts) x where x.id = a.id and x.m is not null;

-- The schools near a point, or every one with these words in its name or city, nearest first.
create or replace function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_find text := lower(sbs_line(p, 'find', 80));
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if not p ? 'find' then return jsonb_build_object('ok', true, 'schools', sbs_schools_near(sbs_num(p, 'lat'), sbs_num(p, 'lng'))); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state) order by miles nulls last, name), '[]'::jsonb)
    from (select id, name, city, state, sbs_miles(coalesce(sbs_num(p, 'lat'), a.lat), coalesce(sbs_num(p, 'lng'), a.lng), lat, lng) as miles from schools
      where not pending and length(v_find) >= 2
        and not exists (select 1 from regexp_split_to_table(v_find, '\s+') w where position(w in lower(name || ' ' || city)) = 0)
      order by 5 nulls last, name limit 8) s));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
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

create or replace function sbs_place(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_where text := lower(sbs_line(p, 'where', 200));
  a accounts;
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_where = '' then return sbs_no('address'); end if;
  if v_where in (lower(a.address), lower(sbs_home_line(a.home, false))) and a.lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.lat, 'lng', a.lng, 'zip', a.zip);
  end if;
  if v_where = lower(a.place) and a.place_lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.place_lat, 'lng', a.place_lng, 'zip', a.place_zip);
  end if;
  if a.lookups_day = current_date and a.lookups >= 30 then return sbs_no('slow_down'); end if;
  update accounts set lookups = case when lookups_day = current_date then lookups + 1 else 1 end, lookups_day = current_date
  where id = p_me;
  -- Their home comes along so that an address with no state is taken as one nearby.
  return jsonb_build_object('ok', true, 'lookup', true, 'lat', round(a.lat::numeric, 2), 'lng', round(a.lng::numeric, 2));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  h jsonb;
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30),
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  -- The API has checked it and found the point. A save without one leaves the home as it was.
  if jsonb_typeof(p -> 'home') = 'object' then
    h := jsonb_build_object('street', sbs_line(p -> 'home', 'street', 100), 'apt', sbs_line(p -> 'home', 'apt', 20), 'city', sbs_line(p -> 'home', 'city', 60),
      'state', upper(sbs_line(p -> 'home', 'state', 2)), 'zip', sbs_line(p -> 'home', 'zip', 5));
    update accounts set home = h, address = sbs_home_line(h, true), zip = h ->> 'zip',
      lat = round(sbs_num(p, 'lat')::numeric, 3), lng = round(sbs_num(p, 'lng')::numeric, 3) where id = p_me;
  end if;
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

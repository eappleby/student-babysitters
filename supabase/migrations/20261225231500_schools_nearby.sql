-- Schools have a place, so the ones near a home can be offered, and one a
-- parent adds is theirs at once, pending until the platform admin looks.
-- See docs/adr/0017-schools-nearby-and-turnstile.md.

alter table schools add column zip text not null default '' check (zip ~ '^([0-9]{5})?$');
-- The middle of the ZIP code, which is close enough to sort by.
alter table schools add column lat double precision;
alter table schools add column lng double precision;
-- Added by a parent and not looked at yet. Only they and others who typed the same name have it.
alter table schools add column pending boolean not null default false;
alter table schools add column added_by text references accounts (id) on delete set null;
create index schools_added_by on schools (added_by);

alter table join_requests add column school_zip text not null default '' check (school_zip ~ '^([0-9]{5})?$');
alter table join_requests add column school_lat double precision;
alter table join_requests add column school_lng double precision;

-- What was asked for the old way becomes a pending school of the one who asked.
insert into schools (name, city, state, district, pending, added_by)
select distinct on (lower(q.school), lower(q.city), q.state) q.school, q.city, q.state, q.district, true, q.account_id
from school_requests q where q.status = 'pending' and q.account_id is not null
on conflict do nothing;
insert into account_schools (account_id, school_id)
select q.account_id, s.id from school_requests q join schools s on lower(s.name) = lower(q.school) and lower(s.city) = lower(q.city) and s.state = q.state
where q.status = 'pending' and q.account_id is not null on conflict do nothing;

-- The schools shown to others. A pending one is left out.
create or replace function sbs_family_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state,
    'district', s.district) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id
  where x.account_id = p_id and not s.pending
$$;

-- A member's own schools, the pending ones included.
create function sbs_own_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id where x.account_id = p_id
$$;

-- Up to sixty schools within twenty miles of a point, nearest first. One
-- with no place yet comes last, since nothing says how far it is.
create function sbs_schools_near(p_lat double precision, p_lng double precision) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state) order by miles nulls last, name), '[]'::jsonb)
  from (select id, name, city, state, case when lat is not null then sbs_miles(p_lat, p_lng, lat, lng) end as miles
    from schools where not pending and p_lat is not null and p_lng is not null order by 5 nulls last, name limit 60) s
  where miles is null or miles <= 20
$$;

-- The school of that name in that town, made as a pending one when there is none.
create function sbs_school_named(p_by text, p_name text, p_city text, p_state text, p_zip text, p_lat double precision, p_lng double precision)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  insert into schools (name, city, state, zip, lat, lng, pending, added_by) values (p_name, p_city, p_state, p_zip, p_lat, p_lng, true, p_by)
  on conflict do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from schools where lower(name) = lower(p_name) and lower(city) = lower(p_city) and state = p_state;
  end if;
  return v_id;
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_unread(a.id))
  from accounts a where a.id = p_id
$$;

-- The schools near a ZIP code, whose point the Pages Function fills in.
create or replace function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'schools', sbs_schools_near(sbs_num(p, 'lat'), sbs_num(p, 'lng')));
end $$;

-- A member adds a school that is not listed. It is theirs at once.
create function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
    or (select count(*) from account_schools where account_id = p_me) >= 10 then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'));
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending),
    '_mail', case when s.pending and s.added_by = p_me then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'school', s.name) end);
end $$;

create or replace function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
  v_school text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_szip text := case when p ->> 'school_zip' ~ '^[0-9]{5}$' then p ->> 'school_zip' else '' end;
begin
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if p ->> 'role' is null or p ->> 'role' not in ('sitter', 'family') then return sbs_no('role'); end if;
  if coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('zip'); end if;
  if v_school <> '' and (v_city = '' or v_state !~ '^[A-Z]{2}$' or v_szip = '') then return sbs_no('school'); end if;
  delete from join_requests where created_at < now() - interval '7 days';
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  if not exists (select 1 from accounts where email = e) then
    insert into join_requests (email, role, zip, school_id, school, city, state, school_zip, school_lat, school_lng)
    values (e, p ->> 'role', p ->> 'zip', (select id from schools where id = sbs_key(p ->> 'school_id') and v_school = '' and not pending),
      v_school, case when v_school = '' then '' else v_city end, case when v_school = '' then '' else v_state end,
      case when v_school = '' then '' else v_szip end, case when v_school <> '' then sbs_num(p, 'school_lat') end, case when v_school <> '' then sbs_num(p, 'school_lng') end)
    on conflict (email) do update set role = excluded.role, zip = excluded.zip, school_id = excluded.school_id,
      school = excluded.school, city = excluded.city, state = excluded.state,
      school_zip = excluded.school_zip, school_lat = excluded.school_lat, school_lng = excluded.school_lng;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_session(p_email text, p_admin boolean) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v accounts;
  j join_requests;
begin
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
      update accounts set role = j.role, zip = j.zip, address = j.zip where id = v.id;
      if j.school_id is not null then
        insert into account_schools (account_id, school_id) values (v.id, j.school_id) on conflict do nothing;
      elsif j.school <> '' then
        insert into account_schools (account_id, school_id)
        values (v.id, sbs_school_named(v.id, j.school, j.city, j.state, j.school_zip, j.school_lat, j.school_lng)) on conflict do nothing;
      end if;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me(v.id));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb := '[]';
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
  if jsonb_typeof(p -> 'school_ids') = 'array' then
    -- A pending school may be kept by whoever has it, and picked by nobody else.
    select coalesce(array_agg(s.id), '{}') into v_ids from schools s
    where s.id in (select sbs_key(x) from jsonb_array_elements_text(p -> 'school_ids') x)
      and (not s.pending or exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = s.id));
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id)
    select p_me, s.id from schools s where s.id = any (v_ids) limit 10;
  end if;
  -- The parent of the sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) into v_one
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
    where v.account_id = p_me and v.declined_at is null and a.notify order by v.created_at desc limit 1;
    if v_one is not null then v_mail := v_mail || v_one; end if;
    -- The leads of their schools hear of them, or the platform admin when there are none.
    select coalesce(jsonb_agg(jsonb_build_object('kind', 'waiting', 'to', t.email, 'from', v_name)), '[]'::jsonb) into v_one
    from (select distinct a.email from account_schools m join school_leads l on l.school_id = m.school_id join accounts a on a.id = l.account_id
      where m.account_id = p_me and a.status = 'active' and a.notify and a.email is distinct from v_mail -> 0 ->> 'to' limit 3) t;
    v_mail := v_mail || case when jsonb_array_length(v_one) > 0 or jsonb_array_length(v_mail) > 0 then v_one
      else jsonb_build_array(jsonb_build_object('kind', 'waiting', 'admins', true, 'from', v_name)) end;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_standing(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'pending', s.pending,
      'led', exists (select 1 from school_leads l join accounts a on a.id = l.account_id where l.school_id = s.id and a.status = 'active'),
      'lead', exists (select 1 from school_leads l where l.school_id = s.id and l.account_id = p_me),
      'offered', exists (select 1 from lead_offers f where f.school_id = s.id and f.account_id = p_me)) order by s.name), '[]'::jsonb)
    from account_schools m join schools s on s.id = m.school_id where m.account_id = p_me));
end $$;

create or replace function sbs_offer_lead(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_school text := sbs_key(p ->> 'school_id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if not exists (select 1 from account_schools m join schools s on s.id = m.school_id where m.account_id = p_me and m.school_id = v_school and not s.pending) then return sbs_no('not_found'); end if;
  if exists (select 1 from school_leads where account_id = p_me and school_id = v_school) then return jsonb_build_object('ok', true); end if;
  insert into lead_offers (school_id, account_id) values (v_school, p_me) on conflict do nothing;
  if not found then return jsonb_build_object('ok', true); end if;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'offer', 'admins', true,
    'from', (select name from accounts where id = p_me), 'school', (select name from schools where id = v_school)));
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
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state,
        'district', s.district, 'leads', (select coalesce(jsonb_agg(sbs_person(l.account_id) order by l.created_at), '[]'::jsonb) from school_leads l where l.school_id = s.id),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
end $$;

-- The platform admin lists a school a parent added, or takes it away from everyone who has it.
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
    insert into schools (name, city, state, district, zip, lat, lng)
    values (v_name, v_city, v_state, sbs_line(p, 'district', 120), p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'))
    returning id into v_id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_add_school', jsonb_build_object('school', v_id));
  else
    update schools set pending = false, zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

drop function sbs_school_request(text, jsonb);
drop function sbs_school_list();
drop table school_requests;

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

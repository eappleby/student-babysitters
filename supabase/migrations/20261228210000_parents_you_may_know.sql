-- A member is asked which parents at their kids' schools and near them they
-- know. Approved members see full names, unless a parent shows a last initial.
-- See ADR 40.

alter table accounts add column initial_only boolean not null default false;

-- Whether a reader is shown someone's whole name: they have to do with each other, or the reader is approved and the other has not held it back.
create function sbs_full_name(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_open_to(p_me, p_id) or (not sbs_guest(p_me) and not coalesce((select initial_only from accounts where id = p_id), true))
$$;

-- Parents the reader may know and has not said so of: the same grade, the same school, or within about a mile
-- of the moved point distance is measured from. No distance is given. Sixty at a time.
create function sbs_may_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me accounts;
  v_looks int;
  v_max int := case when sbs_bool(p, 'all') then 300 else 60 end;
  v_people jsonb;
  v_more boolean;
begin
  select * into me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if me.by_link then return sbs_no('by_link'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id),
      'why', case x.rank when 0 then 'class' when 1 then 'school' else 'near' end, 'at', coalesce(x.class ->> 'school', x.school, ''), 'grade', (x.class ->> 'grade')::int)
      order by x.n) filter (where x.n <= v_max), '[]'::jsonb), count(*) > v_max
  into v_people, v_more
  from (select c.*, row_number() over (order by c.rank, (c.class ->> 'grade')::int, c.school, c.miles nulls last, c.name, c.id) as n
    from (select b.*, case when b.class is not null then 0 when b.school is not null then 1 else 2 end as rank
      from (select a.id, a.name,
          (select jsonb_build_object('school', k.school, 'grade', k.grade) from sbs_classes(p_me, a.id) k order by k.grade, k.school limit 1) as class,
          (select min(s.name) from account_schools m join account_schools t on t.school_id = m.school_id join schools s on s.id = m.school_id
            where m.account_id = p_me and t.account_id = a.id and not s.pending) as school,
          case when a.area_lat is not null and me.lat is not null then sbs_miles(a.area_lat, a.area_lng, me.lat, me.lng) end as miles
        from accounts a
        where a.id <> p_me and a.status = 'active' and not a.by_link and a.welcomed_at is not null and not sbs_blocked(p_me, a.id) and not sbs_knows(p_me, a.id)
          and a.id not in (select y.id from sbs_says(p_me) y)) b) c
    where c.class is not null or c.school is not null or c.miles <= 1) x;
  return jsonb_build_object('ok', true, 'people', v_people, 'more', v_more) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_named(p_me text, p_id text) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_full_name(p_me, p_id) then name else sbs_short(name) end from accounts where id = p_id
$$;

create or replace function sbs_second(p_me text, p_id text) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select case when sbs_full_name(p_me, p_id) then name else sbs_short(name) end from partners where account_id = p_id and agreed_at is not null), '')
$$;

create or replace function sbs_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from requests where (from_id, to_id) in ((p_me, v_other), (v_other, p_me))) then return sbs_no('not_found'); end if;
  update requests set from_read_at = now() where from_id = p_me and to_id = v_other;
  update requests set to_read_at = now() where to_id = p_me and from_id = v_other;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'talk', jsonb_build_object('other', sbs_person(p_me, v_other),
    'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'open', exists (select 1 from requests where (from_id, to_id) in ((p_me, v_other), (v_other, p_me)) and status in ('sent', 'accepted', 'chat')) and not sbs_blocked(p_me, v_other) and sbs_active(v_other),
    -- They came by a link and wrote, and nobody has confirmed them.
    'unconfirmed', sbs_guest(v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me)
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null and v.declined_at is null),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from requests r left join sitters s on s.id = r.sitter_id where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) and r.status in ('sent', 'accepted') and not sbs_over(r)),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, r.sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) order by m.created_at desc limit 500) m)));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify, 'initial_only', a.initial_only,
    'role', a.role, 'kids', sbs_kids_out(a.kids),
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
    initial_only = case when p ->> 'initial_only' in ('true', 'false') then (p ->> 'initial_only')::boolean else initial_only end,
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

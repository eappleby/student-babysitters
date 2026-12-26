-- Ten things Evan asked for on 2026-12-26: blocking a parent, what a sitter
-- needs to know for a sit, reminders, deleting an account, sits past
-- midnight, dates that are partly taken, changing a request, sits that
-- repeat, and a second parent on an account. See ADR 20.

-- ---------------------------------------------------------------------
-- Tables.
-- ---------------------------------------------------------------------

-- A member who wants nothing to do with another. It works both ways, and only the one who did it is told.
create table blocks (
  account_id text not null references accounts (id) on delete cascade,
  other_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (account_id, other_id),
  check (account_id <> other_id)
);
create index blocks_other on blocks (other_id);

-- A second parent, who signs in to the same account with an email of their own.
create table partners (
  email text primary key check (sbs_email_ok(email) and email = lower(email)),
  account_id text not null unique references accounts (id) on delete cascade,
  name text not null check (length(name) between 1 and 80),
  -- When they said they are 18 or older and agreed to the terms. They get no email about requests before that.
  agreed_at timestamptz,
  created_at timestamptz not null default now()
);

alter table blocks enable row level security;
alter table partners enable row level security;
revoke all on blocks, partners from anon, authenticated;

-- What this family last told a sitter, to start the next one from:
-- {"contact": "", "health": "", "routine": "", "other": ""}.
alter table accounts add column sit_info jsonb not null default '{}';

-- Sits asked for together share series, the id of the first of them. The conversation is on that one.
alter table requests add column series text references requests (id) on delete set null;
create index requests_series on requests (series);
-- Where the sit is and what the sitter needs to know. The sitter's parent
-- sees both from when the request is accepted until a day after the sit,
-- and sbs_daily() empties them a week after.
alter table requests add column address text not null default '' check (length(address) <= 200);
alter table requests add column info jsonb not null default '{}';
-- Another date or time one parent asked the other for: {"by", "day", "start", "end"}.
alter table requests add column change jsonb;
alter table requests add column reminded_at timestamptz;
alter table requests add column asked_at timestamptz;

-- Which of two parents on an account wrote it, when it was the second.
alter table messages add column signed text not null default '';

-- What someone reported outlives their account.
alter table reports alter column reporter_id drop not null;
alter table reports drop constraint reports_reporter_id_fkey;
alter table reports add constraint reports_reporter_id_fkey foreign key (reporter_id) references accounts (id) on delete set null;

-- ---------------------------------------------------------------------
-- Time. An end at or before 4 in the morning that is not after its start is
-- the next day's, so 18:00 to 01:00 is seven hours on the date it starts.
-- ---------------------------------------------------------------------

create function sbs_span_ok(st time, en time) returns boolean language sql immutable as $$
  select coalesce(en > st or (en <= '04:00' and st >= '06:00'), false)
$$;

create function sbs_mins(st time, en time) returns int language sql immutable as $$
  select (extract(epoch from (en - st))::int / 60 + 1440) % 1440
$$;

-- A stretch of time as minutes from the midnight its date began at.
create function sbs_stretch(st time, en time) returns int4range language sql immutable as $$
  select case when sbs_span_ok(st, en) then int4range(extract(epoch from st)::int / 60, extract(epoch from st)::int / 60 + sbs_mins(st, en)) end
$$;

create function sbs_clock(m int) returns text language sql immutable as $$
  select to_char(make_time((m / 60) % 24, m % 60, 0), 'HH24:MI')
$$;

alter table sitter_days drop constraint sitter_days_check;
alter table sitter_days add constraint sitter_days_check
  check (off or (start_time is not null and end_time is not null and sbs_span_ok(start_time, end_time)));

-- When a sit ends, on the clock where it is.
create function sbs_ends(r requests) returns timestamp language sql immutable as $$
  select r.day + coalesce(r.end_time, '23:59'::time) + case when r.end_time <= r.start_time then interval '1 day' else interval '0' end
$$;

create or replace function sbs_over(r requests) returns boolean language sql stable as $$
  select r.day is not null and sbs_ends(r) at time zone 'Pacific/Honolulu' < now()
$$;

-- The stretches of a date a sitter is free, as minutes, with accepted sits taken out. p_but is a request to leave in.
create function sbs_free(s sitters, d date, p_but text default null) returns int4multirange language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select range_agg(f) from unnest(
      int4multirange(sbs_stretch(w[1], w[2])) - coalesce((select range_agg(coalesce(sbs_stretch(q.start_time, q.end_time), int4range(0, 2880)))
        from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day = d and q.id is distinct from p_but), '{}'::int4multirange)) f
    where upper(f) - lower(f) >= 30), '{}'::int4multirange)
  from (select sbs_window(s, d) as w) x
$$;

-- Whether a sit fits: inside a free stretch of that date and no longer than
-- the sitter sits. With no times, whether any of the date is free.
drop function sbs_fits(sitters, date, time, time);
create function sbs_fits(s sitters, d date, st time, en time, p_but text default null) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select case when st is null or en is null then not isempty(f)
    else coalesce(sbs_mins(st, en) <= s.max_hours * 60 and f @> sbs_stretch(st, en), false) end
  from (select sbs_free(s, d, p_but) as f) x
$$;

-- Whether a sitter already has an accepted sit then.
create function sbs_taken(p_sitter text, d date, st time, en time, p_but text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from requests q where q.sitter_id = p_sitter and q.status = 'accepted' and q.day = d and q.id <> p_but
    and coalesce(sbs_stretch(q.start_time, q.end_time) && sbs_stretch(st, en), true))
$$;

create function sbs_blocked(a text, b text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from blocks where (account_id = a and other_id = b) or (account_id = b and other_id = a))
$$;

-- The hours of a week, keeping only days with a start and an end that can follow it.
create or replace function sbs_hours(j jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(d::text, jsonb_build_array(j -> d::text ->> 0, j -> d::text ->> 1)), '{}'::jsonb)
  from generate_series(0, 6) d
  where jsonb_typeof(j -> d::text) = 'array' and sbs_span_ok(sbs_time(j -> d::text ->> 0), sbs_time(j -> d::text ->> 1))
$$;

create or replace function sbs_set_day(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_day is null or v_day < current_date or v_day > current_date + 366 then return sbs_no('day'); end if;
  if p ->> 'mode' = 'week' then
    delete from sitter_days where sitter_id = v_id and day = v_day;
  elsif p ->> 'mode' = 'off' then
    insert into sitter_days (sitter_id, day, off) values (v_id, v_day, true)
    on conflict (sitter_id, day) do update set off = true, start_time = null, end_time = null;
  elsif p ->> 'mode' = 'hours' and sbs_span_ok(v_start, v_end) then
    insert into sitter_days (sitter_id, day, off, start_time, end_time) values (v_id, v_day, false, v_start, v_end)
    on conflict (sitter_id, day) do update set off = false, start_time = excluded.start_time, end_time = excluded.end_time;
  else
    return sbs_no('when');
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_set_days(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_from date := sbs_date(p ->> 'from');
  v_to date := sbs_date(p ->> 'to');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_days text[] := sbs_pick(p, 'days', array['0', '1', '2', '3', '4', '5', '6']);
  v_mode text := p ->> 'mode';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_from is null or v_to is null or v_to < v_from or v_from < current_date or v_to > current_date + 366 then return sbs_no('range'); end if;
  if cardinality(v_days) = 0 then return sbs_no('days'); end if;
  if v_mode is null or v_mode not in ('week', 'off', 'hours') or (v_mode = 'hours' and not sbs_span_ok(v_start, v_end)) then return sbs_no('hours'); end if;
  delete from sitter_days where sitter_id = v_id and day between v_from and v_to and extract(dow from day)::int::text = any (v_days);
  if v_mode <> 'week' then
    insert into sitter_days (sitter_id, day, off, start_time, end_time)
    select v_id, g.d::date, v_mode = 'off', case when v_mode = 'hours' then v_start end, case when v_mode = 'hours' then v_end end
    from generate_series(v_from::timestamp, v_to, interval '1 day') g (d) where extract(dow from g.d)::int::text = any (v_days);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Neither of two parents where one blocked the other sees the other's sitters.
create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and ((s.visible_to = 'everyone' and not sbs_guest(p_me) and not sbs_guest(s.account_id))
        or sbs_knows(s.account_id, p_me)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        or (s.visible_to = 'school' and not sbs_guest(p_me) and not sbs_guest(s.account_id) and exists (
          select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
          where mine.account_id = p_me and theirs.account_id = s.account_id))
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

create or replace function sbs_askable(p_me text, p_sitter text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.name <> '' and not sbs_blocked(p_me, a.id) and (sbs_knows(p_me, a.id)
    or exists (select 1 from requests q where q.sitter_id = p_sitter and q.from_id = a.id and q.status = 'accepted' and q.day <= current_date))
$$;

create or replace function sbs_joined(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'sitters', x.sitters, 'avatar', x.face ->> 0, 'color', x.face ->> 1) order by x.at desc), '[]'::jsonb)
  from (select a.id, a.name, string_agg(s.first_name, ' and ' order by s.first_name) as sitters, max(v.created_at) as at,
      to_jsonb(string_to_array(min(s.avatar || ' ' || s.color), ' ')) as face
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.declined_at is null and (v.confirmed_at is null or not sbs_guest(p_me)) and a.by_link and not sbs_blocked(p_me, a.id) and a.status = 'active' and a.name <> '' group by a.id, a.name) x
$$;

-- Unread by conversation. Sits asked for together have one, on the first of them.
create or replace function sbs_unread_talk(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from requests r
  where p_me in (r.from_id, r.to_id) and (r.series is null or r.series = r.id) and r.last_by is distinct from p_me
    and coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity') < r.last_at
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name) order by o.name), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_unread(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_key text := md5(e);
begin
  if not sbs_email_ok(e) then return false; end if;
  if exists (select 1 from accounts where email = e and status <> 'active') then return false; end if;
  select id into v_sitter from sbs_linked(p_token);
  if v_sitter is not null and (select count(*) from link_visits where sitter_id = v_sitter and created_at > now() - interval '1 day') < 50 then
    insert into link_visits (sitter_id, email) values (v_sitter, e) on conflict do nothing;
  end if;
  if not coalesce(p_admin, false) and not exists (select 1 from accounts where email = e) and not sbs_invited(e) and not sbs_came(e) and not sbs_applied(e)
    and not exists (select 1 from partners x where x.email = e and sbs_active(x.account_id)) then return false; end if;
  if (select count(*) from audit_log where actor_id = v_key and action = 'sign_in' and created_at > now() - interval '15 minutes') >= 10 then
    return false;
  end if;
  insert into audit_log (actor_id, action) values (v_key, 'sign_in');
  return true;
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
    return jsonb_build_object('ok', true, 'me', sbs_me(x.account_id) || jsonb_build_object('owner', false, 'login', x.email, 'called', x.name, 'agreed', x.agreed_at is not null));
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
  return jsonb_build_object('ok', true, 'me', sbs_me(v.id) || jsonb_build_object('owner', true, 'login', v.email, 'called', v.name, 'agreed', true));
end $$;

create or replace function sbs_sitters(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lat double precision := sbs_num(p, 'lat');
  v_lng double precision := sbs_num(p, 'lng');
  v_zip text := case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_kids int := least(greatest(coalesce(sbs_int(p, 'kids'), 1), 1), 8);
  v_ages text[] := sbs_pick(p, 'ages', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_hours numeric;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_span_ok(v_start, v_end) then
    v_hours := round(sbs_mins(v_start, v_end) / 15.0) / 4;
  end if;
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, x) || jsonb_build_object(
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- When they are free on the date searched: the stretch that holds the times asked for, or the longest.
        'free', case when v_day is not null then (select jsonb_build_array(sbs_clock(lower(f)), sbs_clock(upper(f))) from unnest(sbs_free(x, v_day)) f
          order by coalesce(f @> sbs_stretch(v_start, v_end), false) desc, upper(f) - lower(f) desc limit 1) end) order by x.first_name), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and sbs_sees(p_me, s) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (v_lat is null or v_lng is null or sbs_in_area(s, v_lat, v_lng, v_zip))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x));
end $$;

create or replace function sbs_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_lat double precision := sbs_num(p, 'lat');
  v_lng double precision := sbs_num(p, 'lng');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'sitter', sbs_card(p_me, s) || jsonb_build_object(
    'since', (select created_at from accounts where id = s.account_id),
    -- How many times the viewer has hired them.
    'hired', (select count(*) from requests q where q.sitter_id = s.id and q.from_id = p_me
      and q.status = 'accepted' and q.day <= current_date),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    -- spans are the stretches of that date still open. start and end are the first and the last of them.
    'calendar', (
      select coalesce(jsonb_agg(jsonb_build_object('day', g.d::date, 'start', sbs_clock(lower(x.f)), 'end', sbs_clock(upper(x.f)),
        'spans', (select jsonb_agg(jsonb_build_array(sbs_clock(lower(u)), sbs_clock(upper(u))) order by lower(u)) from unnest(x.f) u)) order by g.d), '[]'::jsonb)
      from generate_series(current_date::timestamp, current_date + 92, interval '1 day') g (d),
        lateral (select sbs_free(s, g.d::date) as f) x
      where not isempty(x.f)),
    'recommendations', (
      select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(r.author_id), 'relation', r.relation,
        'note', r.note, 'at', r.created_at, 'mine', r.author_id = p_me) order by r.created_at desc), '[]'::jsonb)
      from recommendations r join accounts a on a.id = r.author_id
      where r.sitter_id = s.id and a.status = 'active'),
    'may_refer', sbs_may_refer(p_me, s.id),
    -- A request of theirs that is still ahead: waiting for an answer, or accepted and not yet past.
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= current_date)))
      order by q.created_at desc limit 1)));
end $$;

create or replace function sbs_member(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into a from accounts where id = sbs_key(p ->> 'id') and status = 'active'
    and not exists (select 1 from blocks b where b.account_id = accounts.id and b.other_id = p_me);
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'member', sbs_person(a.id) || jsonb_build_object(
    'since', a.created_at, 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(a.id), 'blocked', sbs_blocked(p_me, a.id), 'schools', sbs_family_schools(a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

-- ---------------------------------------------------------------------
-- Requests.
-- ---------------------------------------------------------------------

-- Marks the conversation of a request as new for the other parent, and read by this one.
create function sbs_touch(p_me text, r requests) returns void language sql security definer set search_path = public, pg_temp as $$
  update requests set last_at = now(), last_by = p_me,
    from_read_at = case when from_id = p_me then now() else from_read_at end,
    to_read_at = case when to_id = p_me then now() else to_read_at end
  where id = coalesce(r.series, r.id)
$$;

-- An email to the other parent of a request, or null when they want none.
create function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', (select name from accounts where id = p_me), 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.notify
$$;

-- What the page may send about a sit, cleaned.
create function sbs_info(p jsonb) returns jsonb language sql immutable as $$
  select jsonb_build_object('contact', sbs_line(p, 'contact', 200), 'health', sbs_txt(p, 'health', 600),
    'routine', sbs_txt(p, 'routine', 600), 'other', sbs_txt(p, 'other', 600))
$$;

-- Sits asked for together are one line while they wait or are ahead, the
-- soonest, with more saying how many follow. Each one that is past has its own.
create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'waiting', sbs_waiting(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(case when r.from_id = p_me then r.to_id else r.from_id end),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'last_at', h.last_at, 'more', r.n - 1,
      'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end,
      'preview', (select left(m.body, 90) from messages m where m.request_id = h.id order by m.created_at desc limit 1),
      'unread', h.last_by is distinct from p_me
        and coalesce(case when h.from_id = p_me then h.from_read_at else h.to_read_at end, '-infinity') < h.last_at)
      order by h.last_at desc, r.day desc), '[]'::jsonb)
    from (select q.*, row_number() over w as k, count(*) over (partition by q.line) as n
        from (select x.*, case when x.series is null or (x.status = 'accepted' and x.day < current_date) then x.id else x.series || x.status end as line
          from requests x where p_me in (x.from_id, x.to_id) order by x.last_at desc limit 600) q
        window w as (partition by q.line order by q.day)) r
    join requests h on h.id = coalesce(r.series, r.id)
    where r.k = 1));
end $$;

create or replace function sbs_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_other text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  v_other := case when r.from_id = p_me then r.to_id else r.from_id end;
  if r.from_id = p_me then
    update requests set from_read_at = now() where id = coalesce(r.series, r.id);
  else
    update requests set to_read_at = now() where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(v_other), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'confirmed', exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' then (select phone from accounts where id = v_other) else '' end,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status, 'at', r.created_at,
    'hire_again', r.hire_again,
    'feedback_note', case when r.to_id = p_me or r.from_id = p_me then r.feedback_note else '' end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then sbs_info(r.info) || jsonb_build_object('address', r.address) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'signed', m.signed, 'body', m.body,
      'at', m.created_at) order by m.created_at), '[]'::jsonb) from messages m where m.request_id = coalesce(r.series, r.id))));
end $$;

-- repeat is how many weeks running to ask for, on the same day of the week.
-- Dates the sitter is not free on are left out, and skipped says which.
create or replace function sbs_send_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  me accounts;
  r requests;
  v_id text;
  v_first text;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_who jsonb := sbs_counts(p -> 'who', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_kids int := coalesce((select sum(value::int) from jsonb_each_text(v_who)), sbs_int(p, 'kids'), 1);
  v_weeks int := least(greatest(coalesce(sbs_int(p, 'repeat'), 1), 1), 12);
  v_note text := sbs_txt(p, 'note', 1000);
  v_address text := sbs_line(p, 'address', 200);
  v_skipped jsonb := '[]';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  select * into me from accounts where id = p_me;
  if me.name = '' then return sbs_no('name'); end if;
  if v_kids not between 1 and 8 then return sbs_no('kids'); end if;
  if v_kids > s.max_kids then return sbs_no('too_many_kids'); end if;
  if cardinality(s.ages) > 0 and exists (select 1 from jsonb_object_keys(v_who) k where k <> all (s.ages)) then return sbs_no('ages'); end if;
  if v_day is null or not sbs_span_ok(v_start, v_end) then return sbs_no('when'); end if;
  if v_day < current_date or v_day > current_date + 366 then return sbs_no('day'); end if;
  if not sbs_fits(s, v_day, v_start, v_end) then return sbs_no('not_free'); end if;
  if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  for i in 0 .. v_weeks - 1 loop
    if not sbs_fits(s, v_day + 7 * i, v_start, v_end) then
      v_skipped := v_skipped || to_jsonb(v_day + 7 * i);
      continue;
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, last_by, series, address, info)
    values (s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, v_first,
      case when p ? 'address' then v_address else me.address end, sbs_info(me.sit_info))
    returning id into v_id;
    if v_first is null then v_first := v_id; end if;
  end loop;
  update requests set series = id where id = v_first and exists (select 1 from requests x where x.series = v_first);
  if v_note <> '' then
    insert into messages (request_id, author_id, body, signed) values (v_first, p_me, v_note, coalesce((select name from partners where email = p ->> '_by'), ''));
  end if;
  select * into r from requests where id = v_first;
  return jsonb_build_object('ok', true, 'id', v_first, 'skipped', v_skipped, '_mail', sbs_tell(p_me, r, 'request'));
end $$;

-- Answers a request, or all the ones asked for together. Accepting leaves
-- out any date the sitter has since been taken on.
create or replace function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and to_id = p_me and status = 'sent';
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    if sbs_over(r) then return sbs_no('past'); end if;
    if sbs_guest(r.from_id) and not exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null) then
      return sbs_no('unconfirmed');
    end if;
    if sbs_taken(r.sitter_id, r.day, r.start_time, r.end_time, r.id) then return sbs_no('taken'); end if;
  end if;
  update requests q set decided_at = now(),
    status = case when v_accept and not sbs_over(q) and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id) then 'accepted' else 'declined' end
  where q.status = 'sent' and (q.id = r.id or q.series = r.series);
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, case when v_accept then 'accepted' else 'declined' end));
end $$;

-- Cancels one sit, or with all every one asked for with it that is still
-- ahead. Ones still waiting for an answer are canceled together.
create or replace function sbs_cancel_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  -- What happened stays on the record.
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set status = 'canceled', change = null
  where q.id = r.id or (q.series = r.series and q.status in ('sent', 'accepted') and not sbs_over(q) and (r.status = 'sent' or sbs_bool(p, 'all')));
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, 'canceled'));
end $$;

-- Another date or time for a sit. Before it is accepted the parent who
-- asked simply changes it. After, the other parent has to agree.
create function sbs_change_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  s sitters;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id)
    and (status = 'accepted' or (status = 'sent' and from_id = p_me and series is null));
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  if v_day is null or not sbs_span_ok(v_start, v_end) then return sbs_no('when'); end if;
  if v_day < current_date or v_day > current_date + 366 then return sbs_no('day'); end if;
  if (v_day, v_start, v_end) = (r.day, r.start_time, r.end_time) then return sbs_no('same'); end if;
  select * into s from sitters where id = r.sitter_id;
  if not found then return sbs_no('not_found'); end if;
  -- A sitter's own parent may go past the hours on the page, but not into another sit.
  if r.from_id = p_me and not sbs_fits(s, v_day, v_start, v_end, r.id) then return sbs_no('not_free'); end if;
  if sbs_taken(r.sitter_id, v_day, v_start, v_end, r.id) then return sbs_no('taken'); end if;
  if r.status = 'sent' then
    update requests set day = v_day, start_time = v_start, end_time = v_end where id = r.id returning * into r;
  else
    update requests set change = jsonb_build_object('by', p_me, 'day', v_day, 'start', to_char(v_start, 'HH24:MI'), 'end', to_char(v_end, 'HH24:MI')) where id = r.id;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'asked', r.status = 'accepted', '_mail', sbs_tell(p_me, r, case when r.status = 'accepted' then 'change' else 'changed' end));
end $$;

-- The other parent agrees to a change or keeps the sit as it was. The one who asked may take it back.
create function sbs_answer_change(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status = 'accepted' and change is not null;
  if not found or (v_accept and r.change ->> 'by' = p_me) then return sbs_no('not_found'); end if;
  if v_accept then
    if (r.change ->> 'day')::date < current_date then return sbs_no('past'); end if;
    if sbs_taken(r.sitter_id, (r.change ->> 'day')::date, (r.change ->> 'start')::time, (r.change ->> 'end')::time, r.id) then return sbs_no('taken'); end if;
    update requests set day = (r.change ->> 'day')::date, start_time = (r.change ->> 'start')::time, end_time = (r.change ->> 'end')::time, change = null, reminded_at = null
    where id = r.id returning * into r;
  else
    update requests set change = null where id = r.id;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', case when v_accept then sbs_tell(p_me, r, 'changed') when r.change ->> 'by' <> p_me then sbs_tell(p_me, r, 'kept') end);
end $$;

-- What the sitter needs to know, from the parent who is hiring. It is kept to start the next one from, apart from the address.
create function sbs_set_sit(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and from_id = p_me and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set address = sbs_line(p, 'address', 200), info = sbs_info(p)
  where q.id = r.id or (q.series = r.series and q.status in ('sent', 'accepted') and not sbs_over(q));
  update accounts set sit_info = sbs_info(p) where id = p_me;
  if r.status = 'accepted' then perform sbs_touch(p_me, r); end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_send_message(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  h requests;
  v_body text := sbs_txt(p, 'body', 2000);
  v_seen timestamptz;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  if sbs_blocked(r.from_id, r.to_id) then return sbs_no('blocked'); end if;
  if r.status not in ('sent', 'accepted', 'chat') then return sbs_no('closed'); end if;
  if (select count(*) from messages where author_id = p_me and created_at > now() - interval '1 day') >= 200 then
    return sbs_no('slow_down');
  end if;
  select * into h from requests where id = coalesce(r.series, r.id);
  insert into messages (request_id, author_id, body, signed) values (h.id, p_me, v_body, coalesce((select name from partners where email = p ->> '_by'), ''));
  v_seen := case when h.from_id = p_me then h.to_read_at else h.from_read_at end;
  perform sbs_touch(p_me, h);
  -- One email for a run of messages: none while an earlier one is still unread.
  return jsonb_build_object('ok', true, '_mail', case
    when h.last_by is distinct from p_me or coalesce(v_seen, '-infinity') >= h.last_at then sbs_tell(p_me, r, 'message') end);
end $$;

create or replace function sbs_message_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_to text := sbs_key(p ->> 'account_id');
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if sbs_txt(p, 'body', 2000) = '' then return sbs_no('body'); end if;
  if p ->> 'sitter_id' is not null then
    select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
    if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
    v_to := s.account_id;
  end if;
  if v_to = p_me then return sbs_no('self'); end if;
  if not sbs_active(v_to) then return sbs_no('not_found'); end if;
  if sbs_blocked(p_me, v_to) then return sbs_no('blocked'); end if;
  if s.id is null and sbs_guest(p_me) and not sbs_knows(v_to, p_me)
    and not exists (select 1 from requests where p_me in (from_id, to_id) and v_to in (from_id, to_id)) then return sbs_no('by_link'); end if;
  select id into v_id from requests
  where status = 'chat' and sitter_id is not distinct from s.id
    and ((from_id = p_me and to_id = v_to) or (from_id = v_to and to_id = p_me))
  order by created_at desc limit 1;
  if v_id is null then
    if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= 10 then
      return sbs_no('slow_down');
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, status)
    values (s.id, coalesce(s.first_name, ''), p_me, v_to, 'chat') returning id into v_id;
  end if;
  return sbs_send_message(p_me, jsonb_build_object('id', v_id, 'body', p ->> 'body', '_by', p ->> '_by')) || jsonb_build_object('id', v_id);
end $$;

-- A report shows what was noted when someone it is about left.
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
        'leads', (select coalesce(jsonb_agg(sbs_person(l.account_id) order by l.created_at), '[]'::jsonb) from school_leads l where l.school_id = s.id),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
end $$;

-- ---------------------------------------------------------------------
-- Blocking, a second parent, and leaving.
-- ---------------------------------------------------------------------

-- Blocks a parent or takes it back. Whatever is still ahead between the two is canceled, and the other is told only that.
create function sbs_block(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
  v_mail jsonb := '[]';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_other = p_me then return sbs_no('self'); end if;
  if not exists (select 1 from accounts where id = v_other) then return sbs_no('not_found'); end if;
  if not sbs_bool(p, 'on') then
    delete from blocks where account_id = p_me and other_id = v_other;
    return jsonb_build_object('ok', true, 'me', sbs_me(p_me));
  end if;
  insert into blocks (account_id, other_id) values (p_me, v_other) on conflict do nothing;
  delete from connections where account_id = p_me and other_id = v_other;
  delete from saved v using sitters s where s.id = v.sitter_id and ((v.account_id = p_me and s.account_id = v_other) or (v.account_id = v_other and s.account_id = p_me));
  with gone as (
    update requests q set status = 'canceled', change = null
    where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id) and q.status in ('sent', 'accepted') and not sbs_over(q) returning q.*)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from (select distinct on (coalesce(g.series, g.id)) sbs_tell(p_me, g::requests, 'canceled') as m from gone g order by coalesce(g.series, g.id), g.day) x where x.m is not null;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

-- Whether the person signed in is the one the account belongs to, and not the second parent.
create function sbs_owner(p_me text, p jsonb) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from accounts where id = p_me and email = p ->> '_by')
$$;

create function sbs_add_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p ->> 'email', '')));
  v_name text := sbs_line(p, 'name', 80);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_owner(p_me, p) then return sbs_no('owner'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if v_name = '' then return sbs_no('fields'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if exists (select 1 from accounts where email = e) or exists (select 1 from partners where email = e and account_id <> p_me) then return sbs_no('has_account'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_partner' and created_at > now() - interval '1 day') >= 5 then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_partner');
  delete from partners where account_id = p_me;
  insert into partners (email, account_id, name) values (e, p_me, v_name);
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', jsonb_build_object('kind', 'partner', 'to', e, 'from', (select name from accounts where id = p_me)));
end $$;

-- The second parent says they are an adult and agree to the terms.
create function sbs_partner_agree(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update partners set agreed_at = coalesce(agreed_at, now()) where account_id = p_me and email = p ->> '_by';
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- The owner takes the second parent off, or the second parent leaves.
create function sbs_remove_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from partners where account_id = p_me and (sbs_owner(p_me, p) or email = p ->> '_by');
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me));
end $$;

-- The second parents of the accounts these emails belong to, so both hear what one is told.
create function sbs_also(p_emails text[]) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_object_agg(a.email, x.email), '{}'::jsonb) from accounts a join partners x on x.account_id = a.id
  where a.email = any (p_emails) and x.agreed_at is not null
$$;

-- Deletes an account and everything tied to it. Parents with a sit still
-- ahead are told it is off. A report about them keeps who it was about.
-- _gone is the emails whose sign-in the Pages Function deletes too.
create function sbs_delete_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_mail jsonb;
  v_gone text[];
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_owner(p_me, p) then return sbs_no('owner'); end if;
  select * into a from accounts where id = p_me;
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from (select distinct on (coalesce(q.series, q.id)) sbs_tell(p_me, q::requests, 'left') as m from requests q
    where p_me in (q.from_id, q.to_id) and q.status in ('sent', 'accepted') and not sbs_over(q) order by coalesce(q.series, q.id), q.day) x where x.m is not null;
  update reports set admin_note = btrim(admin_note || ' About ' || a.name || ', ' || a.email || ', who deleted their account.')
  where status = 'open' and (account_id = p_me or sitter_id in (select id from sitters where account_id = p_me)
    or request_id in (select id from requests where p_me in (from_id, to_id)));
  select array_agg(e) into v_gone from (select a.email as e union select email from partners where account_id = p_me) t;
  delete from invitations where email = a.email;
  delete from join_requests where email = a.email;
  delete from referral_asks where email = a.email;
  delete from link_visits where email = a.email;
  delete from accounts where id = p_me;
  return jsonb_build_object('ok', true, '_mail', v_mail, '_gone', to_jsonb(v_gone));
end $$;

-- ---------------------------------------------------------------------
-- Once a day. Supabase's scheduler calls the site, which runs this and
-- sends what it answers. It is safe to run at any time and any number of
-- times: each email is due once. Before 15:00 UTC nothing is, so that it
-- is morning and the same date everywhere in the country.
-- ---------------------------------------------------------------------

create function sbs_daily(p_now timestamptz default now()) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_today date := (p_now at time zone 'utc')::date;
  v_mail jsonb := '[]';
  v_more jsonb;
begin
  -- A week after a sit, or once it is off, where it was and what the sitter was told are emptied.
  update requests set address = '', info = '{}'
  where (address <> '' or info <> '{}') and (status in ('declined', 'canceled') or sbs_ends(requests) < p_now at time zone 'utc' - interval '7 days');
  if extract(hour from p_now at time zone 'utc') < 15 then return '[]'; end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_more from (select sbs_tell(d.to_id, d::requests, 'after') as m from due d) x where x.m is not null;
  return v_mail || v_more;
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

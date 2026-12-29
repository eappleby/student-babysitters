-- Admin has pages of its own: an overview, reports, messages, parents, sitters, bookings, schools, invitations
-- and what the admins did. Each asks for its own part. Nothing here gives an admin what two parents wrote to each
-- other, house info or a street address. See ADR 73.

-- Where a report was sent from, as the page's address.
alter table reports add column sent_from text not null default '' check (length(sent_from) <= 120);

drop function sbs_admin_overview(text, jsonb);

-- What waits for an admin, for the numbers on the links.
create function sbs_admin_waiting() returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('reports', (select count(*) from reports where status = 'open'),
    'messages', (select count(distinct account_id) from site_messages where not by_site and read_at is null))
$$;

create function sbs_admin_sitter_row(s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'at', s.created_at, 'parent', sbs_person(s.account_id),
    'state', case when s.draft then 'draft' when s.hidden then 'hidden' when s.paused then 'paused' when s.class_year < sbs_school_year() then 'graduated' else 'shown' end,
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()))
$$;

-- Who, when and how it stands. Never the address, the messages or house info.
create function sbs_admin_booking_row(r requests) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'hirer', sbs_person(r.from_id), 'parent', sbs_person(r.to_id), 'day', r.day,
    'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'over', sbs_over(r), 'at', r.created_at)
$$;

-- How much there is of everything at the end of a range of dates, and how much of it came in each day of the range, or each week of a range longer than a month.
-- A day is a day where the admin is, by the time zone their browser names.
create function sbs_admin_home(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_zone text := coalesce(p ->> 'zone', '');
  v_today date;
  v_to date;
  v_from date;
  v_end timestamptz;
  v_step interval;
  v_points jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_zone !~ '^[A-Za-z_]{1,20}(/[A-Za-z0-9_+-]{1,30}){0,2}$' or not exists (select 1 from pg_timezone_names where name = v_zone) then v_zone := 'America/New_York'; end if;
  v_today := (now() at time zone v_zone)::date;
  v_to := least(coalesce(sbs_date(p ->> 'to'), v_today), v_today);
  v_from := coalesce(sbs_date(p ->> 'from'), v_to - 83);
  -- At most two years, and never an end before a start.
  if v_from > v_to or v_from < v_to - 730 then v_from := greatest(v_to - 730, least(v_from, v_to - 6)); end if;
  v_end := (v_to + 1)::timestamp at time zone v_zone;
  v_step := case when v_to - v_from <= 31 then interval '1 day' else interval '1 week' end;
  select jsonb_agg(jsonb_build_object('day', w.d1,
      'parents', (select count(*) from accounts where welcomed_at >= w.a and welcomed_at < w.b),
      'sitters', (select count(*) from sitters where not draft and created_at >= w.a and created_at < w.b),
      'invitations', (select count(*) from invitations where not by_admin and created_at >= w.a and created_at < w.b),
      'requests', (select count(*) from requests where day is not null and created_at >= w.a and created_at < w.b),
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day >= w.d1 and r.day < w.d2 and sbs_over(r)),
      'canceled', (select count(*) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where r.status = 'canceled' and r.day is not null and h.state_at >= w.a and h.state_at < w.b)) order by w.d1 desc) into v_points
  from (select x.d1, x.d2, x.d1::timestamp at time zone v_zone as a, x.d2::timestamp at time zone v_zone as b
    from (select greatest(g.at::date, v_from) as d1, least((g.at + v_step)::date, v_to + 1) as d2
      from generate_series(case when v_step = interval '1 day' then v_from::timestamp else date_trunc('week', v_from::timestamp) end, v_to::timestamp, v_step) g(at)) x) w;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'from', v_from, 'to', v_to, 'points', v_points,
    'totals', jsonb_build_object(
      'parents', (select count(*) from accounts where welcomed_at < v_end),
      'sitters', (select count(*) from sitters where not draft and created_at < v_end),
      'invitations', (select count(*) from invitations where not by_admin and created_at < v_end),
      'requests', (select count(*) from requests where day is not null and created_at < v_end),
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day <= v_to and sbs_over(r)),
      'canceled', (select count(*) from requests r join requests h on h.id = coalesce(r.series, r.id) where r.status = 'canceled' and r.day is not null and h.state_at < v_end)),
    -- The schools and groups with the most families, and the parents with the most bookings that happened in these dates.
    'schools', (select coalesce(jsonb_agg(to_jsonb(x) order by x.families desc, x.name), '[]'::jsonb) from (
      select s.name, count(*) as families, (select count(*) from sitters t join account_schools y on y.account_id = t.account_id where y.school_id = s.id and not t.draft) as sitters
      from schools s join account_schools m on m.school_id = s.id group by s.id, s.name order by count(*) desc, s.name limit 8) x),
    'parents', (select coalesce(jsonb_agg(to_jsonb(x) order by x.hired + x.sat desc, x.name), '[]'::jsonb) from (
      select a.id, a.name, c.hired, c.sat from accounts a, lateral (select count(*) filter (where r.from_id = a.id) as hired, count(*) filter (where r.to_id = a.id) as sat
        from requests r where a.id in (r.from_id, r.to_id) and r.status = 'accepted' and r.day between v_from and v_to and sbs_over(r)) c
      where c.hired + c.sat > 0 order by c.hired + c.sat desc, a.name limit 8) x));
end $$;

create function sbs_admin_reports(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', left(r.reason, 240), 'at', r.created_at, 'open', r.status = 'open',
        'from', (select name from accounts where id = r.reporter_id),
        'about', coalesce((select first_name from sitters where id = r.sitter_id), (select name from accounts where id = r.account_id), (select sitter_name from requests where id = r.request_id), ''))
        order by r.status = 'open' desc, r.created_at desc), '[]'::jsonb)
      from (select * from reports order by status = 'open' desc, created_at desc limit 500) r));
end $$;

-- One report, with the conversation the site has with each of its two sides.
create function sbs_admin_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r reports;
  v_about text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from reports where id = sbs_key(p ->> 'id');
  if not found then return sbs_no('not_found'); end if;
  v_about := coalesce((select account_id from sitters where id = r.sitter_id), r.account_id,
    (select case when q.from_id = r.reporter_id then q.to_id else q.from_id end from requests q where q.id = r.request_id));
  if v_about is not distinct from r.reporter_id then v_about := null; end if;
  update site_messages set read_at = now() where account_id in (r.reporter_id, v_about) and not by_site and read_at is null;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'report', jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at, 'closed_at', r.closed_at,
    'open', r.status = 'open', 'sent_from', r.sent_from, 'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
    'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden, 'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id),
    'parties', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(x.id), 'as', x.side, 'open', sbs_active(x.id), 'messages', sbs_site_thread(x.id, true)) order by x.n), '[]'::jsonb)
      from (values (r.reporter_id, 'reporter', 1), (v_about, 'about', 2)) x(id, side, n) where exists (select 1 from accounts a where a.id = x.id))));
end $$;

create function sbs_admin_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'status', a.status, 'at', a.created_at) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 2000) a));
end $$;

-- One parent's account, for an admin: no street address, no kids' names, no phone number.
create function sbs_admin_person(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into a from accounts where id = sbs_key(p ->> 'id');
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'person', jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'status', a.status, 'at', a.created_at, 'seen_at', a.seen_at,
    'newcomer', a.newcomer, 'town', coalesce(nullif(concat_ws(', ', nullif(a.home ->> 'city', ''), nullif(btrim(concat_ws(' ', a.home ->> 'state', a.home ->> 'zip')), '')), ''), a.zip),
    'second', (select jsonb_build_object('name', x.name, 'email', x.email, 'agreed', x.agreed_at is not null) from partners x where x.account_id = a.id limit 1),
    'kids', jsonb_array_length(a.kids),
    'schools', (select coalesce(jsonb_agg(s.name order by s.name), '[]'::jsonb) from account_schools m join schools s on s.id = m.school_id where m.account_id = a.id),
    'invited_by', sbs_invited_by(a.id),
    'knows', (select count(*) from connections where account_id = a.id), 'known_by', (select count(*) from connections where other_id = a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_admin_sitter_row(s) order by s.created_at), '[]'::jsonb) from sitters s where s.account_id = a.id),
    'bookings', (select coalesce(jsonb_agg(sbs_admin_booking_row(r) order by r.day desc, r.id), '[]'::jsonb)
      from (select id from requests where a.id in (from_id, to_id) and day is not null order by day desc limit 50) x join requests r on r.id = x.id),
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('name', i.name, 'email', i.email, 'at', i.created_at, 'joined', sbs_person(i.account_id)) order by i.created_at desc), '[]'::jsonb)
      from invitations i where i.inviter_id = a.id and not i.by_admin),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', left(r.reason, 240), 'at', r.created_at, 'open', r.status = 'open', 'theirs', r.reporter_id is not distinct from a.id) order by r.created_at desc), '[]'::jsonb)
      from reports r where r.reporter_id = a.id or r.account_id = a.id or r.sitter_id in (select id from sitters where account_id = a.id)
        or r.request_id in (select id from requests where a.id in (from_id, to_id))),
    'messages', (select count(*) from site_messages where account_id = a.id)));
end $$;

create function sbs_admin_sitters(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'sitters', (select coalesce(jsonb_agg(sbs_admin_sitter_row(s) order by s.created_at desc), '[]'::jsonb) from (select id from sitters order by created_at desc limit 2000) x join sitters s on s.id = x.id));
end $$;

create function sbs_admin_bookings(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'bookings', (select coalesce(jsonb_agg(sbs_admin_booking_row(r) order by r.day desc, r.start_time desc, r.id), '[]'::jsonb)
      from (select id from requests where day is not null order by day desc limit 1000) x join requests r on r.id = x.id));
end $$;

create function sbs_admin_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and day is not null;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'booking', sbs_admin_booking_row(r) || jsonb_build_object('rate', r.rate, 'kids', r.kids, 'who', r.who, 'area', r.area,
    'stranger', r.stranger, 'with_adult', r.with_adult, 'parent_home', r.parent_home, 'decided_at', r.decided_at,
    'change', case when r.change is not null then jsonb_build_object('by', (select name from accounts where id = r.change ->> 'by'), 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series and x.id <> r.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'reason', left(x.reason, 240), 'open', x.status = 'open') order by x.created_at desc), '[]'::jsonb) from reports x where x.request_id = r.id),
    'log', (select coalesce(jsonb_agg(jsonb_build_object('at', l.created_at, 'action', l.action) order by l.created_at desc), '[]'::jsonb) from audit_log l where l.detail ->> 'booking' = r.id)));
end $$;

-- Both parents of a booking are told what the site did with it, each by the name they know the student by.
create function sbs_admin_tell(r requests, p_kind text, p_more jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(x.m || p_more), '[]'::jsonb) from (values (sbs_tell(r.from_id, r, p_kind)), (sbs_tell(r.to_id, r, p_kind))) x(m) where x.m is not null
$$;

create function sbs_admin_cancel_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and day is not null and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests set status = 'canceled', change = null where id = r.id;
  -- Neither parent did it, so it is news to both.
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = coalesce(r.series, r.id);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_cancel_booking', jsonb_build_object('booking', r.id));
  return jsonb_build_object('ok', true, '_mail', sbs_admin_tell(r, 'site_canceled', '{}'));
end $$;

create function sbs_admin_move_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_was jsonb;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and day is not null and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  if v_day is null or not sbs_span_ok(v_start, v_end) then return sbs_no('when'); end if;
  if v_day < sbs_today() or v_day > sbs_today() + 367 then return sbs_no('day'); end if;
  if (v_day, v_start, v_end) = (r.day, r.start_time, r.end_time) then return sbs_no('same'); end if;
  if (v_day + v_start) at time zone sbs_zone(r) <= now() then return sbs_no('past'); end if;
  if r.sitter_id is not null and sbs_taken(r.sitter_id, v_day, v_start, v_end, r.id) then return sbs_no('taken'); end if;
  v_was := jsonb_build_object('day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'));
  update requests set day = v_day, start_time = v_start, end_time = v_end, change = null, reminded_at = null where id = r.id returning * into r;
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = coalesce(r.series, r.id);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_move_booking', jsonb_build_object('booking', r.id, 'was', v_was));
  return jsonb_build_object('ok', true, '_mail', sbs_admin_tell(r, 'site_moved', jsonb_build_object('was', v_was)));
end $$;

create function sbs_admin_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip, 'kind', s.kind, 'by', sbs_person(s.added_by), 'at', s.created_at,
        'families', (select count(*) from account_schools x where x.school_id = s.id)) order by s.name), '[]'::jsonb) from schools s));
end $$;

create function sbs_admin_talks(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'talks', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(m.account_id), 'at', m.created_at, 'mine', m.by_site, 'preview', left(m.body, 160),
        'unread', exists (select 1 from site_messages u where u.account_id = m.account_id and not u.by_site and u.read_at is null)) order by m.created_at desc), '[]'::jsonb)
      from (select distinct on (account_id) * from site_messages order by account_id, created_at desc) m));
end $$;

create function sbs_admin_invitations(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'invitations', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'by', sbs_person(i.inviter_id), 'name', i.name, 'email', i.email, 'at', i.created_at, 'joined', sbs_person(i.account_id)) order by i.created_at desc), '[]'::jsonb)
      from (select * from invitations where not by_admin order by created_at desc limit 1000) i));
end $$;

-- What the admins did, the newest first.
create function sbs_admin_log(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'log', (select coalesce(jsonb_agg(jsonb_build_object('at', l.created_at, 'action', l.action, 'by', sbs_person(l.actor_id), 'detail', l.detail - 'was',
        'about', coalesce((select name from accounts where id = l.detail ->> 'account'), (select first_name from sitters where id = l.detail ->> 'sitter'), (select name from schools where id = l.detail ->> 'school'),
          (select sitter_name from requests where id = l.detail ->> 'booking'), '')) order by l.created_at desc), '[]'::jsonb)
      from (select * from audit_log where action like 'admin\_%' order by created_at desc limit 500) l));
end $$;

create or replace function sbs_admin_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from accounts where id = v_id) then return sbs_no('not_found'); end if;
  update site_messages set read_at = now() where account_id = v_id and not by_site and read_at is null;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'person', sbs_person(v_id), 'open', sbs_active(v_id), 'messages', sbs_site_thread(v_id, true));
end $$;

create or replace function sbs_admin_close_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- One closed by mistake can be opened again, and keeps what was noted.
  if sbs_bool(p, 'reopen') then
    update reports set status = 'open', closed_at = null where id = v_id and status = 'closed';
  else
    update reports set status = 'closed', closed_at = now(), admin_note = sbs_txt(p, 'note', 1000) where id = v_id and status = 'open';
  end if;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, case when sbs_bool(p, 'reopen') then 'admin_reopen_report' else 'admin_close_report' end, jsonb_build_object('report', v_id));
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_reason text := sbs_txt(p, 'reason', 1000);
  v_request text;
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_reason = '' then return sbs_no('reason'); end if;
  if (select count(*) from reports where reporter_id = p_me and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  -- A request can be named only by one of its two parents.
  select id into v_request from requests where id = sbs_key(p ->> 'request_id') and p_me in (from_id, to_id);
  insert into reports (reporter_id, account_id, sitter_id, request_id, reason, sent_from)
  values (p_me, (select id from accounts where id = sbs_key(p ->> 'account_id')),
    (select id from sitters where id = sbs_key(p ->> 'sitter_id')), v_request, v_reason, case when p ->> 'from' ~ '^/[A-Za-z0-9/_-]{0,119}$' then p ->> 'from' else '' end)
  returning id into v_id;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'report', 'admins', true, 'id', v_id,
    'from', (select name from accounts where id = p_me), 'from_id', p_me,
    'about', (select jsonb_build_object('id', id, 'name', name) from accounts where id = sbs_key(p ->> 'account_id')),
    -- The page is linked when the admin, who is a member like any other, can open it.
    'student', (select jsonb_build_object('id', case when s.visible_to = 'everyone' and not s.draft and not s.paused and not s.hidden then s.id end, 'name', s.first_name,
      'parent', (select jsonb_build_object('id', a.id, 'name', a.name) from accounts a where a.id = s.account_id)) from sitters s where s.id = sbs_key(p ->> 'sitter_id')),
    'booking', sbs_booking_facts(v_request)));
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

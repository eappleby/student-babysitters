-- Admin after its first look: a student has a page there, a booking shows what happened to it and when, parents and
-- students are found by school, and the lists of invitations and of what the admins did are gone. See ADR 74.

-- When a booking was canceled and by whom. Until now only the first date of a repeat knew, and later news wrote over it.
alter table requests add column canceled_at timestamptz, add column canceled_by text;
update requests r set canceled_at = h.state_at, canceled_by = h.state_by from requests h where h.id = coalesce(r.series, r.id) and r.status = 'canceled';

drop function sbs_admin_invitations(text, jsonb);
drop function sbs_admin_log(text, jsonb);

-- The schools and groups that have a family, to find parents and students by.
create function sbs_admin_school_list() returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.name), '[]'::jsonb) from schools s where exists (select 1 from account_schools m where m.school_id = s.id)
$$;

create or replace function sbs_cancel_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  -- What happened stays on the record.
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set status = 'canceled', change = null, canceled_at = now(), canceled_by = p_me
  where q.id = r.id or (q.series = r.series and q.status in ('sent', 'accepted') and not sbs_over(q) and (r.status = 'sent' or sbs_bool(p, 'all')));
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, 'canceled'));
end $$;

create or replace function sbs_call_off(p_me text, p_ids text[]) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb;
  v_heads text[];
begin
  with gone as (
    update requests q set status = 'canceled', change = null, canceled_at = now(), canceled_by = p_me where q.id = any (p_ids) and q.status in ('sent', 'accepted') and not sbs_over(q) returning q.*)
  select array_agg(x.head), coalesce(jsonb_agg(x.m) filter (where x.m is not null), '[]'::jsonb) into v_heads, v_mail
  from (select distinct on (coalesce(g.series, g.id)) coalesce(g.series, g.id) as head, sbs_tell(p_me, g::requests, 'canceled')
      || jsonb_build_object('repeats', false, 'more', (select count(*) - 1 from gone n where coalesce(n.series, n.id) = coalesce(g.series, g.id))) as m
    from gone g order by coalesce(g.series, g.id), g.day) x;
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = any (v_heads);
  -- Nor can a sit that is over be moved to a new date.
  update requests set change = null where id = any (p_ids) and change is not null;
  return v_mail;
end $$;

create or replace function sbs_admin_cancel_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and day is not null and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests set status = 'canceled', change = null, canceled_at = now(), canceled_by = p_me where id = r.id;
  -- Neither parent did it, so it is news to both.
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = coalesce(r.series, r.id);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_cancel_booking', jsonb_build_object('booking', r.id));
  return jsonb_build_object('ok', true, '_mail', sbs_admin_tell(r, 'site_canceled', '{}'));
end $$;

create or replace function sbs_admin_home(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day >= w.d1 and r.day < w.d2 and sbs_over(r)),
      'canceled', (select count(*) from requests r where r.status = 'canceled' and r.day is not null and r.canceled_at >= w.a and r.canceled_at < w.b)) order by w.d1 desc) into v_points
  from (select x.d1, x.d2, x.d1::timestamp at time zone v_zone as a, x.d2::timestamp at time zone v_zone as b
    from (select greatest(g.at::date, v_from) as d1, least((g.at + v_step)::date, v_to + 1) as d2
      from generate_series(case when v_step = interval '1 day' then v_from::timestamp else date_trunc('week', v_from::timestamp) end, v_to::timestamp, v_step) g(at)) x) w;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'from', v_from, 'to', v_to, 'points', v_points,
    'totals', jsonb_build_object(
      'parents', (select count(*) from accounts where welcomed_at < v_end),
      'sitters', (select count(*) from sitters where not draft and created_at < v_end),
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day <= v_to and sbs_over(r)),
      'canceled', (select count(*) from requests r where r.status = 'canceled' and r.day is not null and r.canceled_at < v_end)),
    -- The schools and groups with the most families, and the parents with the most bookings that happened in these dates.
    'schools', (select coalesce(jsonb_agg(to_jsonb(x) order by x.families desc, x.name), '[]'::jsonb) from (
      select s.id, s.name, count(*) as families, (select count(*) from sitters t join account_schools y on y.account_id = t.account_id where y.school_id = s.id and not t.draft) as sitters
      from schools s join account_schools m on m.school_id = s.id group by s.id, s.name order by count(*) desc, s.name limit 8) x),
    'parents', (select coalesce(jsonb_agg(to_jsonb(x) order by x.hired + x.sat desc, x.name), '[]'::jsonb) from (
      select a.id, a.name, c.hired, c.sat from accounts a, lateral (select count(*) filter (where r.from_id = a.id) as hired, count(*) filter (where r.to_id = a.id) as sat
        from requests r where a.id in (r.from_id, r.to_id) and r.status = 'accepted' and r.day between v_from and v_to and sbs_over(r)) c
      where c.hired + c.sat > 0 order by c.hired + c.sat desc, a.name limit 8) x));
end $$;

create or replace function sbs_admin_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'schools', sbs_admin_school_list(),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'status', a.status, 'at', a.created_at,
        'schools', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = a.id),
        'sitters', (select count(*) from sitters s where s.account_id = a.id and not s.draft)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 2000) a));
end $$;

create or replace function sbs_admin_sitters(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'schools', sbs_admin_school_list(),
    'sitters', (select coalesce(jsonb_agg(sbs_admin_sitter_row(s) || jsonb_build_object('schools', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = s.account_id))
      order by s.created_at desc), '[]'::jsonb) from (select id from sitters order by created_at desc limit 2000) x join sitters s on s.id = x.id));
end $$;

-- A student's page as an admin needs it: what it says, how it stands, and its bookings and reports.
create function sbs_admin_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id');
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'sitter', sbs_admin_sitter_row(s) || jsonb_build_object('hidden', s.hidden, 'about', s.about, 'visible_to', s.visible_to,
    'schools', (select coalesce(jsonb_agg(x.name order by x.name), '[]'::jsonb) from account_schools m join schools x on x.id = m.school_id where m.account_id = s.account_id),
    'bookings', (select coalesce(jsonb_agg(sbs_admin_booking_row(r) order by r.day desc, r.id), '[]'::jsonb)
      from (select id from requests where sitter_id = s.id and day is not null order by day desc limit 50) x join requests r on r.id = x.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', left(r.reason, 240), 'at', r.created_at, 'open', r.status = 'open') order by r.created_at desc), '[]'::jsonb)
      from reports r where r.sitter_id = s.id or r.request_id in (select id from requests where sitter_id = s.id))));
end $$;

create or replace function sbs_admin_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
    -- What happened to it, the latest first. A parent is named, and what the site did is said as the site's.
    'activity', (select coalesce(jsonb_agg(jsonb_build_object('what', x.what, 'at', x.at, 'by', x.by) order by x.at desc, x.n desc), '[]'::jsonb) from (
      select 'asked' as what, r.created_at as at, (select name from accounts where id = r.from_id) as by, 1 as n
      union all select case when r.status = 'declined' then 'declined' else 'accepted' end, r.decided_at, (select name from accounts where id = r.to_id), 2 where r.decided_at is not null
      union all select 'canceled', r.canceled_at, (select name from accounts where id = r.canceled_by and id in (r.from_id, r.to_id)), 3
        where r.status = 'canceled' and r.canceled_at is not null and not exists (select 1 from audit_log l where l.action = 'admin_cancel_booking' and l.detail ->> 'booking' = r.id)
      union all select l.action, l.created_at, null, 4 from audit_log l where l.detail ->> 'booking' = r.id and l.action in ('admin_cancel_booking', 'admin_move_booking')) x)));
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

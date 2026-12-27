-- Each member chooses which emails they get, and the admin gets summaries. A date change
-- that is not agreed to in time calls the booking off. See ADR 45.

-- What a member turned off, and which summaries the admin gets.
alter table accounts add column mail_off text[] not null default '{}', add column digest text[] not null default '{daily}';
update accounts set mail_off = array['requests', 'messages', 'reminders', 'after', 'referrals', 'links'] where not notify;

-- When each summary last went to each admin, by email, since an admin need not have an account.
create table admin_digests (
  email text not null,
  period text not null check (period in ('daily', 'weekly', 'monthly')),
  sent_at timestamptz not null,
  primary key (email, period)
);
alter table admin_digests enable row level security;
revoke all on admin_digests from anon, authenticated;

-- A change asked for before this has a day from now.
update requests set change = change || jsonb_build_object('until', now() + interval '1 day') where change is not null;

-- One email turned on or off, or one summary.
create function sbs_save_mail(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := p ->> 'key';
  v_on boolean := sbs_bool(p, 'on');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_key in ('daily', 'weekly', 'monthly') then
    update accounts set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where id = p_me;
  elsif v_key in ('requests', 'messages', 'reminders', 'after', 'referrals', 'links', 'admin_school', 'admin_report', 'admin_looks') then
    update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
  else
    return sbs_no('not_found');
  end if;
  return jsonb_build_object('ok', true, 'mail_off', (select to_jsonb(mail_off) from accounts where id = p_me), 'digest', (select to_jsonb(digest) from accounts where id = p_me));
end $$;

-- Which of the admins' emails want one kind. One with no account wants them all.
create function sbs_admins_wanting(p_emails text[], p_key text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(e), '[]'::jsonb) from unnest(p_emails) e where not exists (select 1 from accounts a where a.email = lower(e) and p_key = any (a.mail_off))
$$;

-- What happened on the site since a moment, and what waits for the admin now.
create function sbs_digest(p_since timestamptz) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'new', jsonb_build_object(
      'waiting', (select count(*) from accounts where by_link and status = 'active' and name <> '' and welcomed_at > p_since),
      'members', (select count(*) from accounts where not by_link and status = 'active' and welcomed_at > p_since),
      'sitters', (select count(*) from sitters where not draft and created_at > p_since),
      'schools', (select count(*) from schools where pending and created_at > p_since),
      'requests', (select count(*) from requests where day is not null and created_at > p_since),
      'booked', (select count(*) from requests where status = 'accepted' and state_at > p_since),
      'reports', (select count(*) from reports where created_at > p_since)),
    'open', jsonb_build_object(
      'waiting', (select count(*) from accounts where by_link and status = 'active' and name <> ''),
      'schools', (select count(*) from schools where pending),
      'reports', (select count(*) from reports where status = 'open')),
    -- The newest who wait, with a school of theirs.
    'who', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'school', x.school) order by x.welcomed_at desc), '[]'::jsonb) from (
      select a.name, a.welcomed_at, (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = a.id) as school
      from accounts a where a.by_link and a.status = 'active' and a.name <> '' and a.welcomed_at > p_since order by a.welcomed_at desc limit 10) x))
$$;

-- The summaries due, each once: daily when there is anything new, weekly on a Monday, monthly on the first.
create function sbs_digests(p_emails text[], p_now timestamptz default now()) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb := '[]';
  v_now timestamp := p_now at time zone 'utc';
  v_since timestamptz;
  v_last timestamptz;
  d jsonb;
  x record;
begin
  if extract(hour from v_now) < 15 then return v_mail; end if;
  for x in select lower(e) as email, k as period from unnest(p_emails) e, unnest(coalesce((select a.digest from accounts a where a.email = lower(e)), '{daily}')) k
    where k = 'daily' or (k = 'weekly' and extract(isodow from v_now) = 1) or (k = 'monthly' and extract(day from v_now) = 1)
  loop
    select sent_at into v_last from admin_digests where email = x.email and period = x.period;
    insert into admin_digests (email, period, sent_at) values (x.email, x.period, p_now)
    on conflict (email, period) do update set sent_at = excluded.sent_at where (admin_digests.sent_at at time zone 'utc')::date < v_now::date;
    if not found then continue; end if;
    v_since := case x.period when 'daily' then greatest(coalesce(v_last, p_now - interval '1 day'), p_now - interval '7 days') when 'weekly' then p_now - interval '7 days' else p_now - interval '1 month' end;
    d := sbs_digest(v_since);
    if x.period = 'daily' and not exists (select 1 from jsonb_each_text(d -> 'new') n where n.value <> '0') then continue; end if;
    v_mail := v_mail || (d || jsonb_build_object('kind', 'digest', 'to', x.email, 'period', x.period));
  end loop;
  return v_mail;
end $$;

-- When a change has to be answered: within a day, and two hours before the sit would start by either time, but never sooner than an hour from now unless it starts by then.
create function sbs_answer_by(r requests, p_day date, p_start time) returns timestamptz language sql stable security definer set search_path = public, pg_temp as $$
  select case when date_trunc('hour', x.t) > now() + interval '1 hour' then date_trunc('hour', x.t) else x.t end
  from (select least(least(r.day + r.start_time, p_day + p_start) at time zone sbs_zone(r)) as first) f,
    lateral (select least(greatest(least(now() + interval '1 day', f.first - interval '2 hours'), now() + interval '1 hour'), f.first) as t) x
$$;

-- Calls off each booking whose change nobody answered in time, and tells both parents.
create function sbs_lapse() returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb := '[]';
  v_id text;
  v_by text;
  v_to text;
  r requests;
begin
  for v_id in select id from requests where status = 'accepted' and (change ->> 'until')::timestamptz <= now() order by id limit 20 loop
    perform sbs_lock_sit(v_id);
    select * into r from requests where id = v_id and status = 'accepted' and (change ->> 'until')::timestamptz <= now();
    if not found then continue; end if;
    v_by := r.change ->> 'by';
    v_to := case when r.from_id = v_by then r.to_id else r.from_id end;
    perform sbs_call_off(v_by, array[v_id]);
    -- Neither of them did it, so it is news to both.
    update requests set state_by = null where id = coalesce(r.series, r.id);
    v_mail := v_mail || coalesce((select jsonb_agg(m) from (values (sbs_tell(v_by, r, 'lapsed')), (sbs_tell(v_to, r, 'lapsed') || jsonb_build_object('mine', true))) t (m) where m is not null), '[]'::jsonb);
  end loop;
  return v_mail;
end $$;

create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'from_id', p_me, 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    -- The time to answer by is said by the clock where the sit is.
    'change', case when p_kind in ('change', 'change_no', 'lapsed') then (select c - 'by' || jsonb_build_object('until', to_char((c ->> 'until')::timestamptz at time zone sbs_zone(r), 'YYYY-MM-DD HH24:MI'))
      from (select coalesce((select q.change from requests q where q.id = r.id), r.change) as c) x) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id and q.status in ('sent', 'accepted') and not sbs_over(q)),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.status = 'active'
    -- That a sit is off, or will be unless they answer, is told to everyone, whatever they turned off.
    and not (case p_kind when 'message' then 'messages' when 'remind' then 'reminders' when 'after' then 'after' when 'canceled' then '' when 'left' then '' when 'change' then '' when 'change_no' then '' when 'lapsed' then ''
      else 'requests' end = any (o.mail_off))
$$;

create or replace function sbs_change_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  s sitters;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id)
    and (status = 'accepted' or (status = 'sent' and from_id = p_me and series is null));
  if not found then return sbs_no('not_found'); end if;
  if r.sitter_id is null or sbs_blocked(r.from_id, r.to_id) or not sbs_active(r.from_id) or not sbs_active(r.to_id) then return sbs_no('closed'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  if v_day is null or not sbs_span_ok(v_start, v_end) then return sbs_no('when'); end if;
  if v_day < sbs_today() or v_day > sbs_today() + 367 then return sbs_no('day'); end if;
  if (v_day, v_start, v_end) = (r.day, r.start_time, r.end_time) then return sbs_no('same'); end if;
  if r.status = 'accepted' and (v_day + v_start) at time zone sbs_zone(r) <= now() then return sbs_no('past'); end if;
  select * into s from sitters where id = r.sitter_id;
  if not found then return sbs_no('not_found'); end if;
  -- A sitter's own parent may go past the hours on the page, but not into another sit.
  if r.from_id = p_me and not sbs_fits(s, v_day, v_start, v_end, r.id) then return sbs_no('not_free'); end if;
  if sbs_taken(r.sitter_id, v_day, v_start, v_end, r.id) then return sbs_no('taken'); end if;
  if r.status = 'sent' then
    update requests set day = v_day, start_time = v_start, end_time = v_end where id = r.id and status = 'sent' returning * into r;
    if not found then return sbs_no('not_found'); end if;
  else
    update requests set change = jsonb_build_object('by', p_me, 'day', v_day, 'start', to_char(v_start, 'HH24:MI'), 'end', to_char(v_end, 'HH24:MI'), 'until', sbs_answer_by(r, v_day, v_start)) where id = r.id and status = 'accepted';
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'asked', r.status = 'accepted', '_mail', sbs_tell(p_me, r, case when r.status = 'accepted' then 'change' else 'changed' end));
end $$;

create or replace function sbs_answer_change(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status = 'accepted' and change is not null;
  if not found or (v_accept and r.change ->> 'by' = p_me) then return sbs_no('not_found'); end if;
  if v_accept then
    if (r.change ->> 'until')::timestamptz <= now() then return sbs_no('late'); end if;
    if r.sitter_id is null or sbs_blocked(r.from_id, r.to_id) or not sbs_active(r.from_id) or not sbs_active(r.to_id) then return sbs_no('closed'); end if;
    if sbs_over(r) then return sbs_no('past'); end if;
    if p ? 'day' and (p ->> 'day', p ->> 'start', p ->> 'end') is distinct from (r.change ->> 'day', r.change ->> 'start', r.change ->> 'end') then return sbs_no('moved'); end if;
    if (r.change ->> 'day')::date < sbs_today() then return sbs_no('past'); end if;
    if sbs_taken(r.sitter_id, (r.change ->> 'day')::date, (r.change ->> 'start')::time, (r.change ->> 'end')::time, r.id) then return sbs_no('taken'); end if;
    update requests set day = (r.change ->> 'day')::date, start_time = (r.change ->> 'start')::time, end_time = (r.change ->> 'end')::time, change = null, reminded_at = null
    where id = r.id and status = 'accepted' returning * into r;
    if not found then return sbs_no('not_found'); end if;
  elsif r.change ->> 'by' = p_me then
    -- Whoever asked may take it back, and the booking stays as it was.
    update requests set change = null where id = r.id;
  else
    -- The old time does not work for one of them and the new one not for the other.
    perform sbs_call_off(p_me, array[r.id]);
    return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, 'change_no'));
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', case when v_accept then sbs_tell(p_me, r, 'changed') end);
end $$;

create or replace function sbs_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_next requests;
  v_other text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  -- Dates asked for together have one answer. Once the first has passed, the next one waiting stands for them.
  if r.status = 'sent' and r.series is not null and sbs_over(r) then
    select * into v_next from requests q where q.series = r.series and q.status = 'sent' and not sbs_over(q) order by q.day limit 1;
    if found then r := v_next; end if;
  end if;
  -- An email leads to the first date. When that one could not be had and others were, they are what it is about.
  if r.status = 'declined' and r.id = r.series then
    select * into v_next from requests q where q.series = r.series and q.status = 'accepted' and not sbs_over(q) order by q.day limit 1;
    if found then r := v_next; end if;
  end if;
  v_other := case when r.from_id = p_me then r.to_id else r.from_id end;
  if r.from_id = p_me then
    -- What came with the request is shown here, so it has been read.
    update requests set from_seen_at = now(), from_read_at = greatest(from_read_at, created_at) where id = coalesce(r.series, r.id);
  else
    update requests set to_seen_at = now(), to_read_at = greatest(to_read_at, created_at) where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(p_me, v_other), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'confirmed', exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30) then (select phone from accounts where id = v_other) else '' end,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again,
    'feedback_note', r.feedback_note,
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', sbs_tie(p_me, v_other) || jsonb_build_object('says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'note', sbs_txt(r.info, 'note', 2000), 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids',
        -- The saved kids of the ages asked for.
        (select jsonb_agg(k ->> 'id') from jsonb_array_elements(a.kids) k where r.who ? sbs_age_group(k ->> 'born', r.day)), '[]'), r.day)) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end', 'until', r.change ->> 'until') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    -- For the family that hires, when the sit is at their home.
    'ride', case when r.from_id = p_me and not sbs_blocked(p_me, v_other) then (select sbs_ride(s, a.lat, a.lng) from sitters s, accounts a where s.id = r.sitter_id and a.id = p_me and r.address <> '' and r.address = a.address) end,
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'mail_off', a.mail_off, 'digest', a.digest, 'initial_only', a.initial_only,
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
      where v.account_id = p_me and v.declined_at is null and not 'links' = any (a.mail_off) order by a.id, v.created_at desc) x;
    update link_visits set told_at = now() where account_id = p_me and declined_at is null;
    v_mail := v_one;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_open_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sbs_linked(p ->> 'token');
  if not found or exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and declined_at is not null) then return sbs_no('link'); end if;
  if s.account_id <> p_me then
    -- Someone already waiting, who has opened this sitter's link for the first time.
    select jsonb_build_object('kind', 'joined', 'to', o.email, 'from', me.name, 'sitter', s.first_name) into v_mail from accounts me, accounts o
    where not exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and told_at is not null) and me.id = p_me and me.by_link and me.welcomed_at is not null and o.id = s.account_id and not 'links' = any (o.mail_off) and not sbs_blocked(p_me, o.id);
    insert into link_visits (sitter_id, email, account_id, told_at) select s.id, email, id, case when v_mail is not null then now() end from accounts where id = p_me
    on conflict (sitter_id, email) do update set account_id = excluded.account_id, told_at = coalesce(link_visits.told_at, excluded.told_at);
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, '_mail', v_mail);
end $$;

create or replace function sbs_ask_referral(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_me accounts;
  v_to accounts;
  v_email text := lower(sbs_line(p, 'email', 320));
  v_again boolean;
  v_got jsonb;
begin
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id') and account_id = p_me and not draft and not paused and not hidden;
  if not found then return sbs_no('not_found'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'ask_referral' and created_at > now() - interval '1 day') >= 20 then
    return sbs_no('slow_down');
  end if;
  if p ->> 'account_id' is not null then
    select * into v_to from accounts where id = sbs_key(p ->> 'account_id') and id in (select sbs_askable(p_me, s.id));
    if not found then return sbs_no('not_found'); end if;
    v_email := v_to.email;
  else
    v_got := sbs_invite(p_me, p);
    if not (v_got ->> 'ok')::boolean then return v_got; end if;
    select * into v_to from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null));
    -- Nothing is sent to a family that blocked them, and nothing says so.
    if v_to.id is not null and sbs_blocked(p_me, v_to.id) then return jsonb_build_object('ok', true, 'again', false); end if;
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'ask_referral');
  -- A family is asked once, whichever of its two addresses was given.
  insert into referral_asks (sitter_id, email, account_id) select s.id, v_email, v_to.id
  where not exists (select 1 from referral_asks where sitter_id = s.id and account_id = v_to.id) on conflict do nothing;
  v_again := not found;
  return jsonb_build_object('ok', true, 'again', v_again, '_mail', case when not v_again and not 'referrals' = any (coalesce(v_to.mail_off, '{}')) then
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'id', s.id, 'joins', v_to.id is null) end);
end $$;

alter table accounts drop column notify;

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

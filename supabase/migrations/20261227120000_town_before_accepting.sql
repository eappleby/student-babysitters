-- The sitter's parent sees the town and ZIP code of a sit before they
-- answer, and what was written with a request is a message like any other.
-- See ADR 25.

alter table requests add column area text not null default '' check (length(area) <= 80);
-- For the ones already sent, the ZIP code an address ends with.
update requests set area = coalesce(substring(address from '\m(\d{5})(?:-\d{4})?\s*$'), '') where address <> '';
-- What was read on a booking until now does not come back as new.
update requests set from_read_at = greatest(from_read_at, created_at), to_read_at = greatest(to_read_at, created_at) where day is not null;

-- Whether r holds a message p_me has not seen, the one with the request included. sbs_unheard() leaves that one out, since it had an email of its own.
create function sbs_has_news(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from messages m where m.request_id = r.id and m.author_id <> p_me
    and m.created_at > coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity'))
$$;

create or replace function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.day is not null and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me)))))
      + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_has_news(p_me, r)))
$$;

create or replace function sbs_talks(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'talks', (
    select coalesce(jsonb_agg(jsonb_build_object('other', sbs_person(p_me, x.other), 'at', x.created_at, 'mine', x.author_id = p_me, 'preview', left(x.body, 240),
      'unread', exists (select 1 from requests r where p_me in (r.from_id, r.to_id) and x.other in (r.from_id, r.to_id) and sbs_has_news(p_me, r))) order by x.created_at desc), '[]'::jsonb)
    from (select distinct on (y.other) y.other, m.* from (select r.id as rid, case when r.from_id = p_me then r.to_id else r.from_id end as other from requests r where p_me in (r.from_id, r.to_id)) y
      join messages m on m.request_id = y.rid order by y.other, m.created_at desc) x));
end $$;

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
  v_kids int := coalesce((select sum(value::int) from jsonb_each_text(v_who)), 0);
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
  if v_day < sbs_today() or v_day > sbs_today() + 367 then return sbs_no('day'); end if;
  if not sbs_fits(s, v_day, v_start, v_end) then return sbs_no('not_free'); end if;
  if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  for i in 0 .. v_weeks - 1 loop
    if not sbs_fits(s, v_day + 7 * i, v_start, v_end) then
      v_skipped := v_skipped || to_jsonb(v_day + 7 * i);
      continue;
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, state_by, series, address, area)
    values (s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, v_first,
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80))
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

create or replace function sbs_set_sit(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and from_id = p_me and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set address = sbs_line(p, 'address', 200), area = sbs_line(p, 'area', 80), info = jsonb_build_object('note', sbs_txt(p, 'note', 2000))
  where q.id = r.id;
  if r.status = 'accepted' then perform sbs_touch(p_me, r); end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_daily(p_now timestamptz default now()) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_today date := (p_now at time zone 'utc')::date;
  v_mail jsonb := '[]';
  v_more jsonb;
  v_gone text[];
begin
  -- A week after a sit, or once it is off, where it was and what the sitter was told are emptied.
  update requests set address = '', area = '', info = '{}'
  where (address <> '' or area <> '' or info <> '{}') and (status in ('declined', 'canceled') or sbs_ends(requests) < p_now at time zone 'utc' - interval '7 days');
  -- What someone wrote on Join and never came back for, counts nobody needs, and second parents who never came.
  delete from join_requests where created_at < p_now - interval '7 days';
  delete from link_visits where account_id is null and created_at < p_now - interval '7 days';
  delete from partners where agreed_at is null and created_at < p_now - interval '14 days';
  -- Their sign-ins go too, unless something else here still lets them in.
  delete from login_drops where sbs_expected(email);
  -- The ones tried least go first, so one that cannot be deleted does not hold up the rest.
  delete from login_drops where tries > 50;
  with next as (update login_drops set tries = tries + 1 where email in (select email from login_drops order by tries, created_at limit 15) returning email)
  select coalesce(array_agg(email), '{}') into v_gone from next;
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'match_contacts', 'add_school', 'add_partner');
  if extract(hour from p_now at time zone 'utc') < 15 then return jsonb_build_object('mail', '[]'::jsonb, 'gone', to_jsonb(v_gone)); end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) and reminded_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) and asked_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_more from (select sbs_tell(d.to_id, d::requests, 'after') as m from due d) x where x.m is not null;
  return jsonb_build_object('mail', v_mail || v_more, 'gone', to_jsonb(v_gone));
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
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'note', sbs_txt(r.info, 'note', 2000), 'house', (select sbs_info(a.sit_info) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
end $$;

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
        'signed', case when m.author_id = p_me or sbs_open_to(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, r.sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) order by m.created_at desc limit 500) m)));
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

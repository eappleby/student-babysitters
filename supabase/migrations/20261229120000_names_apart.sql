-- A parent's name and a student who babysits are kept apart until there is a connection. The short page of a student
-- names nobody, and parents who may know each other are listed by full name, which says nothing about a student. See ADR 57.

-- Whether a parent who asked from the short page has since been told the student's name, by a yes or by being let in.
create function sbs_told(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not (r.stranger and r.from_id = p_me)
    or exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s))
    or exists (select 1 from requests q where q.from_id = p_me and q.to_id = r.to_id and coalesce(q.sitter_id, q.id) = coalesce(r.sitter_id, r.id)
      and (q.status = 'accepted' or (q.status = 'canceled' and q.decided_at is not null)))
$$;

-- Whether the student's parent is still unnamed to the one who asked. A message from them gives their name.
create function sbs_hidden(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not sbs_told(p_me, r) and not exists (select 1 from requests q join messages m on m.request_id = q.id and m.author_id = q.to_id
    where q.from_id = p_me and q.to_id = r.to_id and coalesce(q.sitter_id, q.id) = coalesce(r.sitter_id, r.id))
$$;

-- A student as one of the two parents in a request may know them: by name, or as the 9th grader until told.
create or replace function sbs_called(p_me text, r requests) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_told(p_me, r) then r.sitter_name
    else 'the ' || coalesce((select (12 - (s.class_year - sbs_school_year())) || 'th grader' from sitters s where s.id = r.sitter_id), 'student') end
$$;

-- The other parent in a request. Where they are not named yet there is no id either, and key is what the conversation goes by.
create function sbs_other(p_me text, r requests) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_hidden(p_me, r) then jsonb_build_object('id', null, 'key', coalesce(r.sitter_id, r.id), 'name', sbs_called(p_me, r) || '''s parent', 'newcomer', false)
    when r.from_id = p_me then sbs_person_as(p_me, r.to_id, r.to_by) else sbs_person_as(p_me, r.from_id, r.from_by) end
$$;

create or replace function sbs_full_name(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_open_to(p_me, p_id) or not coalesce((select initial_only from accounts where id = p_id), true)
$$;

create or replace function sbs_brief(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'limited', true, 'mine', false, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'strangers', s.strangers, 'training', to_jsonb(s.training), 'helps', to_jsonb(s.helps),
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status = 'sent' and not sbs_over(q) order by q.created_at desc limit 1),
    -- Nothing here may differ by what the reader has said about a parent they can name.
    'tie', jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null, 'mutual', 0), 'hired_at', sbs_hired_at(p_me, s))
$$;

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
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  -- With no address a search is from home, and with no home it finds only families at the same schools and ones they know.
  if v_lat is null and not sbs_bool(p, 'saved') then select lat, lng, nullif(zip, '') into v_lat, v_lng, v_zip from accounts where id = p_me; end if;
  if sbs_span_ok(v_start, v_end) then
    v_hours := round(sbs_mins(v_start, v_end) / 15.0) / 4;
  end if;
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids,
    'says', (select count(*) from sbs_says(p_me)),
    -- Parents in the same grades, for someone who has not said they know anyone.
    'to_know', case when exists (select 1 from connections where account_id = p_me) then 0 else (select count(distinct id) from sbs_classes(p_me)) end, 'sitters', (
    select coalesce(jsonb_agg(sbs_shown(p_me, x) || jsonb_build_object(
        'away', sbs_away(x, p_me, v_lat, v_lng),
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- When they are free on the date searched: the stretch that holds the times asked for, or the longest.
        'free', case when v_day is not null and sbs_sees(p_me, x) then (select jsonb_build_array(sbs_clock(lower(f)), sbs_clock(upper(f))) from unnest(sbs_free(x, v_day)) f
          order by coalesce(f @> sbs_stretch(v_start, v_end), false) desc, upper(f) - lower(f) desc limit 1) end) order by sbs_sees(p_me, x) desc, case when sbs_sees(p_me, x) then x.first_name end, x.id), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and (sbs_sees(p_me, s) or (sbs_lists(p_me, s) and not sbs_bool(p, 'saved'))) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and ((sbs_knows(p_me, s.account_id) and sbs_sees(p_me, s))
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_member(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select * into a from accounts where id = sbs_key(p ->> 'id') and status = 'active'
    and not exists (select 1 from blocks b where b.account_id = accounts.id and b.other_id = p_me);
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'member', sbs_person(p_me, a.id) || jsonb_build_object(
    'since', a.created_at, 'tie', sbs_tie(p_me, a.id), 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(p_me, a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', case when sbs_hidden(o.id, r) then sbs_called(o.id, r) || '''s parent' else sbs_named(o.id, p_me) end, 'from_id', case when not sbs_hidden(o.id, r) then p_me end, 'sitter', case when r.sitter_name = '' then '' else sbs_called(o.id, r) end, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    -- The time to answer by is said by the clock where the sit is.
    'change', case when p_kind in ('change', 'change_no', 'lapsed') then (select c - 'by' || jsonb_build_object('until', to_char((c ->> 'until')::timestamptz at time zone sbs_zone(r), 'YYYY-MM-DD HH24:MI'))
      from (select coalesce((select q.change from requests q where q.id = r.id), r.change) as c) x) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id and q.status in ('sent', 'accepted') and not sbs_over(q)),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.status = 'active'
$$;

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r.r), 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_other(p_me, r.r),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'more', r.n - 1,
      'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end,
      'unread', sbs_unseen(p_me, h))
      order by h.state_at desc, r.day desc), '[]'::jsonb)
    from (select q.*, row_number() over w as k, case when sbs_over(q.r) then count(*) over (partition by q.line) else count(*) filter (where not sbs_over(q.r)) over (partition by q.line) end as n
        from (select x.*, x::requests as r, case when x.series is null or (x.status = 'accepted' and sbs_over(x::requests)) then x.id when x.change is not null then x.id else x.series || x.status end as line
          from requests x where p_me in (x.from_id, x.to_id) and x.day is not null order by x.last_at desc limit 600) q
        window w as (partition by q.line order by sbs_over(q.r), q.day)) r
    join requests h on h.id = coalesce(r.series, r.id)
    where r.k = 1));
end $$;

create or replace function sbs_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_next requests;
  v_other text;
  v_by text;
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
  v_by := case when r.from_id = p_me then r.to_by else r.from_by end;
  if r.from_id = p_me then
    -- What came with the request is shown here, so it has been read.
    update requests set from_seen_at = now(), from_read_at = greatest(from_read_at, created_at) where id = coalesce(r.series, r.id);
  else
    update requests set to_seen_at = now(), to_read_at = greatest(to_read_at, created_at) where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', sbs_called(p_me, r), 'stranger', r.stranger, 'with_adult', r.with_adult,
    -- For the parent answering: whether the hours are usual, and what there is to know of who asks.
    'usual', case when r.to_id = p_me and r.status = 'sent' then (select sbs_fits(s, r.day, r.start_time, r.end_time, r.id) from sitters s where s.id = r.sitter_id) end,
    'about', case when r.to_id = p_me then (select jsonb_build_object('since', a.created_at,
        'hired', (select count(*) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'schools', (select coalesce(jsonb_agg(h.name order by h.name), '[]'::jsonb) from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id where m.account_id = p_me and t.account_id = a.id))
      from accounts a where a.id = r.from_id) end, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_other(p_me, r), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me and sbs_called(p_me, r) = r.sitter_name),
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again,
    'feedback_note', r.feedback_note,
    -- Whether the parent who hired could still write a referral.
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
      and not exists (select 1 from audit_log l where l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id and l.detail ->> 'author' = p_me)),
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', case when sbs_hidden(p_me, r) then jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null) else sbs_tie(p_me, v_other) end || jsonb_build_object('mutual', sbs_mutual(r.to_id, r.from_id), 'says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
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
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), ''))
    -- Phone numbers are shared once the request is accepted, and not before.
    || case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30) then sbs_numbers(p_me, v_other, v_by) else jsonb_build_object('phone', '', 'second', null) end);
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
  v_stranger boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found then return sbs_no('not_found'); end if;
  v_stranger := not sbs_sees(p_me, s);
  if v_stranger and (s.strangers = 'none' or not sbs_lists(p_me, s)) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  select * into me from accounts where id = p_me;
  if me.name = '' then return sbs_no('name'); end if;
  if v_kids not between 1 and 8 then return sbs_no('kids'); end if;
  if v_kids > s.max_kids then return sbs_no('too_many_kids'); end if;
  if cardinality(s.ages) > 0 and exists (select 1 from jsonb_object_keys(v_who) k where k <> all (s.ages)) then return sbs_no('ages'); end if;
  if v_day is null or not sbs_span_ok(v_start, v_end) then return sbs_no('when'); end if;
  if v_day < sbs_today() or v_day > sbs_today() + 367 then return sbs_no('day'); end if;
  if v_stranger then
    -- Whether a student is free is for their parent to say. One question at a time, and three in a month, to one family.
    if sbs_mins(v_start, v_end) > s.max_hours * 60 then return sbs_no('too_long'); end if;
    if exists (select 1 from requests where from_id = p_me and to_id = s.account_id and stranger and status = 'sent') then return sbs_no('asked'); end if;
    if (select count(*) from requests where from_id = p_me and to_id = s.account_id and stranger and day is not null and created_at > now() - interval '30 days') >= 3 then return sbs_no('asked'); end if;
    v_weeks := 1;
  elsif not sbs_fits(s, v_day, v_start, v_end) then return sbs_no('not_free'); end if;
  if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 5 else 10 end) then
    return sbs_no('slow_down');
  end if;
  for i in 0 .. v_weeks - 1 loop
    if not v_stranger and not sbs_fits(s, v_day + 7 * i, v_start, v_end) then
      v_skipped := v_skipped || to_jsonb(v_day + 7 * i);
      continue;
    end if;
    insert into requests (from_by, sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, state_by, series, address, area, stranger, with_adult)
    values (p ->> '_by', s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, v_first,
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80), v_stranger, v_stranger and s.strangers = 'with_adult')
    returning id into v_id;
    if v_first is null then v_first := v_id; end if;
  end loop;
  update requests set series = id where id = v_first and exists (select 1 from requests x where x.series = v_first);
  if v_note <> '' then
    insert into messages (request_id, author_id, body, signed) values (v_first, p_me, v_note, coalesce((select name from partners where email = p ->> '_by'), ''));
  end if;
  select * into r from requests where id = v_first;
  return jsonb_build_object('ok', true, 'id', v_first, 'skipped', v_skipped, '_mail', sbs_tell(p_me, r, 'request') || jsonb_build_object('stranger', r.stranger, 'with_adult', r.with_adult));
end $$;

create or replace function sbs_message_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_to text := sbs_key(p ->> 'account_id');
  v_id text;
  v_stranger boolean := false;
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if sbs_txt(p, 'body', 2000) = '' then return sbs_no('body'); end if;
  if p ->> 'sitter_id' is not null then
    select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
    if not found or not (sbs_sees(p_me, s) or sbs_lists(p_me, s)) then return sbs_no('not_found'); end if;
    v_to := s.account_id;
    v_stranger := not sbs_sees(p_me, s);
  end if;
  if v_to = p_me then return sbs_no('self'); end if;
  if not sbs_active(v_to) then return sbs_no('not_found'); end if;
  if sbs_blocked(p_me, v_to) then return sbs_no('blocked'); end if;
  select id into v_id from requests
  where status = 'chat' and sitter_id is not distinct from s.id
    and ((from_id = p_me and to_id = v_to) or (from_id = v_to and to_id = p_me))
  order by created_at desc limit 1;
  if v_id is null then
    if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 5 else 10 end) then
      return sbs_no('slow_down');
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, status, stranger)
    values (s.id, coalesce(s.first_name, ''), p_me, v_to, 'chat', v_stranger) returning id into v_id;
  end if;
  select * into r from requests where id = v_id;
  return sbs_send_message(p_me, jsonb_build_object('id', v_id, 'body', p ->> 'body', '_by', p ->> '_by')) || jsonb_build_object('id', v_id, 'with', case when sbs_hidden(p_me, r) then s.id else v_to end);
end $$;

create or replace function sbs_send_message(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  h requests;
  v_body text := sbs_txt(p, 'body', 2000);
  v_told boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  -- account_id is the other parent. What is written goes on the latest thing between the two that is still open.
  if p ? 'thread' then
    -- To a parent who is not named yet, by the student asked about.
    select * into r from requests where from_id = p_me and coalesce(sitter_id, id) = sbs_key(p ->> 'thread') order by status in ('sent', 'accepted', 'chat') desc, last_at desc limit 1;
    r.sitter_name := '';
  elsif p ? 'account_id' then
    select * into r from requests q where (from_id, to_id) in ((p_me, sbs_key(p ->> 'account_id')), (sbs_key(p ->> 'account_id'), p_me)) and not sbs_hidden(p_me, q)
      order by status in ('sent', 'accepted', 'chat') desc, last_at desc limit 1;
    r.sitter_name := '';
  else
    select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  end if;
  if r.id is null then return sbs_no('not_found'); end if;
  if sbs_blocked(r.from_id, r.to_id) then return sbs_no('blocked'); end if;
  if not sbs_active(case when r.from_id = p_me then r.to_id else r.from_id end) then return sbs_no('closed'); end if;
  if r.status not in ('sent', 'accepted', 'chat') then return sbs_no('closed'); end if;
  if (select count(*) from messages where author_id = p_me and created_at > now() - interval '1 day') >= 200 then
    return sbs_no('slow_down');
  end if;
  select * into h from requests where id = coalesce(r.series, r.id);
  -- One email for a run of messages: none while an earlier one is still unread.
  select exists (select 1 from requests q where (q.from_id, q.to_id) in ((r.from_id, r.to_id), (r.to_id, r.from_id))
    and sbs_unheard(case when r.from_id = p_me then r.to_id else r.from_id end, q)) into v_told;
  insert into messages (request_id, author_id, body, signed) values (h.id, p_me, v_body, coalesce((select name from partners where email = p ->> '_by'), ''));
  update requests set last_at = now() where id = h.id;
  return jsonb_build_object('ok', true, '_mail', case when not v_told then sbs_tell(p_me, r, 'message') end);
end $$;

create or replace function sbs_talks(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'talks', (
    select coalesce(jsonb_agg(jsonb_build_object('other', case when x.hid then sbs_other(p_me, (select r from requests r where r.id = x.rid)) else sbs_person(p_me, x.other) end, 'at', x.created_at, 'mine', x.author_id = p_me, 'preview', left(x.body, 240),
      'unread', not x.hid and exists (select 1 from requests r where p_me in (r.from_id, r.to_id) and x.other in (r.from_id, r.to_id) and sbs_has_news(p_me, r))) order by x.created_at desc), '[]'::jsonb)
    from (select distinct on (y.line) y.other, y.rid, y.hid, m.* from (select z.*, case when z.hid then z.key else z.other end as line
        from (select r.id as rid, coalesce(r.sitter_id, r.id) as key, sbs_hidden(p_me, r) as hid, case when r.from_id = p_me then r.to_id else r.from_id end as other from requests r where p_me in (r.from_id, r.to_id)) z) y
      join messages m on m.request_id = y.rid order by y.line, m.created_at desc) x));
end $$;

create or replace function sbs_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
  v_hid boolean := false;
  v_ids text[];
  v_one requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- By the student asked about, while their parent is not named. Once they are, it is the conversation with them.
  select * into v_one from requests where from_id = p_me and coalesce(sitter_id, id) = v_other order by last_at desc limit 1;
  if found then
    v_hid := sbs_hidden(p_me, v_one);
    v_other := v_one.to_id;
  end if;
  select array_agg(r.id) into v_ids from requests r where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me))
    and case when v_hid then r.from_id = p_me and coalesce(r.sitter_id, r.id) = coalesce(v_one.sitter_id, v_one.id) else not sbs_hidden(p_me, r) end;
  if v_ids is null then return sbs_no('not_found'); end if;
  update requests set from_read_at = now() where id = any (v_ids) and from_id = p_me;
  update requests set to_read_at = now() where id = any (v_ids) and to_id = p_me;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'talk', jsonb_build_object('other', case when v_hid then sbs_other(p_me, v_one) else sbs_person(p_me, v_other) end,
    'blocked', not v_hid and exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'open', exists (select 1 from requests where id = any (v_ids) and status in ('sent', 'accepted', 'chat')) and not sbs_blocked(p_me, v_other) and sbs_active(v_other),
    -- They came by a link and wrote, and nobody has confirmed them.
    'unconfirmed', sbs_newcomer(v_other) and not sbs_trusts(p_me, v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me)
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null and v.declined_at is null),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r), 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from requests r left join sitters s on s.id = r.sitter_id where r.id = any (v_ids) and r.status in ('sent', 'accepted') and not sbs_over(r)),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, case when r.sitter_name = '' then '' else sbs_called(p_me, r) end as sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where r.id = any (v_ids) order by m.created_at desc limit 500) m)));
end $$;

create or replace function sbs_block(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
  -- Blocking takes a student off the list, so blocking one named parent after another would tell whose student is whose.
  if not sbs_open_to(p_me, v_other) and not exists (select 1 from connections where account_id = v_other and other_id = p_me) then
    if (select count(*) from audit_log where actor_id = p_me and action = 'block' and created_at > now() - interval '1 day') >= 5 then return sbs_no('slow_down'); end if;
    insert into audit_log (actor_id, action) values (p_me, 'block');
  end if;
  insert into blocks (account_id, other_id) values (p_me, v_other) on conflict do nothing;
  delete from connections where account_id = p_me and other_id = v_other;
  delete from saved v using sitters s where s.id = v.sitter_id and ((v.account_id = p_me and s.account_id = v_other) or (v.account_id = v_other and s.account_id = p_me));
  delete from recommendations r using sitters s where s.id = r.sitter_id and ((r.author_id = v_other and s.account_id = p_me) or (r.author_id = p_me and s.account_id = v_other));
  v_mail := sbs_call_off(p_me, array(select q.id from requests q where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id)));
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

-- Parents known to a parent the member knows, with how many of those there are. Each of the three has said they know the next, both ways.
create function sbs_common(p_me text) returns table (id text, n int) language sql stable security definer set search_path = public, pg_temp as $$
  select f.id, count(distinct m.c)::int from (select sbs_circle(p_me) as c) m cross join lateral (select sbs_circle(m.c) as id) f
  where f.id <> p_me and sbs_active(m.c) and sbs_trusts(p_me, m.c) and sbs_trusts(m.c, p_me) and sbs_trusts(m.c, f.id) and sbs_trusts(f.id, m.c)
    and not sbs_blocked(p_me, m.c) and not sbs_blocked(m.c, f.id)
  group by f.id
$$;

create or replace function sbs_why(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('why', case when c.school is not null then 'class' when s.name is not null then 'school' else '' end,
    'at', coalesce(c.school, s.name, ''), 'grade', c.grade)
  from accounts me join accounts a on a.id = p_other
    left join lateral (select k.school, k.grade from sbs_classes(p_me, p_other) k order by k.grade, k.school limit 1) c on true
    left join lateral (select min(h.name) as name from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id
      where m.account_id = p_me and t.account_id = p_other) s on true
  where me.id = p_me
$$;

create or replace function sbs_may_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
  v_max int := case when sbs_bool(p, 'all') then 300 else 60 end;
  v_people jsonb;
  v_more boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id),
      'why', case x.rank when 0 then 'class' when 1 then 'school' else '' end, 'common', coalesce(x.common, 0), 'at', coalesce(x.class ->> 'school', x.school, ''), 'grade', (x.class ->> 'grade')::int)
      order by x.n) filter (where x.n <= v_max), '[]'::jsonb), count(*) > v_max
  into v_people, v_more
  from (select c.*, row_number() over (order by c.rank, (c.class ->> 'grade')::int, c.common desc nulls last, c.school, sbs_named(p_me, c.id), c.id) as n
    from (select b.*, case when b.class is not null then 0 when b.school is not null then 1 else 2 end as rank
      from (select a.id, a.name,
          (select jsonb_build_object('school', k.school, 'grade', k.grade) from sbs_classes(p_me, a.id) k order by k.grade, k.school limit 1) as class,
          (select min(s.name) from account_schools m join account_schools t on t.school_id = m.school_id join schools s on s.id = m.school_id
            where m.account_id = p_me and t.account_id = a.id) as school, o.n as common
        from accounts a left join sbs_common(p_me) o on o.id = a.id
        where a.id <> p_me and a.status = 'active' and a.welcomed_at is not null and not sbs_blocked(p_me, a.id) and not sbs_knows(p_me, a.id)
          and a.id not in (select y.id from sbs_says(p_me) y)) b) c
    where c.class is not null or c.school is not null or c.common > 0) x;
  return jsonb_build_object('ok', true, 'people', v_people, 'more', v_more) || sbs_look_mail(p_me, v_looks);
end $$;

-- A name as it is compared: small letters, no accents, dots, dashes or apostrophes, and only the first and last word.
create function sbs_name_key(p_name text) returns text language sql immutable set search_path = public, pg_temp as $$
  select case when t ~ ' ' then split_part(t, ' ', 1) || ' ' || split_part(t, ' ', -1) end
  from (select btrim(regexp_replace(regexp_replace(translate(lower(p_name), 'áàâäãåçéèêëíìîïñóòôöõúùûüýÿ', 'aaaaaaceeeeiiiinooooouuuuyy'), '[''’.-]', '', 'g'), '\s+', ' ', 'g')) as t) x
$$;

-- Looks for a parent by a whole name, first and last. One who shows only a last initial is not found.
create function sbs_find_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := sbs_name_key(sbs_line(p, 'name', 80));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_key is null then return sbs_no('full_name'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'find' and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 20 else 50 end) then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'find');
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id),
      'common', coalesce((select o.n from sbs_common(p_me) o where o.id = x.id), 0)) || sbs_why(p_me, x.id) order by x.id), '[]'::jsonb)
    from (select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.welcomed_at is not null and not sbs_blocked(p_me, a.id) and sbs_full_name(p_me, a.id)
        and (sbs_name_key(a.name) = v_key or exists (select 1 from partners t where t.account_id = a.id and t.agreed_at is not null and sbs_name_key(t.name) = v_key)) order by a.id limit 10) x));
end $$;
create index accounts_name_key on accounts (sbs_name_key(name));

-- The email to the admins when a new account reaches its fourth school or group, since a school is what shows its parents' names.
create function sbs_claims_mail(p_me text, p_before bigint) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', 'claims', 'admins', true, 'from', coalesce(nullif(a.name, ''), 'A new member'), 'from_id', a.id, 'schools', (select jsonb_agg(h.name order by h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = a.id))
  from accounts a where a.id = p_me and a.newcomer and p_before < 4 and (select count(*) from account_schools where account_id = p_me) >= 4
$$;

create or replace function sbs_school_refused(p_me text, p_school text) returns text language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from account_schools where account_id = p_me and school_id = p_school) then return null; end if;
  if not exists (select 1 from schools where id = p_school) then return 'not_found'; end if;
  if (select count(*) from account_schools where account_id = p_me) >= (case when sbs_newcomer(p_me) then 5 else 8 end) then return 'schools'; end if;
  -- One taken off by mistake can be put back.
  if exists (select 1 from accounts where id = p_me and (newcomer or created_at < now() - interval '1 day'))
    and not exists (select 1 from audit_log where actor_id = p_me and action = 'claim_school' and detail ->> 'school' = p_school and created_at > now() - interval '30 days') then
    if (select count(*) from audit_log where actor_id = p_me and action = 'claim_school' and created_at > now() - interval '30 days') >= (case when sbs_newcomer(p_me) then 8 else 3 end) then return 'schools'; end if;
    insert into audit_log (actor_id, action, detail) values (p_me, 'claim_school', jsonb_build_object('school', p_school));
  end if;
  return null;
end $$;

create or replace function sbs_save_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_no text;
  v_had bigint := (select count(*) from account_schools where account_id = p_me);
begin
  perform 1 from accounts where id = p_me and status = 'active' for update;
  if not found then return sbs_no('signed_out'); end if;
  if sbs_bool(p, 'remove') then
    delete from account_schools where account_id = p_me and school_id = v_id and not by_kid;
  else
    v_no := sbs_school_refused(p_me, v_id);
    if v_no is not null then return sbs_no(v_no); end if;
    insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  end if;
  return jsonb_build_object('ok', true, 'schools', sbs_own_schools(p_me), '_mail', sbs_claims_mail(p_me, v_had));
end $$;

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
      'school_id', v_school, 'class_year', v_year, 'year', sbs_school_year());
    update accounts set kids = case when v_id is null then a.kids || v_kid
      else (select jsonb_agg(case when x ->> 'id' = v_id then v_kid else x end order by n) from jsonb_array_elements(a.kids) with ordinality t(x, n)) end where id = p_me;
    if v_stops then delete from sitters where account_id = p_me and kid_id = v_id and draft; end if;
    update sitters set first_name = v_name, class_year = v_year, updated_at = now() where account_id = p_me and kid_id = v_id;
  end if;
  perform sbs_kid_schools(p_me);
  return jsonb_build_object('ok', true, 'kids', (select sbs_kids_out(kids) from accounts where id = p_me), 'schools', sbs_own_schools(p_me), '_mail', sbs_claims_mail(p_me, v_had));
end $$;

create or replace function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
  s schools;
  v_new timestamptz;
  v_had bigint := (select count(*) from account_schools where account_id = p_me);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_school' and created_at > now() - interval '1 day') >= 5
    or (select count(*) from account_schools where account_id = p_me) >= 12 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= (case when sbs_newcomer(p_me) then 5 else 8 end) then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  if sbs_reach(v_name) then return sbs_no('school'); end if;
  v_new := now();
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'), case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end);
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind), 'schools', sbs_own_schools(p_me),
    '_mail', (select coalesce(jsonb_agg(x), '[]'::jsonb) from unnest(array[sbs_claims_mail(p_me, v_had), case when s.added_by = p_me and s.created_at >= v_new then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'from_id', p_me, 'school', s.name, 'what', s.kind, 'city', s.city, 'state', s.state, 'zip', s.zip) end]) x where x is not null));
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

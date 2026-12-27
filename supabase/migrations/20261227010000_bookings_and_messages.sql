-- Bookings and messages apart. A booking is a request with a date, and
-- keeps when it last changed and when each parent last looked at it.
-- Messages are one conversation between two families, whatever request
-- each was written on, and from_read_at and to_read_at are theirs alone.
-- See ADR 23.

alter table requests add column state_at timestamptz not null default now();
alter table requests add column state_by text;
alter table requests add column from_seen_at timestamptz;
alter table requests add column to_seen_at timestamptz;
update requests set state_at = last_at, state_by = last_by, from_seen_at = from_read_at, to_seen_at = to_read_at;

-- Whether r holds a message p_me has not read. The note with a request is read on the booking.
create function sbs_unheard(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from messages m where m.request_id = r.id and m.author_id <> p_me and (r.status = 'chat' or m.created_at <> r.created_at)
    and m.created_at > coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity'))
$$;

-- Whether the other parent changed this booking since p_me looked.
create function sbs_unseen(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select r.status <> 'chat' and r.state_by is distinct from p_me
    and coalesce(case when r.from_id = p_me then r.from_seen_at else r.to_seen_at end, '-infinity') < r.state_at
$$;

-- The numbers at the top. A booking counts until it is seen, and until it is answered when it needs an answer.
create function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.status <> 'chat' and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me)))))
      + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_unheard(p_me, r)))
$$;

create or replace function sbs_touch(p_me text, r requests) returns void language sql security definer set search_path = public, pg_temp as $$
  update requests set last_at = now(), last_by = p_me, state_at = now(), state_by = p_me,
    from_seen_at = case when from_id = p_me then now() else from_seen_at end,
    to_seen_at = case when to_id = p_me then now() else to_seen_at end
  where id = coalesce(r.series, r.id)
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by o.name), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_decline_ask(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  update referral_asks set declined_at = now() where sitter_id = sbs_key(p ->> 'id') and account_id = p_me;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me));
end $$;

create or replace function sbs_confirm(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if not sbs_active(v_id) or not (exists (select 1 from requests where to_id = p_me and from_id = v_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_id)) then
    return sbs_no('not_found');
  end if;
  if sbs_guest(v_id) and sbs_bool(p, 'yes') and sbs_guest(p_me) then
    insert into link_visits (sitter_id, email, account_id, confirmed_at)
    select s.id, a.email, a.id, now() from sitters s, accounts a where s.account_id = p_me and a.id = v_id
      and (exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = v_id)
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = v_id))
    on conflict (sitter_id, email) do update set confirmed_at = now(), declined_at = null, account_id = excluded.account_id;
  elsif sbs_guest(v_id) and sbs_bool(p, 'yes') then
    perform sbs_bring_in(p_me, v_id);
    v_mail := sbs_approved_mail(p_me, v_id);
  elsif sbs_guest(v_id) then
    update link_visits set declined_at = now() where account_id = v_id and sitter_id in (select id from sitters where account_id = p_me);
    update requests set status = 'declined', decided_at = now(), last_at = now(), last_by = p_me, state_at = now(), state_by = p_me, to_seen_at = now()
    where from_id = v_id and to_id = p_me and status in ('sent', 'chat');
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'from_id', p_me, 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    'change', case when p_kind = 'change' then (select q.change from requests q where q.id = r.id) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.notify
$$;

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
    insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, state_by, last_by, series, address, info)
    values (s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, p_me, v_first,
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

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(p_me, case when r.from_id = p_me then r.to_id else r.from_id end),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'last_at', h.state_at, 'more', r.n - 1,
      'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end,
      'unread', sbs_unseen(p_me, h))
      order by h.state_at desc, r.day desc), '[]'::jsonb)
    from (select q.*, row_number() over w as k, count(*) over (partition by q.line) as n
        from (select x.*, case when x.series is null or (x.status = 'accepted' and x.day < current_date) then x.id else x.series || x.status end as line
          from requests x where p_me in (x.from_id, x.to_id) and x.status <> 'chat' order by x.last_at desc limit 600) q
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
    update requests set from_seen_at = now() where id = coalesce(r.series, r.id);
  else
    update requests set to_seen_at = now() where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(p_me, v_other), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'confirmed', exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' and (r.day is null or r.day > current_date - 30) then (select phone from accounts where id = v_other) else '' end,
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
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
end $$;

-- One line for each family p_me has written with, the latest first.
create function sbs_talks(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'talks', (
    select coalesce(jsonb_agg(jsonb_build_object('other', sbs_person(p_me, x.other), 'at', x.created_at, 'mine', x.author_id = p_me, 'preview', left(x.body, 240),
      'unread', exists (select 1 from requests r where p_me in (r.from_id, r.to_id) and x.other in (r.from_id, r.to_id) and sbs_unheard(p_me, r))) order by x.created_at desc), '[]'::jsonb)
    from (select distinct on (y.other) y.other, m.* from (select r.id as rid, case when r.from_id = p_me then r.to_id else r.from_id end as other from requests r where p_me in (r.from_id, r.to_id)) y
      join messages m on m.request_id = y.rid order by y.other, m.created_at desc) x));
end $$;

-- Everything two families have written each other. id is the other's account. Only someone who has asked or written, or been asked or written to, has one.
create function sbs_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from requests where (from_id, to_id) in ((p_me, v_other), (v_other, p_me))) then return sbs_no('not_found'); end if;
  update requests set from_read_at = now() where from_id = p_me and to_id = v_other;
  update requests set to_read_at = now() where to_id = p_me and from_id = v_other;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'talk', jsonb_build_object('other', sbs_person(p_me, v_other),
    'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'open', exists (select 1 from requests where (from_id, to_id) in ((p_me, v_other), (v_other, p_me)) and status in ('sent', 'accepted', 'chat')),
    -- They came by a link and wrote, and nobody has confirmed them.
    'unconfirmed', sbs_guest(v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me)
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null and v.declined_at is null),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from requests r left join sitters s on s.id = r.sitter_id where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) and r.status in ('sent', 'accepted') and not sbs_over(r)),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when m.author_id = p_me or sbs_open_to(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.status <> 'chat' then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, r.sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) order by m.created_at desc limit 500) m)));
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
  if p ? 'account_id' then
    select * into r from requests where (from_id, to_id) in ((p_me, sbs_key(p ->> 'account_id')), (sbs_key(p ->> 'account_id'), p_me))
      order by status in ('sent', 'accepted', 'chat') desc, last_at desc limit 1;
    r.sitter_name := '';
  else
    select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  end if;
  if r.id is null then return sbs_no('not_found'); end if;
  if sbs_blocked(r.from_id, r.to_id) then return sbs_no('blocked'); end if;
  if r.status not in ('sent', 'accepted', 'chat') then return sbs_no('closed'); end if;
  if (select count(*) from messages where author_id = p_me and created_at > now() - interval '1 day') >= 200 then
    return sbs_no('slow_down');
  end if;
  select * into h from requests where id = coalesce(r.series, r.id);
  -- One email for a run of messages: none while an earlier one is still unread.
  select exists (select 1 from requests q where (q.from_id, q.to_id) in ((r.from_id, r.to_id), (r.to_id, r.from_id))
    and sbs_unheard(case when r.from_id = p_me then r.to_id else r.from_id end, q)) into v_told;
  insert into messages (request_id, author_id, body, signed) values (h.id, p_me, v_body, coalesce((select name from partners where email = p ->> '_by'), ''));
  update requests set last_at = now(), last_by = p_me where id = h.id;
  return jsonb_build_object('ok', true, '_mail', case when not v_told then sbs_tell(p_me, r, 'message') end);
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
  return sbs_send_message(p_me, jsonb_build_object('id', v_id, 'body', p ->> 'body', '_by', p ->> '_by')) || jsonb_build_object('id', v_id, 'with', v_to);
end $$;

drop function sbs_unread(text);
drop function sbs_unread_talk(text);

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

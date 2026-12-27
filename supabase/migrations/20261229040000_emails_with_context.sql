-- How it went is asked once for each sitter a family hires, and the emails about a referral,
-- a new school and a report say what they are about. See ADR 48.

-- A booking as the admin is told of it: when it is, who hired whom and how it stands. Never where it is.
create function sbs_booking_facts(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('sitter', r.sitter_name, 'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status,
    'hirer', (select jsonb_build_object('id', id, 'name', name) from accounts where id = r.from_id), 'parent', (select jsonb_build_object('id', id, 'name', name) from accounts where id = r.to_id))
  from requests r where r.id = p_id and r.day is not null
$$;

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
  -- A link in an email works for 60 days after it. An address that stopped is kept.
  delete from mail_addresses where stopped_at is null and sent_at < p_now - interval '60 days';
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'match_contacts', 'add_school', 'add_partner');
  if extract(hour from p_now at time zone 'utc') < 15 then return jsonb_build_object('mail', '[]'::jsonb, 'gone', to_jsonb(v_gone)); end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) and reminded_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.sitter_id is not null
        -- Only the first time a family has this sitter.
        and not exists (select 1 from requests e where e.from_id = q.from_id and e.sitter_id = q.sitter_id and e.id <> q.id and e.status = 'accepted' and (e.asked_at is not null or e.hire_again is not null or sbs_ends(e) < sbs_ends(q)))
        and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) and asked_at is null returning *)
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
    -- Whether the parent who hired could still write a referral.
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
      and not exists (select 1 from audit_log l where l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id and l.detail ->> 'author' = p_me)),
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
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'pronouns', s.pronouns, 'parent_is', s.parent_is, 'id', s.id, 'joins', v_to.id is null) end);
end $$;

create or replace function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
    or (select count(*) from account_schools where account_id = p_me) >= 12 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= 8 then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'));
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending), 'schools', sbs_own_schools(p_me),
    '_mail', case when s.pending and s.added_by = p_me then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'from_id', p_me, 'school', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip) end);
end $$;

create or replace function sbs_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_reason text := sbs_txt(p, 'reason', 1000);
  v_request text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_reason = '' then return sbs_no('reason'); end if;
  if (select count(*) from reports where reporter_id = p_me and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  -- A request can be named only by one of its two parents.
  select id into v_request from requests where id = sbs_key(p ->> 'request_id') and p_me in (from_id, to_id);
  insert into reports (reporter_id, account_id, sitter_id, request_id, reason)
  values (p_me, (select id from accounts where id = sbs_key(p ->> 'account_id')),
    (select id from sitters where id = sbs_key(p ->> 'sitter_id')), v_request, v_reason);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'report', 'admins', true,
    'from', (select name from accounts where id = p_me), 'from_id', p_me,
    'about', (select jsonb_build_object('id', id, 'name', name) from accounts where id = sbs_key(p ->> 'account_id')),
    -- The page is linked when the admin, who is a member like any other, can open it.
    'student', (select jsonb_build_object('id', case when s.visible_to = 'everyone' and not s.draft and not s.paused and not s.hidden then s.id end, 'name', s.first_name,
      'parent', (select jsonb_build_object('id', a.id, 'name', a.name) from accounts a where a.id = s.account_id)) from sitters s where s.id = sbs_key(p ->> 'sitter_id')),
    'booking', sbs_booking_facts(v_request)));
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
        'school_ids', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = a.id),
        'links', (select coalesce(string_agg(s.first_name, ', ' order by s.first_name), '') from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = a.id)) order by a.created_at), '[]'::jsonb)
      from (select * from accounts where by_link and status = 'active' and name <> '' order by created_at limit 200) a),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'waiting', a.by_link, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip,
        'by', sbs_person(s.added_by),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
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

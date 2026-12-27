-- What the review of 2026-12-26 changed in the database. See docs/review.

-- House info is kept once, on the account, and shown with each booking for
-- as long as the other parent may see its address. A booking keeps only
-- its address and a note of its own. See ADR 24.
-- What was written for a booking and is not on the account word for word stays, as that booking's note.
update requests r set info = coalesce((select jsonb_build_object('note', left(string_agg(x.v, E'\n' order by x.n), 2000))
    from accounts a, unnest(array['contact', 'health', 'routine', 'other']) with ordinality k (k, n), lateral (select r.info ->> k.k as v, k.n) x
    where a.id = r.from_id and x.v <> '' and x.v is distinct from a.sit_info ->> k.k having count(*) > 0), '{}')
where r.info <> '{}';

create index messages_author on messages (author_id, created_at);

-- Sign-ins to delete from Supabase Auth, which only the site can do. A row stays until it is done.
create table login_drops (email text primary key, tries int not null default 0, created_at timestamptz not null default now());
alter table login_drops enable row level security;
revoke all on login_drops from anon, authenticated;

-- When the sitter's parent was told of someone who came by their link.
alter table link_visits add column told_at timestamptz;
update link_visits set told_at = created_at where account_id is not null;

-- The clock where a sit is, from how far west the sitter's home is. Near a line between two zones it is the later one,
-- so nothing counts as over before it is. With no home to go by it is Hawaii's, the last of all.
create function sbs_zone(r requests) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when x.lng > -85 then 'America/New_York' when x.lng > -100 then 'America/Chicago' when x.lng > -113 then 'America/Denver'
    when x.lng > -130 then 'America/Los_Angeles' else 'Pacific/Honolulu' end
  from (select coalesce((select lng from accounts where id = r.to_id), (select lng from accounts where id = r.from_id)) as lng) x
$$;

create or replace function sbs_over(r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select r.day is not null and sbs_ends(r) at time zone sbs_zone(r) < now()
$$;

-- An address that nothing here is waiting for any more may still have a sign-in. The daily work keeps the ones that are.
create function sbs_queue_drop() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into login_drops (email) values (old.email) on conflict do nothing;
  return old;
end $$;
create trigger link_visits_drop after delete on link_visits for each row when (old.account_id is null) execute function sbs_queue_drop();
create trigger join_requests_drop after delete on join_requests for each row execute function sbs_queue_drop();
create trigger partners_drop after delete on partners for each row execute function sbs_queue_drop();

create function sbs_house(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'house', (select sbs_info(sit_info) from accounts where id = p_me));
end $$;

create function sbs_save_house(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- Only what was changed is sent, so two parents with the page open do not undo each other.
  update accounts set sit_info = sbs_info(sit_info || p) where id = p_me;
  return jsonb_build_object('ok', true);
end $$;

-- Whether anything here is waiting for this address to sign in, or it has already.
create function sbs_expected(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from accounts where email = e) or exists (select 1 from partners where email = e) or sbs_invited(e) or sbs_came(e) or sbs_applied(e)
$$;

-- The first date that is still today somewhere the site is used. The database's own today is London's, a day ahead of an evening here.
create function sbs_today() returns date language sql stable set search_path = public, pg_temp as $$
  select (now() at time zone 'Pacific/Honolulu')::date
$$;

-- Whatever answers, changes or cancels a sit waits here first, and reads the sit after, so that two parents at one moment go one after the other.
create function sbs_lock_sit(p_id text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform pg_advisory_xact_lock(hashtext(coalesce((select coalesce(sitter_id, series, id) from requests where id = p_id), '')));
end $$;

-- Cancels these sits for p_me, marks each as new for the other parent, and gives the emails that say so.
create function sbs_call_off(p_me text, p_ids text[]) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb;
  v_heads text[];
begin
  with gone as (
    update requests q set status = 'canceled', change = null where q.id = any (p_ids) and q.status in ('sent', 'accepted') and not sbs_over(q) returning q.*)
  select array_agg(x.head), coalesce(jsonb_agg(x.m) filter (where x.m is not null), '[]'::jsonb) into v_heads, v_mail
  from (select distinct on (coalesce(g.series, g.id)) coalesce(g.series, g.id) as head, sbs_tell(p_me, g::requests, 'canceled')
      || jsonb_build_object('repeats', false, 'more', (select count(*) - 1 from gone n where coalesce(n.series, n.id) = coalesce(g.series, g.id))) as m
    from gone g order by coalesce(g.series, g.id), g.day) x;
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = any (v_heads);
  -- Nor can a sit that is over be moved to a new date.
  update requests set change = null where id = any (p_ids) and change is not null;
  return v_mail;
end $$;

-- The site has deleted these sign-ins.
create function sbs_dropped(p_emails text[]) returns boolean language sql security definer set search_path = public, pg_temp as $$
  delete from login_drops where email = any (p_emails);
  select true;
$$;

create or replace function sbs_touch(p_me text, r requests) returns void language sql security definer set search_path = public, pg_temp as $$
  update requests set last_at = now(), state_at = now(), state_by = p_me,
    from_seen_at = case when from_id = p_me then now() else from_seen_at end,
    to_seen_at = case when to_id = p_me then now() else to_seen_at end
  where id = coalesce(r.series, r.id)
$$;

create or replace function sbs_confirm(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_mail jsonb := '[]';
  v_ids text[];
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
    v_ids := array(select id from requests where from_id = v_id and to_id = p_me and status = 'sent');
    update requests set status = 'declined', decided_at = now(), last_at = now(), state_at = now(), state_by = p_me, to_seen_at = now()
    where from_id = v_id and to_id = p_me and status in ('sent', 'chat');
    select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail from (select distinct on (coalesce(q.series, q.id)) sbs_tell(p_me, q::requests, 'declined') as m from requests q
      where q.id = any (v_ids) order by coalesce(q.series, q.id), q.day) x where x.m is not null;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), '_mail', v_mail);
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
    insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, state_by, series, address)
    values (s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, v_first,
      case when p ? 'address' then v_address else me.address end)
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
    update requests set from_seen_at = now() where id = coalesce(r.series, r.id);
  else
    update requests set to_seen_at = now() where id = coalesce(r.series, r.id);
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

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(p_me, case when r.from_id = p_me then r.to_id else r.from_id end),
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

create or replace function sbs_invite(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_me accounts;
  v_there text;
  v_mail jsonb;
begin
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  if v_me.by_link then return sbs_no('by_link'); end if;
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email or exists (select 1 from partners where account_id = p_me and email = v_email) then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= sbs_invites_a_day(p_me) then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null)) and id <> p_me;
  if found then
    insert into connections (account_id, other_id) values (p_me, v_there) on conflict do nothing;
    if sbs_guest(v_there) then
      perform sbs_bring_in(p_me, v_there);
      v_mail := sbs_approved_mail(p_me, v_there);
    end if;
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there), '_mail', v_mail);
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name));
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
  if v_from is null or v_to is null or v_to < v_from or v_from < sbs_today() or v_to > sbs_today() + 367 then return sbs_no('range'); end if;
  -- With no days of the week named it is every date from one to the other, one date included.
  if not p ? 'days' then v_days := array['0', '1', '2', '3', '4', '5', '6']; end if;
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

create or replace function sbs_info(p jsonb) returns jsonb language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object('kids', sbs_txt(p, 'kids', 300), 'contact', sbs_txt(p, 'contact', 600), 'wifi', sbs_line(p, 'wifi', 80), 'wifi_password', sbs_line(p, 'wifi_password', 80),
    'health', sbs_txt(p, 'health', 600), 'routine', sbs_txt(p, 'routine', 600), 'other', sbs_txt(p, 'other', 1000))
$$;

create or replace function sbs_set_sit(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and from_id = p_me and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set address = sbs_line(p, 'address', 200), info = jsonb_build_object('note', sbs_txt(p, 'note', 2000))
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
  update requests set address = '', info = '{}'
  where (address <> '' or info <> '{}') and (status in ('declined', 'canceled') or sbs_ends(requests) < p_now at time zone 'utc' - interval '7 days');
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

create or replace function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_key text := md5(e);
begin
  if not sbs_email_ok(e) then return false; end if;
  if exists (select 1 from accounts where email = e and status <> 'active') then return false; end if;
  select id into v_sitter from sbs_linked(p_token);
  -- Anyone may type anyone's address here, so someone with an account is noted only once they open the link signed in.
  if v_sitter is not null and not exists (select 1 from accounts where email = e) and (select count(*) from link_visits where sitter_id = v_sitter and created_at > now() - interval '1 day') < 50 then
    insert into link_visits (sitter_id, email) values (v_sitter, e) on conflict (sitter_id, email) do update set created_at = now() where link_visits.account_id is null;
  end if;
  if not coalesce(p_admin, false) and not exists (select 1 from accounts where email = e) and not sbs_invited(e) and not sbs_came(e) and not sbs_applied(e)
    and not exists (select 1 from partners x where x.email = e and sbs_active(x.account_id)) then return false; end if;
  if (select count(*) from audit_log where actor_id = v_key and action = 'sign_in' and created_at > now() - interval '15 minutes') >= 5
    or (select count(*) from audit_log where actor_id = v_key and action = 'sign_in' and created_at > now() - interval '1 day') >= 30 then
    return false;
  end if;
  insert into audit_log (actor_id, action) values (v_key, 'sign_in');
  return true;
end $$;

create or replace function sbs_remove_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from partners where account_id = p_me and (sbs_owner(p_me, p) or email = p ->> '_by') returning email into v_email;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_gone', case when not sbs_expected(v_email) then jsonb_build_array(v_email) end);
end $$;

create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'from_id', p_me, 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    'change', case when p_kind = 'change' then (select q.change from requests q where q.id = r.id) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id and q.status in ('sent', 'accepted') and not sbs_over(q)),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.status = 'active'
    -- That a sit is off is told to everyone, whatever they turned off.
    and (o.notify or p_kind in ('canceled', 'left'))
$$;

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
  insert into blocks (account_id, other_id) values (p_me, v_other) on conflict do nothing;
  delete from connections where account_id = p_me and other_id = v_other;
  delete from saved v using sitters s where s.id = v.sitter_id and ((v.account_id = p_me and s.account_id = v_other) or (v.account_id = v_other and s.account_id = p_me));
  delete from recommendations r using sitters s where s.id = r.sitter_id and ((r.author_id = v_other and s.account_id = p_me) or (r.author_id = p_me and s.account_id = v_other));
  v_mail := sbs_call_off(p_me, array(select q.id from requests q where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id)));
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_lock_sit(sbs_key(p ->> 'id'));
  select * into r from requests where id = sbs_key(p ->> 'id') and to_id = p_me and status = 'sent';
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    if r.sitter_id is null or sbs_blocked(r.from_id, r.to_id) or not sbs_active(r.from_id) or not sbs_active(r.to_id) then return sbs_no('closed'); end if;
    -- They said yes to what their page showed, which the other parent may have changed since.
    if p ? 'day' and (sbs_date(p ->> 'day'), sbs_time(p ->> 'start'), sbs_time(p ->> 'end')) is distinct from (r.day, r.start_time, r.end_time) then return sbs_no('moved'); end if;
    -- Dates asked for together are answered together, so one that is past or taken does not stand in the way of the rest.
    if not exists (select 1 from requests q where q.status = 'sent' and (q.id = r.id or q.series = r.series) and not sbs_over(q)) then return sbs_no('past'); end if;
    if sbs_guest(r.from_id) and not exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null) then
      return sbs_no('unconfirmed');
    end if;
    if not exists (select 1 from requests q where q.status = 'sent' and (q.id = r.id or q.series = r.series) and not sbs_over(q)
      and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id)) then return sbs_no('taken'); end if;
  end if;
  update requests q set decided_at = now(),
    status = case when v_accept and not sbs_over(q) and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id) then 'accepted' else 'declined' end
  where q.status = 'sent' and (q.id = r.id or q.series = r.series);
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    select * into r from requests q where q.status = 'accepted' and (q.id = r.id or q.series = r.series) and not sbs_over(q) order by q.id <> r.id, q.day limit 1;
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'id', r.id, '_mail', sbs_tell(p_me, r, case when v_accept then 'accepted' else 'declined' end));
end $$;

create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and ((s.visible_to = 'everyone' and not sbs_guest(p_me) and not sbs_guest(s.account_id))
        or sbs_trusts(s.account_id, p_me)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        or (s.visible_to = 'school' and not sbs_guest(p_me) and not sbs_guest(s.account_id) and exists (
          select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
          where mine.account_id = p_me and theirs.account_id = s.account_id))
        -- Their parent asked for a referral.
        or exists (select 1 from referral_asks r where r.sitter_id = s.id and r.account_id = p_me and r.declined_at is null)
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

create or replace function sbs_asks(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter_id', s.id, 'sitter', s.first_name, 'avatar', s.avatar, 'color', s.color,
    'parent_is', s.parent_is, 'parent', sbs_person(s.account_id)) order by r.created_at desc), '[]'::jsonb)
  from referral_asks r join sitters s on s.id = r.sitter_id
  where r.account_id = p_me and r.declined_at is null and not s.hidden and not s.paused and not s.draft and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
    and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
$$;

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me, p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, sbs_invites_a_day(p_me) - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', case when i.approved then '' else i.email end,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id),
        'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
      from connections c join accounts a on a.id = c.other_id where c.account_id = p_me and a.status = 'active'));
end $$;

create or replace function sbs_open_to(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select p_me = p_id or sbs_trusts(p_id, p_me)
    or exists (select 1 from invitations where (inviter_id, account_id) in ((p_me, p_id), (p_id, p_me)))
    -- Theirs once accepted, or theirs because they asked.
    or exists (select 1 from requests where from_id = p_me and to_id = p_id and status = 'accepted')
    or exists (select 1 from requests where from_id = p_id and to_id = p_me)
    or exists (select 1 from referral_asks r join sitters s on s.id = r.sitter_id where r.account_id = p_me and s.account_id = p_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id and a.by_link where v.account_id = p_id and s.account_id = p_me)
$$;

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
    where not exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and told_at is not null) and me.id = p_me and me.by_link and me.welcomed_at is not null and o.id = s.account_id and o.notify and not sbs_blocked(p_me, o.id);
    insert into link_visits (sitter_id, email, account_id, told_at) select s.id, email, id, case when v_mail is not null then now() end from accounts where id = p_me
    on conflict (sitter_id, email) do update set account_id = excluded.account_id, told_at = coalesce(link_visits.told_at, excluded.told_at);
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, '_mail', v_mail);
end $$;

create or replace function sbs_save_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  old sitters;
  v_first text;
  v_grade int;
  v_rate int;
  v_extra int;
  v_kids int;
  v_miles numeric;
  v_draft boolean;
  v_level text;
  v_parent text;
  v_avatar text;
  v_color text;
  v_pronouns text;
  v_visible text;
  v_zips text[];
  v_ages text[];
  v_training text[];
  v_helps text[];
  v_steps text[];
  v_on jsonb;
  v_other jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'id' is not null then
    select * into old from sitters where id = v_id and account_id = p_me;
    if not found then return sbs_no('not_found'); end if;
    p := jsonb_build_object('first_name', old.first_name, 'grade', 12 - (old.class_year - sbs_school_year()), 'rate', old.rate,
      'rate_extra', old.rate_extra, 'max_kids', old.max_kids, 'travel_miles', old.travel_miles, 'draft', old.draft, 'level', old.level,
      'parent_is', old.parent_is, 'avatar', old.avatar, 'color', old.color, 'pronouns', old.pronouns, 'visible_to', old.visible_to,
      'zips', to_jsonb(old.zips), 'ages', to_jsonb(old.ages), 'training', to_jsonb(old.training),
      'training_on', old.training_on, 'training_other', old.training_other, 'helps', to_jsonb(old.helps),
      'skills', old.skills, 'about', old.about, 'needs_ride', old.needs_ride, 'paused', old.paused) || p;
  else
    p := jsonb_build_object('travel_miles', 1) || p;
  end if;
  v_first := sbs_line(p, 'first_name', 40);
  v_grade := sbs_int(p, 'grade');
  v_rate := sbs_int(p, 'rate');
  v_extra := coalesce(sbs_int(p, 'rate_extra'), 0);
  v_kids := coalesce(sbs_int(p, 'max_kids'), 2);
  v_miles := sbs_num(p, 'travel_miles')::numeric;
  v_draft := sbs_bool(p, 'draft');
  v_level := case when p ->> 'level' in ('sitter', 'with_adult') then p ->> 'level' else 'helper' end;
  v_parent := case when p ->> 'parent_is' in ('mom', 'dad', 'guardian', 'grandmother', 'grandfather', 'aunt', 'uncle')
    then p ->> 'parent_is' else 'parent' end;
  v_avatar := case when p ->> 'avatar' in ('bear', 'cat', 'fox', 'owl', 'panda', 'rabbit', 'frog', 'penguin', 'koala', 'lion')
    then p ->> 'avatar' else 'bear' end;
  v_color := case when p ->> 'color' in ('sky', 'mint', 'butter', 'peach', 'pink', 'lilac', 'sand', 'aqua')
    then p ->> 'color' else 'sky' end;
  v_pronouns := case when p ->> 'pronouns' in ('she', 'he', 'they') then p ->> 'pronouns' else '' end;
  v_visible := case when p ->> 'visible_to' in ('everyone', 'known') then p ->> 'visible_to' else 'school' end;
  v_zips := sbs_zips(p, 'zips');
  v_ages := sbs_pick(p, 'ages', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_training := sbs_pick(p, 'training', array['course', 'cpr', 'first_aid', 'epinephrine']);
  -- A date that has not come yet is left off.
  select coalesce(jsonb_object_agg(k, p -> 'training_on' ->> k), '{}'::jsonb) into v_on
  from unnest(v_training) k where sbs_date(p -> 'training_on' ->> k) <= current_date + 1;
  select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'on', case when t.at <= current_date + 1 then t.at end) order by t.n), '[]'::jsonb) into v_other
  from (select sbs_line(x, 'name', 60) as name, sbs_date(x ->> 'on') as at, n
    from jsonb_array_elements(case when jsonb_typeof(p -> 'training_other') = 'array' then p -> 'training_other' else '[]'::jsonb end) with ordinality e (x, n)
    where jsonb_typeof(x) = 'object' and sbs_line(x, 'name', 60) <> '' order by n limit 5) t;
  v_helps := sbs_pick(p, 'helps', array['homework', 'bedtime', 'dinner']);
  v_steps := coalesce(old.steps, '{}');
  if p ->> 'step' in ('name', 'kind', 'kids', 'price', 'area', 'hours', 'training', 'about', 'seen') and not p ->> 'step' = any (v_steps) then
    v_steps := v_steps || (p ->> 'step');
  end if;
  if v_first = '' then return sbs_no('first_name'); end if;
  if sbs_reach(v_first || ' ' || sbs_txt(p, 'about', 600) || ' ' || sbs_line(p, 'skills', 200) || ' ' || v_other::text) then return sbs_no('reach'); end if;
  -- A first name with the parent's last name after it is a full name.
  if position(' ' in v_first) > 0 and exists (select 1 from accounts a where a.id = p_me and position(' ' in a.name) > 0
    and lower(split_part(a.name, ' ', -1)) = any (string_to_array(lower(v_first), ' '))) then return sbs_no('last_name'); end if;
  if v_grade is null or (v_grade not between 6 and 12
    -- A page can still be paused or changed once they have finished school.
    and v_grade is distinct from 12 - (old.class_year - sbs_school_year())) then return sbs_no('grade'); end if;
  -- A page is not published before the parts that matter most were filled in.
  if old.draft and not v_draft and not v_steps @> array['name', 'kind', 'kids', 'price'] then return sbs_no('unfinished'); end if;
  if (v_rate is null and (not v_draft or coalesce(p ->> 'rate', '') <> '')) or v_rate not between 0 and 200 then return sbs_no('rate'); end if;
  if v_extra not between 0 and 50 or (coalesce(p ->> 'rate_extra', '') <> '' and sbs_int(p, 'rate_extra') is null) then return sbs_no('rate_extra'); end if;
  if v_miles not between 0.25 and 25 or (v_miles is null and cardinality(v_zips) = 0) then return sbs_no('travel'); end if;
  if v_kids not between 1 and 6 then v_kids := 2; end if;
  if p ->> 'id' is null then
    if (select count(*) from sitters where account_id = p_me) >= 6 then return sbs_no('too_many'); end if;
    insert into sitters (account_id, first_name, class_year, level, rate, rate_extra, travel_miles, zips, avatar, color, pronouns,
      about, ages, max_kids, training, training_on, training_other, helps, skills, needs_ride, paused, visible_to, parent_is, draft, steps)
    values (p_me, v_first, sbs_school_year() + 12 - v_grade, v_level, v_rate, v_extra, v_miles, v_zips, v_avatar, v_color,
      v_pronouns, sbs_txt(p, 'about', 600), v_ages, v_kids, v_training, v_on, v_other, v_helps, sbs_line(p, 'skills', 200),
      sbs_bool(p, 'needs_ride'), sbs_bool(p, 'paused'), v_visible, v_parent, v_draft, v_steps)
    returning id into v_id;
  else
    update sitters set first_name = v_first, class_year = sbs_school_year() + 12 - v_grade, level = v_level, rate = v_rate,
      rate_extra = v_extra, travel_miles = v_miles, zips = v_zips, avatar = v_avatar, color = v_color, pronouns = v_pronouns,
      about = sbs_txt(p, 'about', 600), ages = v_ages, max_kids = v_kids, training = v_training, training_on = v_on, training_other = v_other, helps = v_helps,
      skills = sbs_line(p, 'skills', 200), needs_ride = sbs_bool(p, 'needs_ride'), paused = sbs_bool(p, 'paused'),
      visible_to = v_visible, parent_is = v_parent, draft = v_draft, steps = v_steps,
      updated_at = now()
    where id = v_id and account_id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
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
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status,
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

create or replace function sbs_unheard(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from messages m where m.request_id = r.id and m.author_id <> p_me and (r.day is null or m.created_at <> r.created_at)
    and m.created_at > coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity'))
$$;

create or replace function sbs_unseen(p_me text, r requests) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select r.day is not null and r.state_by is distinct from p_me
    and coalesce(case when r.from_id = p_me then r.from_seen_at else r.to_seen_at end, '-infinity') < r.state_at
$$;

create or replace function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.day is not null and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me)))))
      + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_unheard(p_me, r)))
$$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  -- Everything is checked before any of it is saved, so a refusal leaves a new member new.
  if jsonb_typeof(p -> 'school_ids') = 'array' then
    -- A pending school may be kept by whoever has it, and picked by nobody else.
    select coalesce(array_agg(s.id), '{}') into v_ids from schools s
    where s.id in (select sbs_key(x) from jsonb_array_elements_text(p -> 'school_ids') x)
      and (not s.pending or exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = s.id));
    if cardinality(v_ids) > 5 then return sbs_no('schools'); end if;
    if exists (select 1 from accounts where id = p_me and created_at < now() - interval '1 day')
      and exists (select 1 from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x)) then
      if (select count(*) from audit_log where actor_id = p_me and action = 'claim_school' and created_at > now() - interval '30 days')
        + (select count(*) from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x)) > 3 then return sbs_no('schools'); end if;
      insert into audit_log (actor_id, action, detail)
      select p_me, 'claim_school', jsonb_build_object('school', x) from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x);
    end if;
  end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  if v_ids is not null then
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id)
    select p_me, s.id from schools s where s.id = any (v_ids) limit 10;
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
  return jsonb_build_object('ok', true, 'again', v_again, '_mail', case when not v_again and coalesce(v_to.notify, true) then
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'id', s.id, 'joins', v_to.id is null) end);
end $$;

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
  select * into s from sitters where id = r.sitter_id;
  if not found then return sbs_no('not_found'); end if;
  -- A sitter's own parent may go past the hours on the page, but not into another sit.
  if r.from_id = p_me and not sbs_fits(s, v_day, v_start, v_end, r.id) then return sbs_no('not_free'); end if;
  if sbs_taken(r.sitter_id, v_day, v_start, v_end, r.id) then return sbs_no('taken'); end if;
  if r.status = 'sent' then
    update requests set day = v_day, start_time = v_start, end_time = v_end where id = r.id and status = 'sent' returning * into r;
    if not found then return sbs_no('not_found'); end if;
  else
    update requests set change = jsonb_build_object('by', p_me, 'day', v_day, 'start', to_char(v_start, 'HH24:MI'), 'end', to_char(v_end, 'HH24:MI')) where id = r.id and status = 'accepted';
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
    if r.sitter_id is null or sbs_blocked(r.from_id, r.to_id) or not sbs_active(r.from_id) or not sbs_active(r.to_id) then return sbs_no('closed'); end if;
    if sbs_over(r) then return sbs_no('past'); end if;
    if p ? 'day' and (p ->> 'day', p ->> 'start', p ->> 'end') is distinct from (r.change ->> 'day', r.change ->> 'start', r.change ->> 'end') then return sbs_no('moved'); end if;
    if (r.change ->> 'day')::date < sbs_today() then return sbs_no('past'); end if;
    if sbs_taken(r.sitter_id, (r.change ->> 'day')::date, (r.change ->> 'start')::time, (r.change ->> 'end')::time, r.id) then return sbs_no('taken'); end if;
    update requests set day = (r.change ->> 'day')::date, start_time = (r.change ->> 'start')::time, end_time = (r.change ->> 'end')::time, change = null, reminded_at = null
    where id = r.id and status = 'accepted' returning * into r;
    if not found then return sbs_no('not_found'); end if;
  else
    update requests set change = null where id = r.id;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', case when v_accept then sbs_tell(p_me, r, 'changed') when r.change ->> 'by' <> p_me then sbs_tell(p_me, r, 'kept') end);
end $$;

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
  update requests q set status = 'canceled', change = null
  where q.id = r.id or (q.series = r.series and q.status in ('sent', 'accepted') and not sbs_over(q) and (r.status = 'sent' or sbs_bool(p, 'all')));
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, 'canceled'));
end $$;

create or replace function sbs_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_lat double precision := sbs_num(p, 'lat');
  v_lng double precision := sbs_num(p, 'lng');
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'sitter', sbs_card(p_me, s) || jsonb_build_object(
    'since', (select created_at from accounts where id = s.account_id),
    -- How many times the viewer has hired them.
    'hired', (select count(*) from requests q where q.sitter_id = s.id and q.from_id = p_me
      and q.status = 'accepted' and q.day <= sbs_today()),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    -- spans are the stretches of that date still open. start and end are the first and the last of them.
    'calendar', (
      select coalesce(jsonb_agg(jsonb_build_object('day', g.d::date, 'start', sbs_clock(lower(x.f)), 'end', sbs_clock(upper(x.f)),
        'spans', (select jsonb_agg(jsonb_build_array(sbs_clock(lower(u)), sbs_clock(upper(u))) order by lower(u)) from unnest(x.f) u)) order by g.d), '[]'::jsonb)
      from generate_series(sbs_today()::timestamp, sbs_today() + 93, interval '1 day') g (d),
        lateral (select sbs_free(s, g.d::date) as f) x
      where not isempty(x.f)),
    'recommendations', (
      select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(p_me, r.author_id), 'relation', r.relation,
        'note', r.note, 'at', r.created_at, 'mine', r.author_id = p_me) order by r.created_at desc), '[]'::jsonb)
      from recommendations r join accounts a on a.id = r.author_id
      where r.sitter_id = s.id and a.status = 'active'),
    'may_refer', sbs_may_refer(p_me, s.id),
    -- A request of theirs that is still ahead: waiting for an answer, or accepted and not yet past.
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= sbs_today())))
      order by q.created_at desc limit 1))) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, s) || jsonb_build_object('travel_miles', s.travel_miles,
      'zips', to_jsonb(s.zips), 'hours', s.hours, 'visible_to', s.visible_to, 'steps', to_jsonb(s.steps),
      'days', (select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'off', x.off,
          'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
        from sitter_days x where x.sitter_id = s.id and x.day >= sbs_today()),
      'booked', (select coalesce(jsonb_agg(q.day order by q.day), '[]'::jsonb) from requests q
        where q.sitter_id = s.id and q.status = 'accepted' and q.day >= sbs_today())) order by s.created_at), '[]'::jsonb)
    from sitters s where s.account_id = p_me));
end $$;

create or replace function sbs_remove_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  -- Nobody is left expecting a sitter whose page is gone.
  perform pg_advisory_xact_lock(hashtext(v_id));
  v_mail := sbs_call_off(p_me, array(select id from requests where sitter_id = v_id));
  delete from sitters where id = v_id;
  return jsonb_build_object('ok', true, '_mail', v_mail);
end $$;

create or replace function sbs_admin_set_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'status' = 'suspended' and v_id = p_me then return sbs_no('self'); end if;
  update accounts set
    status = case when p ->> 'status' in ('active', 'suspended') then p ->> 'status' else status end
  where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'admin_set_account', jsonb_build_object('account', v_id, 'status', p ->> 'status'));
  -- They can no longer sign in to answer or cancel, so what is ahead is off and the other parents are told.
  if p ->> 'status' = 'suspended' then v_mail := sbs_call_off(v_id, array(select id from requests where v_id in (from_id, to_id))); end if;
  return jsonb_build_object('ok', true, '_mail', v_mail);
end $$;

create or replace function sbs_free(s sitters, d date, p_but text default null) returns int4multirange language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select range_agg(f) from unnest(
      int4multirange(sbs_stretch(w[1], w[2])) - coalesce((select range_agg(coalesce(sbs_stretch(q.start_time, q.end_time), int4range(0, 2880)))
        from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day = d and q.id is distinct from p_but), '{}'::int4multirange)) f
    where upper(f) - lower(f) >= 30
    -- What is left past midnight is the next date's, and no sit may start there.
    and lower(f) < 1440), '{}'::int4multirange)
  from (select sbs_window(s, d) as w) x
$$;

create or replace function sbs_admin_set_lead(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_school text := sbs_key(p ->> 'school_id');
  v_on boolean := sbs_bool(p, 'on');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (v_on and not sbs_active(v_id)) or not exists (select 1 from schools where id = v_school) then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_set_lead', jsonb_build_object('account', v_id, 'school', v_school, 'on', v_on));
  if not v_on then
    delete from school_leads where school_id = v_school and account_id = v_id;
    update lead_offers set declined_at = now() where school_id = v_school and account_id = v_id;
    return jsonb_build_object('ok', true);
  end if;
  insert into account_schools (account_id, school_id) values (v_id, v_school) on conflict do nothing;
  insert into school_leads (school_id, account_id) values (v_school, v_id) on conflict do nothing;
  delete from lead_offers where school_id = v_school and account_id = v_id;
  if sbs_guest(v_id) then perform sbs_bring_in(p_me, v_id); end if;
  return jsonb_build_object('ok', true, '_mail', case when v_id <> p_me then jsonb_build_object('kind', 'lead',
    'to', (select email from accounts where id = v_id), 'from', (select name from accounts where id = p_me), 'school', (select name from schools where id = v_school)) end);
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
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  if not exists (select 1 from accounts where email = e) then
    insert into join_requests (email, role, zip, school_id, school, city, state, school_zip, school_lat, school_lng)
    values (e, p ->> 'role', p ->> 'zip', (select id from schools where id = sbs_key(p ->> 'school_id') and v_school = '' and not pending),
      v_school, case when v_school = '' then '' else v_city end, case when v_school = '' then '' else v_state end,
      case when v_school = '' then '' else v_szip end, case when v_school <> '' then sbs_num(p, 'school_lat') end, case when v_school <> '' then sbs_num(p, 'school_lng') end)
    on conflict (email) do update set created_at = now(), role = excluded.role, zip = excluded.zip, school_id = excluded.school_id,
      school = excluded.school, city = excluded.city, state = excluded.state,
      school_zip = excluded.school_zip, school_lat = excluded.school_lat, school_lng = excluded.school_lng;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_delete_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
  insert into login_drops (email) select unnest(v_gone) on conflict do nothing;
  return jsonb_build_object('ok', true, '_mail', v_mail, '_gone', to_jsonb(v_gone));
end $$;

create or replace function sbs_card(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'pronouns', s.pronouns, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training),
    'training_on', s.training_on, 'training_other', s.training_other,
    'helps', to_jsonb(s.helps), 'skills', s.skills, 'needs_ride', s.needs_ride, 'paused', s.paused, 'hidden', s.hidden,
    'mine', s.account_id = p_me, 'about', s.about, 'parent_is', s.parent_is, 'draft', s.draft,
    -- What another parent wrote, for the tile: from one who hired them if there is one, then the newest.
    'quote', (select jsonb_build_object('note', r.note, 'name', sbs_named(p_me, a.id), 'relation', r.relation)
              from recommendations r join accounts a on a.id = r.author_id
              where r.sitter_id = s.id and a.status = 'active' and r.note <> ''
              order by (r.relation = 'hired') desc, r.created_at desc limit 1),
    'parent', sbs_person(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'families', (select count(distinct q.from_id) from requests q
                 where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'repeat', (select count(distinct q.from_id) from requests q where q.sitter_id = s.id and q.hire_again),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
$$;

create or replace function sbs_feedback(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'hire_again' is null or p ->> 'hire_again' not in ('true', 'false') then return sbs_no('fields'); end if;
  update requests set hire_again = (p ->> 'hire_again')::boolean, feedback_note = sbs_txt(p, 'note', 500), feedback_at = now()
  where id = sbs_key(p ->> 'id') and from_id = p_me and status = 'accepted' and (day is null or day <= sbs_today());
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_may_refer(p_me text, p_sitter text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not sbs_guest(p_me) or exists (select 1 from referral_asks where sitter_id = p_sitter and account_id = p_me)
    or exists (select 1 from requests where sitter_id = p_sitter and from_id = p_me and status = 'accepted' and day <= sbs_today())
$$;

create or replace function sbs_askable(p_me text, p_sitter text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.name <> '' and not sbs_blocked(p_me, a.id) and (sbs_knows(p_me, a.id)
    or exists (select 1 from requests q where q.sitter_id = p_sitter and q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today()))
$$;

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
    or (select count(*) from account_schools where account_id = p_me) >= 10 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= 5 then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'));
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending),
    '_mail', case when s.pending and s.added_by = p_me then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'school', s.name) end);
end $$;

create or replace function sbs_referral_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id),
      'state', case when exists (select 1 from recommendations r where r.sitter_id = v_id and r.author_id = a.id) then 'done'
        when exists (select 1 from referral_asks r where r.sitter_id = v_id and (r.email = a.email or r.account_id = a.id)) then 'asked' else '' end)
      order by sbs_named(p_me, a.id), a.id), '[]'::jsonb) from accounts a where a.id in (select sbs_askable(p_me, v_id))));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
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

create or replace function sbs_match_contacts(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_hashes text[];
  v_out jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if jsonb_typeof(p -> 'hashes') <> 'array' or jsonb_array_length(p -> 'hashes') > 5000 then return sbs_no('fields'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'match_contacts' and created_at > now() - interval '1 day') >= 5 then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'match_contacts', jsonb_build_object('count', jsonb_array_length(p -> 'hashes')));
  select coalesce(array_agg(x), '{}') into v_hashes from jsonb_array_elements_text(p -> 'hashes') x where x ~ '^[0-9a-f]{64}$';
  insert into connections (account_id, other_id)
  select p_me, a.id from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes)
  on conflict do nothing;
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'hash', a.email_hash,
    'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
  into v_out from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes);
  return jsonb_build_object('ok', true, 'matches', v_out);
end $$;

drop function sbs_set_day(text, jsonb);
alter table requests drop column last_by;
alter table accounts drop column verified_at;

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

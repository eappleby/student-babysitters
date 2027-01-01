-- A referral for a family, from the parent of a student who babysat for them. Only the family and a sitter's parent
-- they have a request or booking ahead with can read it. See ADR 81.
create table family_referrals (
  id text primary key default sbs_id('frec'),
  account_id text not null references accounts (id) on delete cascade,
  author_id text not null references accounts (id) on delete cascade,
  note text not null check (length(note) between 1 and 300),
  created_at timestamptz not null default now(),
  unique (account_id, author_id),
  check (account_id <> author_id)
);
create index family_referrals_author on family_referrals (author_id);
alter table family_referrals enable row level security;
revoke all on family_referrals from anon, authenticated;

-- A parent may write one once their student has babysat for the family. One the family removed is not written again.
create function sbs_may_refer_family(p_me text, p_family text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from requests where from_id = p_family and to_id = p_me and status = 'accepted' and day <= sbs_today()) and not sbs_blocked(p_me, p_family)
    and not exists (select 1 from audit_log where action = 'drop_family_referral' and actor_id = p_family and detail ->> 'author' = p_me)
$$;

-- A family's referrals, newest first, and how many they removed.
create function sbs_family_referrals(p_me text, p_family text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'list', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(p_me, r.author_id), 'note', r.note, 'at', r.created_at) order by r.created_at desc), '[]'::jsonb)
      from family_referrals r join accounts a on a.id = r.author_id where r.account_id = p_family and a.status = 'active'),
    'dropped', (select count(*) from audit_log where action = 'drop_family_referral' and actor_id = p_family))
$$;

-- Written on a booking, which says whose family it is. An empty note takes it back.
create function sbs_refer_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_family text;
  v_note text := sbs_txt(p, 'note', 300);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select from_id into v_family from requests where id = sbs_key(p ->> 'id') and to_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_note = '' then
    delete from family_referrals where account_id = v_family and author_id = p_me;
    return jsonb_build_object('ok', true);
  end if;
  if not sbs_may_refer_family(p_me, v_family) then return sbs_no('not_found'); end if;
  if sbs_reach(v_note) then return sbs_no('reach'); end if;
  insert into family_referrals (account_id, author_id, note) values (v_family, p_me, v_note)
  on conflict (account_id, author_id) do update set note = excluded.note;
  return jsonb_build_object('ok', true);
end $$;

create function sbs_drop_family_referral(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_author text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from family_referrals where id = sbs_key(p ->> 'id') and account_id = p_me returning author_id into v_author;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'drop_family_referral', jsonb_build_object('author', v_author));
  return jsonb_build_object('ok', true);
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
    update requests set from_seen_at = now(), from_read_at = greatest(from_read_at, created_at) where id = coalesce(r.series, r.id);
  else
    -- What came with it is shown while it waits for an answer, and in Messages after that.
    update requests set to_seen_at = now(), to_read_at = case when r.status = 'sent' then greatest(to_read_at, created_at) else to_read_at end where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', sbs_called(p_me, r), 'stranger', r.stranger, 'with_adult', r.with_adult, 'said_along', r.said_along,
    -- Whether this family has not booked this student before.
    'first', not exists (select 1 from requests q where q.from_id = r.from_id and q.sitter_id = r.sitter_id and q.status = 'accepted' and q.id <> r.id),
    -- For the parent answering: whether the hours are usual, and what there is to know of who asks.
    'usual', case when r.to_id = p_me and r.status = 'sent' then (select sbs_fits(s, r.day, r.start_time, r.end_time, r.id) from sitters s where s.id = r.sitter_id) end,
    'about', case when r.to_id = p_me then (select jsonb_build_object('since', a.created_at,
        'canceled', sbs_called_off(a.id, null),
        'hired', (select count(*) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'sitters', (select count(distinct coalesce(q.sitter_id, q.to_id)) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'schools', (select coalesce(jsonb_agg(h.name order by h.name), '[]'::jsonb) from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id where m.account_id = p_me and t.account_id = a.id))
      from accounts a where a.id = r.from_id) end, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_other(p_me, r), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me and sbs_called(p_me, r) = r.sitter_name),
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again, 'sit_again', r.sit_again,
    -- Whether the parent who hired could still write a referral.
    'review', case when r.from_id = p_me then (select jsonb_build_object('relation', x.relation, 'note', x.note) from recommendations x where x.sitter_id = r.sitter_id and x.author_id = p_me) end,
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)),
    -- What other sitters' parents wrote about the family, for the one they ask, while it waits or is ahead.
    'referrals', case when r.to_id = p_me and r.status in ('sent', 'accepted') and not sbs_over(r) and not sbs_blocked(p_me, v_other) then sbs_family_referrals(p_me, r.from_id) end,
    -- The reader's own, and whether they may write it.
    'my_referral', case when r.to_id = p_me then (select x.note from family_referrals x where x.account_id = r.from_id and x.author_id = p_me) end,
    'may_refer', r.to_id = p_me and sbs_may_refer_family(p_me, r.from_id),
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', case when sbs_hidden(p_me, r) then jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null) else sbs_tie(p_me, v_other) end || jsonb_build_object('mutual', sbs_mutual(r.to_id, r.from_id), 'says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids',
        -- The saved kids of the ages asked for.
        (select jsonb_agg(k ->> 'id') from jsonb_array_elements(a.kids) k where r.who ? sbs_age_group(k ->> 'born', r.day)), '[]'), r.day, r.who)) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end', 'until', r.change ->> 'until') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    -- For the family that hires, when the sit is at their home.
    'ride', case when r.from_id = p_me and not sbs_hidden(p_me, r) and not sbs_blocked(p_me, v_other) then (select sbs_ride(s, a.lat, a.lng) from sitters s, accounts a where s.id = r.sitter_id and a.id = p_me and r.address <> '' and r.address = a.address) end,
    'needs_ride', case when not sbs_hidden(p_me, r) then (select s.needs_ride from sitters s where s.id = r.sitter_id) end, 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), ''))
    -- Phone numbers are shared once the request is accepted, and not before.
    || case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30) then sbs_numbers(p_me, v_other, v_by) else jsonb_build_object('phone', '', 'second', null) end);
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
    'since', a.created_at, 'joined', (select s.first_name from sbs_notices(p_me) n join sitters s on s.id = n.sitter where n.kind = 'joined' and n.who = a.id), 'tie', sbs_tie(p_me, a.id), 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'blocked', sbs_blocked(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'activity', sbs_activity(p_me, a.id),
    -- Nobody reads a family's referrals on their page but the family.
    'referrals', case when a.id = p_me then sbs_family_referrals(p_me, p_me) end,
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

create or replace function sbs_block(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
  v_mail jsonb := '[]';
  v_link boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if v_other = p_me then return sbs_no('self'); end if;
  if not exists (select 1 from accounts where id = v_other) then return sbs_no('not_found'); end if;
  if not sbs_bool(p, 'on') then
    delete from blocks where account_id = p_me and other_id = v_other;
    return jsonb_build_object('ok', true, 'me', sbs_me_as(p_me, p ->> '_by'));
  end if;
  -- Blocking takes a student off the list, so blocking one named parent after another would tell whose student is whose.
  if not sbs_open_to(p_me, v_other) and not exists (select 1 from connections where account_id = v_other and other_id = p_me) then
    if (select count(*) from audit_log where actor_id = p_me and action = 'block' and created_at > now() - interval '1 day') >= 5 then return sbs_no('slow_down'); end if;
    insert into audit_log (actor_id, action) values (p_me, 'block');
  end if;
  insert into blocks (account_id, other_id) values (p_me, v_other) on conflict do nothing;
  delete from connections where account_id = p_me and other_id = v_other;
  v_link := sbs_end_links(p_me, v_other);
  delete from saved v using sitters s where s.id = v.sitter_id and ((v.account_id = p_me and s.account_id = v_other) or (v.account_id = v_other and s.account_id = p_me));
  delete from recommendations r using sitters s where s.id = r.sitter_id and ((r.author_id = v_other and s.account_id = p_me) or (r.author_id = p_me and s.account_id = v_other));
  delete from family_referrals where (account_id, author_id) in ((p_me, v_other), (v_other, p_me));
  v_mail := sbs_call_off(p_me, array(select q.id from requests q where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id)));
  return jsonb_build_object('ok', true, 'me', sbs_me_as(p_me, p ->> '_by'), 'new_link', v_link, '_mail', v_mail);
end $$;

create or replace function sbs_notices(p_me text) returns table (kind text, at timestamptz, who text, sitter text) language sql stable security definer set search_path = public, pg_temp as $$
  with joined as (
    select v.account_id as id, max(v.created_at) as at, min(s.id) as sitter from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.confirmed_at is null and not sbs_turned_away(p_me, a.id) and a.newcomer and a.status = 'active' and a.name <> '' and not sbs_trusts(p_me, a.id) and not sbs_blocked(p_me, a.id)
      and not exists (select 1 from requests q where q.from_id = a.id and q.to_id = p_me and q.status = 'accepted')
    group by v.account_id)
  -- Someone who joined from a student's link, to confirm or decline.
  select 'joined', j.at, j.id, j.sitter from joined j
  -- A referral another parent asked for.
  union all select 'ask', r.created_at, s.account_id, s.id from referral_asks r join sitters s on s.id = r.sitter_id
    where r.account_id = p_me and r.declined_at is null and not s.hidden and not s.paused and not s.draft and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me) and sbs_may_refer(p_me, s.id)
  union all select 'says', y.at, y.id, null from sbs_says(p_me) y where y.id not in (select j.id from joined j)
  union all select 'too', t.at, t.id, null from sbs_knows_too(p_me) t
  -- Someone the member invited who is here now.
  union all select 'here', a.welcomed_at, a.id, null from invitations i join accounts a on a.id = i.account_id
    where i.inviter_id = p_me and not i.by_admin and a.status = 'active' and a.name <> '' and a.welcomed_at > greatest(i.created_at, now() - interval '30 days') and not sbs_blocked(p_me, a.id)
  -- A referral written for one of the member's students.
  union all select 'referral', r.created_at, r.author_id, s.id from recommendations r join sitters s on s.id = r.sitter_id
    where s.account_id = p_me and r.created_at > now() - interval '30 days' and sbs_active(r.author_id) and not sbs_blocked(p_me, r.author_id)
  -- A referral written for the member's family.
  union all select 'family', r.created_at, r.author_id, null from family_referrals r
    where r.account_id = p_me and r.created_at > now() - interval '30 days' and sbs_active(r.author_id) and not sbs_blocked(p_me, r.author_id)
  -- One line for all the parents who joined lately with a kid in the grade of one of the member's.
  union all select 'grades', max(a.welcomed_at), null, null from accounts a
    where a.id in (select c.id from sbs_classes(p_me) c) and a.welcomed_at > now() - interval '30 days' and not sbs_knows(p_me, a.id) and a.id not in (select y.id from sbs_says(p_me) y) and a.id not in (select j.id from joined j)
    having count(*) > 0
  -- A new school year has begun since a kid's grade was last looked at.
  union all select 'year', make_date(sbs_school_year() - 1, 7, 1)::timestamptz, null, null from accounts a
    where a.id = p_me and exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year())
$$;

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

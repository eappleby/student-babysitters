-- What the review of 2026-12-29 found. See docs/review/2026-12-29.

-- A hash of each email was for matching contacts, which are gone.
drop trigger if exists accounts_hash_email on accounts;
drop function sbs_hash_email() cascade;
alter table accounts drop column email_hash;

-- Whom a parent turned away. It was a mark on the visits to a student's link, which many never made, and each thing that read
-- those took it another way. Saying they know someone outweighs it, for as long as they say so.
create table turned_away (
  account_id text not null references accounts (id) on delete cascade,
  other_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (account_id, other_id),
  check (account_id <> other_id)
);
create index turned_away_other on turned_away (other_id);
alter table turned_away enable row level security;
revoke all on turned_away from anon, authenticated;
insert into turned_away (account_id, other_id, created_at) select s.account_id, v.account_id, max(v.declined_at) from link_visits v join sitters s on s.id = v.sitter_id
  where v.declined_at is not null and v.account_id is not null and v.account_id <> s.account_id group by 1, 2;
create function sbs_turned_away(p_owner text, p_viewer text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from turned_away where account_id = p_owner and other_id = p_viewer) and not sbs_trusts(p_owner, p_viewer)
$$;

-- What a member may do so often a day is counted and then done, so whoever does it many times at one moment waits their turn.
create function sbs_in_turn(p_me text) returns void language sql security definer set search_path = public, pg_temp as $$
  select pg_advisory_xact_lock(hashtext('turn' || p_me))
$$;
-- A name that would pass for the site itself, whatever stands between its letters and whatever else looks like them.
create function sbs_sites_name(p_name text) returns boolean language sql immutable as $$
  select t ~ 'babysitters|studentbab(y|ie)s' or t ~ '^(the|site)?(admin|administrator|support|moderator|customerservice|helpdesk)s?(team)?$' or t ~ '^(the|site)?(security|safety|trust|accounts?)team$'
  from (select regexp_replace(translate(lower(normalize(p_name, NFKC)), 'áàâäãåçéèêëíìîïñóòôöõúùûüýÿаеорсухіѕтвмнкԁбαεορτυικνßł013457', 'aaaaaaceeeeiiiinooooouuuuyyaeopcyxistbmhkdbaeoptuiknsloieast'), '[^a-z]+', '', 'g') as t) x
$$;
-- Whether someone turned away came by a link this family still shares. If so every link of theirs ends, since those who send one
-- often send all, and Share makes new ones. An older visit was by a link that is gone already.
create function sbs_end_links(p_me text, p_other text) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not exists (select 1 from link_visits v join sitter_links l on l.sitter_id = v.sitter_id join sitters s on s.id = v.sitter_id
    where s.account_id = p_me and v.account_id = p_other and v.created_at >= l.created_at) then return false; end if;
  delete from sitter_links where sitter_id in (select id from sitters where account_id = p_me);
  return true;
end $$;

-- A report about a student keeps whose they are.
update reports r set account_id = s.account_id from sitters s where s.id = r.sitter_id and r.account_id is null;

-- What the site called off is not put down to a parent, as the first look at old bookings did.
update requests r set canceled_by = null from audit_log l where (l.action = 'admin_set_account' and l.detail ->> 'status' = 'suspended' and l.created_at = r.canceled_at and l.detail ->> 'account' = r.canceled_by)
  or (l.action = 'admin_cancel_booking' and l.detail ->> 'booking' = r.id);

-- Who says they know the member comes with the parents they may know.
drop function sbs_classmates(text, jsonb);

create or replace function sbs_look_mail(p_me text, p_looks int) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_looks = 200 then jsonb_build_object('_mail', jsonb_build_object('kind', 'looks', 'admins', true, 'from', (select name from accounts where id = p_me), 'from_id', p_me)) else '{}'::jsonb end
$$;

create or replace function sbs_lapse() returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
    update requests set canceled_by = null where id = r.id;
    v_mail := v_mail || coalesce((select jsonb_agg(m) from (values (sbs_tell(v_by, r, 'lapsed')), (sbs_tell(v_to, r, 'lapsed') || jsonb_build_object('mine', true))) t (m) where m is not null), '[]'::jsonb);
  end loop;
  return v_mail;
end $$;

create or replace function sbs_called_off(p_by text, p_sitter text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from requests r
  where r.status = 'canceled' and r.decided_at is not null and r.day is not null and r.canceled_by = p_by
    and case when p_sitter is null then r.from_id = p_by else r.sitter_id = p_sitter and r.to_id = p_by end
    and not exists (select 1 from blocks b where (b.account_id, b.other_id) in ((r.from_id, r.to_id), (r.to_id, r.from_id)))
$$;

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
  if p ->> 'status' = 'suspended' then
    v_mail := sbs_call_off(v_id, array(select id from requests where v_id in (from_id, to_id)));
    -- The site did it, not that parent.
    update requests set canceled_by = null where v_id in (from_id, to_id) and canceled_at = now();
    update requests set state_by = null where id in (select coalesce(series, id) from requests where v_id in (from_id, to_id) and canceled_at = now());
    v_mail := (select coalesce(jsonb_agg(x || '{"kind": "site_canceled"}'), '[]'::jsonb) from jsonb_array_elements(v_mail) x);
  end if;
  return jsonb_build_object('ok', true, '_mail', v_mail);
end $$;

create or replace function sbs_admin_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r reports;
  v_about text;
  v_with text := sbs_key(p ->> 'with');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from reports where id = sbs_key(p ->> 'id');
  if not found then return sbs_no('not_found'); end if;
  v_about := coalesce((select account_id from sitters where id = r.sitter_id), r.account_id,
    (select case when q.from_id = r.reporter_id then q.to_id else q.from_id end from requests q where q.id = r.request_id));
  if v_about is not distinct from r.reporter_id then v_about := null; end if;
  -- One conversation is shown at a time, and only what is shown is read.
  if v_with is distinct from r.reporter_id and v_with is distinct from v_about then v_with := null; end if;
  update site_messages set read_at = now() where account_id = v_with and not by_site and read_at is null;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'report', jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at, 'closed_at', r.closed_at,
    'open', r.status = 'open', 'sent_from', r.sent_from, 'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
    'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id),
    'parties', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(x.id), 'as', x.side, 'open', sbs_active(x.id), 'unread', exists (select 1 from site_messages m where m.account_id = x.id and not m.by_site and m.read_at is null),
        'messages', case when x.id = v_with then sbs_site_thread(x.id, true) end) order by x.n), '[]'::jsonb)
      from (values (r.reporter_id, 'reporter', 1), (v_about, 'about', 2)) x(id, side, n) where exists (select 1 from accounts a where a.id = x.id))));
end $$;

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    -- How many more invitations they may send today.
    'left', greatest(0, case when sbs_newcomer(p_me) then 10 else 100 end - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', case when i.approved then '' else i.email end,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    -- Everyone they know, however it came about: said, invited, invited by, or a sit. Invitations does not list them.
    'known', case when p ->> 'only' is distinct from 'invited' then (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'second', sbs_second(p_me, a.id),
        'how', case when exists (select 1 from invitations i where i.inviter_id = p_me and i.account_id = a.id and not i.by_admin) then 'invited'
          when exists (select 1 from invitations i where i.inviter_id = a.id and i.account_id = p_me and not i.by_admin) then 'invited_by' else '' end,
        'tie', sbs_tie(p_me, a.id), 'common', coalesce(o.n, 0)) || sbs_why(p_me, a.id) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
      from accounts a left join sbs_common(p_me) o on o.id = a.id where a.status = 'active' and not sbs_blocked(p_me, a.id) and sbs_knows(p_me, a.id)
        and a.id in (select other_id from connections where account_id = p_me union select sbs_circle(p_me))) end);
end $$;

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
  return jsonb_build_object('ok', true, 'people', v_people, 'more', v_more,
    'says', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id)) || sbs_why(p_me, x.id) order by x.at desc, x.id), '[]'::jsonb)
      from (select * from sbs_says(p_me) order by at desc, id limit 100) x)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_admin_booking_row(r requests) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'hirer', sbs_person(r.from_id), 'parent', sbs_person(r.to_id), 'day', r.day,
    'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'over', sbs_over(r))
$$;

create or replace function sbs_card(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'pronouns', s.pronouns, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training),
    'training_on', s.training_on, 'training_other', s.training_other,
    'helps', to_jsonb(s.helps), 'skills', s.skills, 'needs_ride', s.needs_ride, 'paused', s.paused, 'hidden', s.hidden,
    'mine', s.account_id = p_me, 'about', s.about, 'parent_is', s.parent_is, 'draft', s.draft,
    'parent', sbs_person(p_me, s.account_id), 'second', sbs_second(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id), 'tie', sbs_tie(p_me, s.account_id),
    'hired_at', sbs_hired_at(p_me, s),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
$$;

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
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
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
  -- A link in an email works for 60 days after it. An address that stopped is kept.
  delete from mail_addresses where stopped_at is null and sent_at < p_now - interval '60 days';
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'add_school', 'add_partner');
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

create or replace function sbs_sitter_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_token text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id') and account_id = p_me and not draft;
  if not found then return sbs_no('not_found'); end if;
  insert into sitter_links (sitter_id, token) values (s.id, split_part(sbs_id('link'), '_', 2)) on conflict do nothing;
  select token into v_token from sitter_links where sitter_id = s.id;
  return jsonb_build_object('ok', true, 'token', v_token);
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
  v_from := coalesce(sbs_date(p ->> 'from'), v_to - 89);
  -- At most two years, and never an end before a start.
  if v_from > v_to or v_from < v_to - 730 then v_from := greatest(v_to - 730, least(v_from, v_to - 6)); end if;
  v_end := (v_to + 1)::timestamp at time zone v_zone;
  v_step := case when v_to - v_from <= 31 then interval '1 day' else interval '1 week' end;
  select jsonb_agg(jsonb_build_object('day', w.d1,
      'parents', (select count(*) from accounts where welcomed_at >= w.a and welcomed_at < w.b),
      'sitters', (select count(*) from sitters where not draft and created_at >= w.a and created_at < w.b),
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day >= w.d1 and r.day < w.d2 and sbs_over(r)),
      'canceled', (select count(*) from requests r where r.status = 'canceled' and r.decided_at is not null and r.day is not null and r.canceled_at >= w.a and r.canceled_at < w.b)) order by w.d1 desc) into v_points
  from (select x.d1, x.d2, x.d1::timestamp at time zone v_zone as a, x.d2::timestamp at time zone v_zone as b
    from (select greatest(g.at::date, v_from) as d1, least((g.at + v_step)::date, v_to + 1) as d2
      from generate_series(case when v_step = interval '1 day' then v_from::timestamp else date_trunc('week', v_from::timestamp) end, v_to::timestamp, v_step) g(at)) x) w;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'from', v_from, 'to', v_to, 'points', v_points,
    'totals', jsonb_build_object(
      'parents', (select count(*) from accounts where welcomed_at < v_end),
      'sitters', (select count(*) from sitters where not draft and created_at < v_end),
      'done', (select count(*) from requests r where r.status = 'accepted' and r.day <= v_to and sbs_over(r)),
      'canceled', (select count(*) from requests r where r.status = 'canceled' and r.decided_at is not null and r.day is not null and r.canceled_at < v_end)),
    -- The schools and groups with the most families, and the parents with the most bookings that happened in these dates.
    'schools', (select coalesce(jsonb_agg(to_jsonb(x) order by x.families desc, x.name), '[]'::jsonb) from (
      select s.id, s.name, count(*) as families, (select count(*) from sitters t join account_schools y on y.account_id = t.account_id where y.school_id = s.id and not t.draft) as sitters
      from schools s join account_schools m on m.school_id = s.id group by s.id, s.name order by count(*) desc, s.name limit 8) x),
    'parents', (select coalesce(jsonb_agg(to_jsonb(x) order by x.hired + x.sat desc, x.name), '[]'::jsonb) from (
      select a.id, a.name, c.hired, c.sat from accounts a, lateral (select count(*) filter (where r.from_id = a.id) as hired, count(*) filter (where r.to_id = a.id) as sat
        from requests r where a.id in (r.from_id, r.to_id) and r.status = 'accepted' and r.day between v_from and v_to and sbs_over(r)) c
      where c.hired + c.sat > 0 order by c.hired + c.sat desc, a.name limit 8) x));
end $$;

create or replace function sbs_admin_person(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
        or r.request_id in (select id from requests where a.id in (from_id, to_id)))));
end $$;

create or replace function sbs_admin_booking(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and day is not null;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'booking', sbs_admin_booking_row(r) || jsonb_build_object('rate', r.rate, 'kids', r.kids, 'who', r.who, 'area', r.area,
    'stranger', r.stranger, 'with_adult', r.with_adult, 'parent_home', r.parent_home,
    'change', case when r.change is not null then jsonb_build_object('by', (select name from accounts where id = r.change ->> 'by'), 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series and x.id <> r.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'reason', left(x.reason, 240), 'open', x.status = 'open') order by x.created_at desc), '[]'::jsonb) from reports x where x.request_id = r.id),
    -- What happened to it, the latest first. A parent is named, and what the site did is said as the site's.
    'activity', (select coalesce(jsonb_agg(jsonb_build_object('what', x.what, 'at', x.at, 'by', x.by) order by x.at desc, x.n desc), '[]'::jsonb) from (
      select 'asked' as what, r.created_at as at, (select name from accounts where id = r.from_id) as by, 1 as n
      union all select case when r.status = 'declined' then 'declined' else 'accepted' end, r.decided_at, (select name from accounts where id = r.to_id), 2 where r.decided_at is not null
      union all select 'canceled', r.canceled_at, (select name from accounts where id = r.canceled_by and id in (r.from_id, r.to_id)), 3
        where r.status = 'canceled' and r.canceled_at is not null and not exists (select 1 from audit_log l where l.action = 'admin_cancel_booking' and l.detail ->> 'booking' = r.id)
      -- A new date or time, by the parent who asked for it.
      union all select 'moved', l.created_at, (select name from accounts where id = l.actor_id and id in (r.from_id, r.to_id)), 4 from audit_log l where l.detail ->> 'booking' = r.id and l.action = 'move_booking'
      union all select l.action, l.created_at, null, 4 from audit_log l where l.detail ->> 'booking' = r.id and l.action in ('admin_cancel_booking', 'admin_move_booking')) x)));
end $$;

create or replace function sbs_admin_sitter_row(s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'at', s.created_at, 'parent', sbs_person(s.account_id),
    'state', case when s.draft then 'draft' when s.hidden then 'hidden' when s.paused then 'paused' when s.class_year < sbs_school_year() then 'graduated' else 'shown' end)
$$;

create or replace function sbs_admin_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id');
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'sitter', sbs_admin_sitter_row(s) || jsonb_build_object('hidden', s.hidden, 'about', s.about, 'visible_to', s.visible_to,
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and sbs_over(q)),
    'schools', (select coalesce(jsonb_agg(x.name order by x.name), '[]'::jsonb) from account_schools m join schools x on x.id = m.school_id where m.account_id = s.account_id),
    'bookings', (select coalesce(jsonb_agg(sbs_admin_booking_row(r) order by r.day desc, r.id), '[]'::jsonb)
      from (select id from requests where sitter_id = s.id and day is not null order by day desc limit 50) x join requests r on r.id = x.id),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', left(r.reason, 240), 'at', r.created_at, 'open', r.status = 'open') order by r.created_at desc), '[]'::jsonb)
      from reports r where r.sitter_id = s.id or r.request_id in (select id from requests where sitter_id = s.id))));
end $$;

create or replace function sbs_may_refer(p_me text, p_sitter text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  -- One the sitter's parent removed is not written again.
  select not exists (select 1 from audit_log where action = 'drop_referral' and detail ->> 'sitter' = p_sitter and detail ->> 'author' = p_me) and (not sbs_newcomer(p_me) or exists (select 1 from sitters s where s.id = p_sitter and sbs_trusts(s.account_id, p_me)) or exists (select 1 from referral_asks where sitter_id = p_sitter and account_id = p_me)
    or exists (select 1 from requests where sitter_id = p_sitter and from_id = p_me and status = 'accepted' and day <= sbs_today()))
$$;

create or replace function sbs_recommend(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_rel text := p ->> 'relation';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  if not sbs_may_refer(p_me, s.id) then return sbs_no(case when sbs_newcomer(p_me) then 'newcomer' else 'not_found' end); end if;
  if v_rel is null or v_rel not in ('hired', 'friend', 'neighbor', 'coach', 'other') then return sbs_no('relation'); end if;
  if sbs_reach(sbs_txt(p, 'note', 300)) then return sbs_no('reach'); end if;
  insert into recommendations (sitter_id, author_id, relation, note)
  values (s.id, p_me, v_rel, sbs_txt(p, 'note', 300))
  on conflict (sitter_id, author_id) do update set relation = excluded.relation, note = excluded.note;
  return jsonb_build_object('ok', true);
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
  -- A report about the student keeps who it was about.
  update reports set admin_note = btrim(admin_note || ' About ' || (select first_name from sitters where id = v_id) || ', whose page was removed.') where status = 'open' and sitter_id = v_id;
  delete from sitters where id = v_id;
  return jsonb_build_object('ok', true, '_mail', v_mail);
end $$;

create or replace function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
  v_comes boolean;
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
    if not exists (select 1 from requests q where q.status = 'sent' and (q.id = r.id or q.series = r.series) and not sbs_over(q)
      and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id)) then return sbs_no('taken'); end if;
  end if;
  v_comes := v_accept and r.stranger and (sbs_bool(p, 'with_adult') or exists (select 1 from sitters s where s.id = r.sitter_id and s.level = 'with_adult'));
  if v_accept and r.stranger and not v_comes and jsonb_typeof(p -> 'with_adult') is distinct from 'boolean' and not sbs_knows(p_me, r.from_id) then return sbs_no('going'); end if;
  -- A family they have come to know was not asked about, so nothing is said of who comes.
  update requests q set decided_at = now(), with_adult = case when v_accept then v_comes else q.with_adult end,
    stranger = q.stranger and not (v_accept and not v_comes and jsonb_typeof(p -> 'with_adult') is distinct from 'boolean'), to_by = p ->> '_by',
    status = case when v_accept and not sbs_over(q) and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id) then 'accepted' else 'declined' end
  where q.status = 'sent' and (q.id = r.id or q.series = r.series);
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    select * into r from requests q where q.status = 'accepted' and (q.id = r.id or q.series = r.series) and not sbs_over(q) order by q.id <> r.id, q.day limit 1;
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'id', r.id, '_mail', sbs_tell(p_me, r, case when v_accept then 'accepted' else 'declined' end) || jsonb_build_object('stranger', r.stranger, 'with_adult', r.with_adult));
end $$;

create or replace function sbs_askable(p_me text, p_sitter text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.name <> '' and not sbs_blocked(p_me, a.id) and (sbs_knows(p_me, a.id)
    or exists (select 1 from requests q where q.sitter_id = p_sitter and q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today()))
    -- Not one whose referral was removed.
    and not exists (select 1 from audit_log where action = 'drop_referral' and detail ->> 'sitter' = p_sitter and detail ->> 'author' = a.id)
$$;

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
    insert into audit_log (actor_id, action, detail) values (case when p_me = r.from_id then r.to_id else r.from_id end, 'move_booking', jsonb_build_object('booking', r.id));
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
  -- With no connection yet, whether they are free is not told to the one asking.
  if r.from_id = p_me and not (r.stranger and r.status = 'sent') and not sbs_fits(s, v_day, v_start, v_end, r.id) then return sbs_no('not_free'); end if;
  if not (r.stranger and r.status = 'sent') and sbs_taken(r.sitter_id, v_day, v_start, v_end, r.id) then return sbs_no('taken'); end if;
  if r.status = 'sent' then
    update requests set day = v_day, start_time = v_start, end_time = v_end where id = r.id and status = 'sent' returning * into r;
    if not found then return sbs_no('not_found'); end if;
    insert into audit_log (actor_id, action, detail) values (p_me, 'move_booking', jsonb_build_object('booking', r.id));
  else
    update requests set change = jsonb_build_object('by', p_me, 'day', v_day, 'start', to_char(v_start, 'HH24:MI'), 'end', to_char(v_end, 'HH24:MI'), 'until', sbs_answer_by(r, v_day, v_start)) where id = r.id and status = 'accepted';
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'asked', r.status = 'accepted', '_mail', sbs_tell(p_me, r, case when r.status = 'accepted' then 'change' else 'changed' end));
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
    'id', r.id, 'sitter', sbs_called(p_me, r), 'stranger', r.stranger, 'with_adult', r.with_adult,
    -- For the parent answering: whether the hours are usual, and what there is to know of who asks.
    'usual', case when r.to_id = p_me and r.status = 'sent' then (select sbs_fits(s, r.day, r.start_time, r.end_time, r.id) from sitters s where s.id = r.sitter_id) end,
    'about', case when r.to_id = p_me then (select jsonb_build_object('since', a.created_at,
        'canceled', sbs_called_off(a.id, null),
        'hired', (select count(*) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'schools', (select coalesce(jsonb_agg(h.name order by h.name), '[]'::jsonb) from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id where m.account_id = p_me and t.account_id = a.id))
      from accounts a where a.id = r.from_id) end, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_other(p_me, r), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me and sbs_called(p_me, r) = r.sitter_name),
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again,
    -- Whether the parent who hired could still write a referral.
    'review', case when r.from_id = p_me then (select jsonb_build_object('relation', x.relation, 'note', x.note) from recommendations x where x.sitter_id = r.sitter_id and x.author_id = p_me) end,
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)),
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

create or replace function sbs_admin_close_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- One closed by mistake can be opened again. What was noted is added to and never lost: it may say who has left.
  if sbs_bool(p, 'reopen') then
    update reports set status = 'open', closed_at = null where id = v_id and status = 'closed';
  else
    update reports set status = 'closed', closed_at = now(), admin_note = btrim(admin_note || ' ' || sbs_txt(p, 'note', 1000)) where id = v_id and status = 'open';
  end if;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, case when sbs_bool(p, 'reopen') then 'admin_reopen_report' else 'admin_close_report' end, jsonb_build_object('report', v_id));
  return jsonb_build_object('ok', true);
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
    -- They are new and wrote, and this parent has neither confirmed them, nor turned them away, nor accepted a booking of theirs.
    'unconfirmed', sbs_newcomer(v_other) and not sbs_trusts(p_me, v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me and status in ('sent', 'chat'))
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null)
      and not sbs_turned_away(p_me, v_other)
      and not exists (select 1 from requests q where q.from_id = v_other and q.to_id = p_me and q.status = 'accepted'),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r), 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'series', r.series, 'at', r.created_at, 'state_at', r.state_at, 'over', sbs_over(r), 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from (select * from requests where id = any (v_ids) and day is not null order by created_at desc, day limit 100) x join requests r on r.id = x.id left join sitters s on s.id = r.sitter_id),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, case when r.sitter_name = '' then '' else sbs_called(p_me, r) end as sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where r.id = any (v_ids) order by m.created_at desc limit 500) m)));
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
      || jsonb_build_object('unanswered', case when g.decided_at is null then case when g.from_id = p_me then 'theirs' else 'yours' end end, 'repeats', false, 'more', (select count(*) - 1 from gone n where coalesce(n.series, n.id) = coalesce(g.series, g.id))) as m
    from gone g order by coalesce(g.series, g.id), g.day) x;
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = any (v_heads);
  -- Nor can a sit that is over be moved to a new date.
  update requests set change = null where id = any (p_ids) and change is not null;
  return v_mail;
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
  update requests q set status = 'canceled', change = null, canceled_at = now(), canceled_by = p_me
  where q.id = r.id or (q.series = r.series and q.status in ('sent', 'accepted') and not sbs_over(q) and (r.status = 'sent' or sbs_bool(p, 'all')));
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, 'canceled') || jsonb_build_object('unanswered', case when r.decided_at is null then case when r.from_id = p_me then 'theirs' else 'yours' end end));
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
  update requests set status = 'canceled', change = null, canceled_at = now(), canceled_by = null where id = r.id;
  -- Neither parent did it, so it is news to both.
  update requests set last_at = now(), state_at = now(), state_by = p_me where id = coalesce(r.series, r.id);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_cancel_booking', jsonb_build_object('booking', r.id));
  return jsonb_build_object('ok', true, '_mail', sbs_admin_tell(r, 'site_canceled', jsonb_build_object('unanswered', r.decided_at is null)));
end $$;

create or replace function sbs_digest(p_since timestamptz) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'new', jsonb_build_object(
      'members', (select count(*) from accounts where status = 'active' and welcomed_at > p_since),
      'sitters', (select count(*) from sitters where not draft and created_at > p_since),
      'schools', (select count(*) from schools where added_by is not null and created_at > p_since),
      'requests', (select count(*) from requests where day is not null and created_at > p_since),
      'booked', (select count(*) from requests where status = 'accepted' and decided_at > p_since),
      'reports', (select count(*) from reports where created_at > p_since)),
    'open', jsonb_build_object(
      'reports', (select count(*) from reports where status = 'open')),
    -- The newest members, with a school of theirs.
    'who', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'school', x.school) order by x.welcomed_at desc), '[]'::jsonb) from (
      select a.name, a.welcomed_at, (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = a.id) as school
      from accounts a where a.status = 'active' and a.name <> '' and a.welcomed_at > p_since order by a.welcomed_at desc limit 10) x))
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'mail_off', a.mail_off, 'digest', a.digest, 'initial_only', a.initial_only,
    'role', a.role, 'kids', sbs_kids_out(a.kids),
    -- A new school year has begun since a kid's grade was last looked at.
    'new_year', exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year()), 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'newcomer', a.newcomer,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by sbs_named(p_id, o.id), o.id), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and not sbs_turned_away((select t.account_id from sitters t where t.id = v.sitter_id), a.id) order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and (sbs_trusts(s.account_id, p_me)
        -- One degree away, for a page they may find.
        or (sbs_lists(p_me, s) and sbs_mutual(s.account_id, p_me) > 0)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and not sbs_turned_away(s.account_id, p_me))
        -- Their parent asked for a referral.
        or exists (select 1 from referral_asks r where r.sitter_id = s.id and r.account_id = p_me and r.declined_at is null)
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and (q.status = 'accepted' or (q.status = 'sent' and not q.stranger)))))
$$;

create or replace function sbs_came(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id
    where v.email = e and not sbs_turned_away(s.account_id, v.account_id) and v.created_at > now() - interval '7 days' and sbs_active(s.account_id))
$$;

create or replace function sbs_lists(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id <> p_me and not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
    and not sbs_turned_away(s.account_id, p_me)
    and (s.visible_to = 'everyone' or (s.visible_to = 'school' and exists (
      select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
      where mine.account_id = p_me and theirs.account_id = s.account_id)))
$$;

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
  -- One line for all the parents who joined lately with a kid in the grade of one of the member's.
  union all select 'grades', max(a.welcomed_at), null, null from accounts a
    where a.id in (select c.id from sbs_classes(p_me) c) and a.welcomed_at > now() - interval '30 days' and not sbs_knows(p_me, a.id) and a.id not in (select y.id from sbs_says(p_me) y) and a.id not in (select j.id from joined j)
    having count(*) > 0
  -- A new school year has begun since a kid's grade was last looked at.
  union all select 'year', make_date(sbs_school_year() - 1, 7, 1)::timestamptz, null, null from accounts a
    where a.id = p_me and exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year())
$$;

create or replace function sbs_message_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_to text := sbs_key(p ->> 'account_id');
  v_id text;
  v_stranger boolean := false;
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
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
  if sbs_turned_away(v_to, p_me) then return sbs_no('not_found'); end if;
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
  perform sbs_in_turn(p_me);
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

create or replace function sbs_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_reason text := sbs_txt(p, 'reason', 1000);
  v_request text;
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if v_reason = '' then return sbs_no('reason'); end if;
  if (select count(*) from reports where reporter_id = p_me and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  -- A request can be named only by one of its two parents.
  select id into v_request from requests where id = sbs_key(p ->> 'request_id') and p_me in (from_id, to_id);
  insert into reports (reporter_id, account_id, sitter_id, request_id, reason, sent_from)
  -- Whose student it is about is kept, should the page go.
  values (p_me, coalesce((select id from accounts where id = sbs_key(p ->> 'account_id')), (select account_id from sitters where id = sbs_key(p ->> 'sitter_id'))),
    (select id from sitters where id = sbs_key(p ->> 'sitter_id')), v_request, v_reason, case when p ->> 'from' ~ '^/[A-Za-z0-9/_-]{0,119}$' then p ->> 'from' else '' end)
  returning id into v_id;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'report', 'admins', true, 'id', v_id,
    'from', (select name from accounts where id = p_me), 'from_id', p_me,
    'about', (select jsonb_build_object('id', id, 'name', name) from accounts where id = sbs_key(p ->> 'account_id')),
    'student', (select jsonb_build_object('id', s.id, 'name', s.first_name,
      'parent', (select jsonb_build_object('id', a.id, 'name', a.name) from accounts a where a.id = s.account_id)) from sitters s where s.id = sbs_key(p ->> 'sitter_id')),
    'booking', sbs_booking_facts(v_request)));
end $$;

create or replace function sbs_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if v_other = p_me then return sbs_no('self'); end if;
  if not coalesce(sbs_active(v_other), false) or sbs_blocked(p_me, v_other) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'on') then
    if (select count(*) from connections where account_id = p_me and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 30 else 100 end) then return sbs_no('slow_down'); end if;
    perform sbs_say_known(p_me, v_other);
  else
    delete from connections where account_id = p_me and other_id = v_other;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me));
end $$;

create or replace function sbs_find_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := sbs_name_key(sbs_line(p, 'name', 80));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if v_key is null then return sbs_no('full_name'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'find' and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 20 else 50 end) then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'find');
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id),
      'common', coalesce((select o.n from sbs_common(p_me) o where o.id = x.id), 0)) || sbs_why(p_me, x.id) order by x.id), '[]'::jsonb)
    from (select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.welcomed_at is not null and not sbs_blocked(p_me, a.id) and sbs_full_name(p_me, a.id)
        and (sbs_name_key(a.name) = v_key or exists (select 1 from partners t where t.account_id = a.id and t.agreed_at is not null and sbs_name_key(t.name) = v_key)) order by a.id limit 10) x));
end $$;

create or replace function sbs_support_send(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_body text := sbs_txt(p, 'body', 2000);
  v_told boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if not exists (select 1 from site_messages where account_id = p_me) then return sbs_no('not_found'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  if (select count(*) from site_messages where account_id = p_me and not by_site and created_at > now() - interval '1 day') >= 30 then return sbs_no('slow_down'); end if;
  select exists (select 1 from site_messages where account_id = p_me and not by_site and read_at is null) into v_told;
  insert into site_messages (account_id, by_site, signed, body) values (p_me, false, coalesce((select name from partners where account_id = p_me and email = p ->> '_by'), ''), v_body);
  return jsonb_build_object('ok', true, '_mail', case when not v_told then jsonb_build_object('kind', 'site_answer', 'admins', true, 'from', (select name from accounts where id = p_me), 'from_id', p_me) end);
end $$;

create or replace function sbs_invite(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_me accounts;
  v_there text;
begin
  perform sbs_in_turn(p_me);
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email or exists (select 1 from partners where account_id = p_me and email = v_email) then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= (case when v_me.newcomer then 10 else 100 end) then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null)) and id <> p_me;
  if found then
    -- Whoever asks after someone who blocked them is answered as for an address nobody here has.
    if exists (select 1 from blocks where account_id = v_there and other_id = p_me) then
      insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name) on conflict do nothing;
      return jsonb_build_object('ok', true) || case when found then '{}'::jsonb else '{"again": true}' end;
    end if;
    perform sbs_say_known(p_me, v_there);
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there));
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name));
end $$;

create or replace function sbs_school_refused(p_me text, p_school text) returns text language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform sbs_in_turn(p_me);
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
  perform sbs_in_turn(p_me);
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

create or replace function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_key text := md5(e);
begin
  if not sbs_email_ok(e) then return false; end if;
  perform sbs_in_turn(e);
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

create or replace function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
  s schools;
  v_new timestamptz;
  v_no text;
  v_had bigint := (select count(*) from account_schools where account_id = p_me);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_school' and created_at > now() - interval '1 day') >= 5 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= (case when sbs_newcomer(p_me) then 5 else 8 end) then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  if sbs_reach(v_name) then return sbs_no('school'); end if;
  v_new := now();
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'), case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end);
  -- One that is here already counts as taking it from the list does.
  if exists (select 1 from schools where id = v_id and created_at < v_new) then
    v_no := sbs_school_refused(p_me, v_id);
    if v_no is not null then return sbs_no(v_no); end if;
  end if;
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind), 'schools', sbs_own_schools(p_me),
    '_mail', (select coalesce(jsonb_agg(x), '[]'::jsonb) from unnest(array[sbs_claims_mail(p_me, v_had), case when s.added_by = p_me and s.created_at >= v_new then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'from_id', p_me, 'school', s.name, 'what', s.kind, 'city', s.city, 'state', s.state, 'zip', s.zip) end]) x where x is not null));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  h jsonb;
  v_new boolean := exists (select 1 from accounts where id = p_me and newcomer and welcomed_at is null);
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  if sbs_sites_name(v_name) then return sbs_no('site_name'); end if;
  -- The name and the phone number are of whoever is signed in. The rest is the family's.
  if v_second then
    update partners set name = v_name, phone = sbs_line(p, 'phone', 30) where account_id = p_me and email = p ->> '_by';
  end if;
  update accounts set name = case when v_second then name else v_name end, phone = case when v_second then phone else sbs_line(p, 'phone', 30) end,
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
      where v.account_id = p_me and not sbs_turned_away(a.id, p_me) order by a.id, v.created_at desc) x;
    update link_visits set told_at = now() where account_id = p_me;
    v_mail := v_one;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me_as(p_me, p ->> '_by'), '_mail', v_mail);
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
  return jsonb_build_object('ok', true, 'hours', v_hours,
    'unread', sbs_new(p_me),
    'sitters', (
    select coalesce(jsonb_agg(sbs_shown(p_me, x) || jsonb_build_object(
        'away', sbs_away(x, p_me, v_lat, v_lng),
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours)) order by sbs_sees(p_me, x) desc, case when sbs_sees(p_me, x) then x.first_name end, x.id), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and (sbs_sees(p_me, s) or (sbs_lists(p_me, s) and not sbs_bool(p, 'saved'))) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and ((sbs_knows(p_me, s.account_id) and sbs_sees(p_me, s))
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and not sbs_turned_away(s.account_id, p_me))
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        -- Of a student held back, whether they are free is for their parent to say.
        and (v_day is null or case when sbs_sees(p_me, s) then sbs_fits(s, v_day, v_start, v_end) else v_hours is null or v_hours <= s.max_hours end)
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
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
  perform sbs_in_turn(p_me);
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found then return sbs_no('not_found'); end if;
  v_stranger := not sbs_sees(p_me, s);
  if v_stranger and not sbs_lists(p_me, s) then return sbs_no('not_found'); end if;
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
      case when v_address <> '' then v_address else me.address end,
      -- The sitter's parent sees the town before they answer, whichever address it is.
      case when v_address <> '' then sbs_line(p, 'area', 80) else left(coalesce(concat_ws(', ', nullif(me.home ->> 'city', ''), nullif(btrim(concat_ws(' ', me.home ->> 'state', me.home ->> 'zip')), '')), ''), 80) end, v_stranger, v_stranger and s.level = 'with_adult')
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
  v_mail := sbs_call_off(p_me, array(select q.id from requests q where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id)));
  return jsonb_build_object('ok', true, 'me', sbs_me_as(p_me, p ->> '_by'), 'new_link', v_link, '_mail', v_mail);
end $$;

create or replace function sbs_confirm(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_mail jsonb := '[]';
  v_ids text[];
  v_link boolean := false;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if not sbs_active(v_id) or not (exists (select 1 from requests where to_id = p_me and from_id = v_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_id)) then
    return sbs_no('not_found');
  end if;
  if sbs_bool(p, 'yes') then
    delete from turned_away where account_id = p_me and other_id = v_id;
    update link_visits v set confirmed_at = now() from sitters s where s.id = v.sitter_id and s.account_id = p_me and v.account_id = v_id;
    perform sbs_say_known(p_me, v_id);
  else
    insert into turned_away (account_id, other_id) values (p_me, v_id) on conflict do nothing;
  v_link := sbs_end_links(p_me, v_id);
    v_ids := array(select id from requests where from_id = v_id and to_id = p_me and status = 'sent');
    update requests set status = 'declined', decided_at = now(), last_at = now(), state_at = now(), state_by = p_me, to_seen_at = now()
    where (from_id = v_id and to_id = p_me and status in ('sent', 'chat')) or (from_id = p_me and to_id = v_id and status = 'chat');
    select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail from (select distinct on (coalesce(q.series, q.id)) sbs_tell(p_me, q::requests, 'declined') as m from requests q
      where q.id = any (v_ids) order by coalesce(q.series, q.id), q.day) x where x.m is not null;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'new_link', v_link, '_mail', v_mail);
end $$;

create or replace function sbs_remove_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text;
  v_joined timestamptz;
  v_link boolean := false;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from partners where account_id = p_me and (sbs_owner(p_me, p) or email = p ->> '_by') returning email, agreed_at into v_email, v_joined;
  if not found then return sbs_no('not_found'); end if;
  -- One who was in may have the link of each student, so Share makes new ones.
  if v_joined is not null then
    delete from sitter_links where sitter_id in (select id from sitters where account_id = p_me);
    v_link := found;
  end if;
  update requests set from_by = null where from_by = v_email;
  update requests set to_by = null where to_by = v_email;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), 'new_link', v_link, '_gone', case when not sbs_expected(v_email) then jsonb_build_array(v_email) end);
end $$;

create or replace function sbs_save_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_no text;
  v_had bigint := (select count(*) from account_schools where account_id = p_me);
begin
  -- Before the row, as everything else that waits its turn does.
  perform sbs_in_turn(p_me);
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

create or replace function sbs_place(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_where text := lower(sbs_line(p, 'where', 200));
  a accounts;
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_where = '' then return sbs_no('address'); end if;
  if v_where in (lower(a.address), lower(sbs_home_line(a.home, false))) and a.lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.lat, 'lng', a.lng, 'zip', a.zip);
  end if;
  if v_where = lower(a.place) and a.place_lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.place_lat, 'lng', a.place_lng, 'zip', a.place_zip);
  end if;
  perform sbs_in_turn(p_me);
  select * into a from accounts where id = p_me;
  if a.lookups_day = current_date and a.lookups >= 30 then return sbs_no('slow_down'); end if;
  update accounts set lookups = case when lookups_day = current_date then lookups + 1 else 1 end, lookups_day = current_date
  where id = p_me;
  -- Their home comes along so that an address with no state is taken as one nearby.
  return jsonb_build_object('ok', true, 'lookup', true, 'lat', round(a.lat::numeric, 2), 'lng', round(a.lng::numeric, 2));
end $$;

create or replace function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
begin
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if p ->> 'role' is null or p ->> 'role' not in ('sitter', 'family') then return sbs_no('role'); end if;
  perform sbs_in_turn('join');
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  if not exists (select 1 from accounts where email = e) then
    insert into join_requests (email, role) values (e, p ->> 'role') on conflict (email) do update set created_at = now(), role = excluded.role;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_add_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p ->> 'email', '')));
  v_name text := sbs_line(p, 'name', 80);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  perform sbs_in_turn(p_me);
  if not sbs_owner(p_me, p) then return sbs_no('owner'); end if;
  if v_name = '' then return sbs_no('fields'); end if;
  if sbs_sites_name(v_name) then return sbs_no('site_name'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_partner' and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 2 else 5 end) then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_partner');
  -- Counted first, so that nobody asks after one address after another.
  if exists (select 1 from accounts where email = e) or exists (select 1 from partners where email = e and account_id <> p_me) then return sbs_no('has_account'); end if;
  delete from partners where account_id = p_me;
  insert into partners (email, account_id, name) values (e, p_me, v_name);
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', jsonb_build_object('kind', 'partner', 'to', e, 'from', (select name from accounts where id = p_me)));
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
  perform sbs_in_turn(p_me);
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
    -- Before the invitation, which would say that they know them.
    if exists (select 1 from audit_log l join accounts a on a.id = l.detail ->> 'author' left join partners x on x.account_id = a.id and x.agreed_at is not null
      where l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id and v_email in (a.email, x.email)) then return sbs_no('dropped'); end if;
    v_got := sbs_invite(p_me, p);
    if not (v_got ->> 'ok')::boolean then return v_got; end if;
    select * into v_to from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null));
    -- Nothing is sent to a family that blocked them, and nothing says so.
    if v_to.id is not null and sbs_blocked(p_me, v_to.id) then return jsonb_build_object('ok', true); end if;
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'ask_referral');
  -- A family is asked once, whichever of its two addresses was given.
  insert into referral_asks (sitter_id, email, account_id) select s.id, v_email, v_to.id
  where not exists (select 1 from referral_asks where sitter_id = s.id and account_id = v_to.id) on conflict do nothing;
  v_again := not found;
  return jsonb_build_object('ok', true, '_mail', case when not v_again then
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'pronouns', s.pronouns, 'parent_is', s.parent_is, 'id', s.id, 'joins', v_to.id is null) end);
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
    return jsonb_build_object('ok', true, 'me', sbs_me_as(x.account_id, e));
  end if;
  select * into v from accounts where email = e;
  if not found then
    if not coalesce(p_admin, false) and not sbs_invited(e) and not sbs_came(e) and not sbs_applied(e) then return sbs_no('not_invited'); end if;
    insert into accounts (email, name, newcomer)
    values (e, coalesce((select name from invitations where email = e and name <> '' and not sbs_sites_name(name) order by created_at limit 1), ''),
      not coalesce(p_admin, false) and not exists (select 1 from invitations i join accounts a on a.id = i.inviter_id where i.email = e and a.status = 'active' and not a.newcomer))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    -- What they wrote on the Join page starts their profile.
    delete from join_requests where email = e returning * into j;
    if found then
      update accounts set role = j.role where id = v.id;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me_as(v.id, v.email));
end $$;

create or replace function sbs_brief(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'limited', true, 'mine', false, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training), 'helps', to_jsonb(s.helps),
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and sbs_over(q)),
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status = 'sent' and not sbs_over(q) order by q.created_at desc limit 1),
    -- Nothing here may differ by what the reader has said about a parent they can name.
    'tie', jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null, 'mutual', 0), 'hired_at', sbs_hired_at(p_me, s))
$$;

create or replace function sbs_open_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sbs_linked(p ->> 'token');
  if not found or sbs_turned_away(s.account_id, p_me) then return sbs_no('link'); end if;
  if s.account_id <> p_me then
    -- Someone already waiting, who has opened this sitter's link for the first time.
    select jsonb_build_object('kind', 'joined', 'to', o.email, 'from', me.name, 'sitter', s.first_name) into v_mail from accounts me, accounts o
    where not exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and told_at is not null) and me.id = p_me and me.newcomer and me.welcomed_at is not null and o.id = s.account_id and not sbs_blocked(p_me, o.id);
    insert into link_visits (sitter_id, email, account_id, told_at) select s.id, email, id, case when v_mail is not null then now() end from accounts where id = p_me
    on conflict (sitter_id, email) do update set account_id = excluded.account_id,
      -- By a link made since, it is a new visit.
      created_at = case when link_visits.created_at < (select l.created_at from sitter_links l where l.sitter_id = s.id) then now() else link_visits.created_at end, told_at = coalesce(link_visits.told_at, excluded.told_at);
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, '_mail', v_mail);
end $$;

create or replace function sbs_admin_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'schools', sbs_admin_school_list(),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'status', a.status, 'at', a.created_at, 'second', (select jsonb_build_object('name', x.name, 'email', x.email) from partners x where x.account_id = a.id and x.agreed_at is not null limit 1),
        'schools', (select coalesce(jsonb_agg(m.school_id), '[]'::jsonb) from account_schools m where m.account_id = a.id),
        'sitters', (select count(*) from sitters s where s.account_id = a.id and not s.draft)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 2000) a));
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
  from (select distinct on (coalesce(q.series, q.id)) sbs_tell(p_me, q::requests, 'left') || jsonb_build_object('unanswered', q.decided_at is null) as m from requests q
    where p_me in (q.from_id, q.to_id) and q.status in ('sent', 'accepted') and not sbs_over(q) order by coalesce(q.series, q.id), q.day) x where x.m is not null;
  update reports set admin_note = btrim(admin_note || case when reporter_id = p_me then ' Reported by ' else ' About ' end || a.name || ', ' || a.email || ', who deleted their account.')
  where status = 'open' and (reporter_id = p_me or account_id = p_me or sitter_id in (select id from sitters where account_id = p_me)
    or request_id in (select id from requests where p_me in (from_id, to_id)));
  select array_agg(e) into v_gone from (select a.email as e union select email from partners where account_id = p_me) t;
  delete from invitations where email = any (v_gone);
  delete from join_requests where email = any (v_gone);
  delete from referral_asks where email = any (v_gone);
  delete from link_visits where email = any (v_gone);
  delete from audit_log where action = 'move_booking' and detail ->> 'booking' in (select id from requests where p_me in (from_id, to_id));
  delete from accounts where id = p_me;
  insert into login_drops (email) select unnest(v_gone) on conflict do nothing;
  return jsonb_build_object('ok', true, '_mail', v_mail, '_gone', to_jsonb(v_gone));
end $$;

-- The parents an admin may write to, five at most. Each word typed begins one of a name or an email, theirs or their second parent's. A whole email is that parent alone, and a whole name comes first.
create function sbs_admin_find(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_typed text := lower(sbs_line(p, 'text', 200));
  v_text text := btrim(regexp_replace(translate(v_typed, '''’', ''), '[^[:alnum:]]+', ' ', 'g'));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'second', a.second) order by a.whole desc, a.name, a.id), '[]'::jsonb)
    from (select b.*, v_text in (btrim(regexp_replace(translate(lower(b.name), '''’', ''), '[^[:alnum:]]+', ' ', 'g')), btrim(regexp_replace(translate(lower(b.second), '''’', ''), '[^[:alnum:]]+', ' ', 'g'))) as whole
      from (select a.id, a.name, a.email, coalesce(x.name, '') as second, coalesce(x.email, '') as second_email from accounts a left join partners x on x.account_id = a.id and x.agreed_at is not null
        where a.status = 'active' and a.name <> '' and a.id <> p_me and v_text <> '') b
      where (v_typed in (b.email, b.second_email) or not exists (select 1 from accounts c left join partners y on y.account_id = c.id and y.agreed_at is not null where v_typed in (c.email, y.email) and c.status = 'active'))
      and (select bool_and(strpos(' ' || regexp_replace(translate(lower(concat_ws(' ', b.name, b.email, b.second, b.second_email)), '''’', ''), '[^[:alnum:]]+', ' ', 'g'), ' ' || w) > 0) from unnest(string_to_array(v_text, ' ')) w)
      order by whole desc, name, id limit 5) a));
end $$;

alter table link_visits drop column declined_at;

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

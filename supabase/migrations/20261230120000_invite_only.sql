-- Joining is by invitation, by a school's link, or by asking and being let in. See ADR 76.

-- Who asked to join. One with approved_at may sign in: an admin let them in, or they came by a school's link.
drop trigger join_requests_drop on join_requests;
alter table join_requests add column name text not null default '' check (length(name) <= 80),
  add column school text not null default '' check (length(school) <= 120),
  add column school_id text references schools (id) on delete set null,
  add column approved_at timestamptz;
-- Whoever joined before this and has not signed in yet still may.
update join_requests set approved_at = created_at;
alter table join_requests drop column role;
create index join_requests_school on join_requests (school_id);
-- Only someone who may sign in has a sign-in to delete.
create trigger join_requests_drop after delete on join_requests for each row when (old.approved_at is not null) execute function sbs_queue_drop();

-- The school someone wrote when they asked, offered first when they add their kids.
alter table accounts add column asked_school text not null default '' check (length(asked_school) <= 120);

-- One link for each school or group, which an admin shares there. Anyone who has it can join until it is replaced or turned off.
create table school_links (
  school_id text primary key references schools (id) on delete cascade,
  token text not null unique,
  created_at timestamptz not null default now()
);
alter table school_links enable row level security;
revoke all on school_links from anon, authenticated;

-- The name of the school behind a link, for someone signed out.
create function sbs_school_card(p_token text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('name', s.name) from school_links l join schools s on s.id = l.school_id where l.token = p_token
$$;

create or replace function sbs_applied(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from join_requests where email = e and approved_at > now() - interval '30 days')
$$;

create or replace function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_school text;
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
  -- A school's link lets in someone new, who then has that school. One who had asked keeps what they wrote.
  select school_id into v_school from school_links where token = p_token;
  if v_school is not null and not sbs_applied(e) and not exists (select 1 from accounts where email = e) and not exists (select 1 from partners where email = e) then
    perform sbs_in_turn(v_school);
    if (select count(*) from audit_log where actor_id = v_school and action = 'school_link' and created_at > now() - interval '1 day') < 300 then
      insert into audit_log (actor_id, action) values (v_school, 'school_link');
      insert into join_requests (email, school_id, approved_at) values (e, v_school, now())
      on conflict (email) do update set school_id = excluded.school_id, approved_at = excluded.approved_at;
    end if;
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

-- Puts someone on the list, and tells the admin.
create or replace function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_school text := sbs_line(p, 'school', 120);
begin
  if v_name = '' or sbs_reach(v_name) then return sbs_no('name'); end if;
  if sbs_sites_name(v_name) then return sbs_no('site_name'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if v_school = '' or sbs_reach(v_school) then return sbs_no('school'); end if;
  perform sbs_in_turn('join');
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  -- One who may sign in already is sent a link to, and is not put on the list. The page is told the same.
  if sbs_expected(e) then return jsonb_build_object('ok', true); end if;
  -- Anyone may type anyone's address, so what was written first stays.
  insert into join_requests (email, name, school) values (e, v_name, v_school) on conflict (email) do nothing;
  if not found then
    -- Let in once, and too long ago to still sign in, they ask again.
    update join_requests set approved_at = null, created_at = now(), name = v_name, school = v_school where email = e and approved_at is not null;
    if not found then return jsonb_build_object('ok', true); end if;
  end if;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'join', 'admins', true, 'from', v_name, 'email', e, 'school', v_school));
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
    values (e, coalesce((select name from invitations where email = e and name <> '' and not sbs_sites_name(name) order by created_at limit 1),
      (select name from join_requests where email = e), ''),
      not coalesce(p_admin, false) and not exists (select 1 from invitations i join accounts a on a.id = i.inviter_id where i.email = e and a.status = 'active' and not a.newcomer))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    -- What they wrote when they asked, or the school whose link they used, starts their profile.
    delete from join_requests where email = e returning * into j;
    if found then
      update accounts set asked_school = j.school where id = v.id;
      insert into account_schools (account_id, school_id) select v.id, j.school_id where j.school_id is not null on conflict do nothing;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me_as(v.id, v.email));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'mail_off', a.mail_off, 'digest', a.digest, 'initial_only', a.initial_only,
    'role', a.role, 'kids', sbs_kids_out(a.kids),
    -- A new school year has begun since a kid's grade was last looked at.
    'new_year', exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year()), 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id), 'asked_school', case when not exists (select 1 from account_schools where account_id = a.id) then nullif(a.asked_school, '') end,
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
  -- Someone let in who never came, someone waiting for half a year, counts nobody needs, and second parents who never came.
  delete from join_requests where approved_at < p_now - interval '30 days' or (approved_at is null and created_at < p_now - interval '180 days');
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
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'add_school', 'add_partner', 'school_link');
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

create or replace function sbs_save_mail(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := p ->> 'key';
  v_on boolean := sbs_bool(p, 'on');
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
  v_keys text[] := array['requests', 'messages', 'reminders', 'after', 'referrals', 'links', 'admin_join', 'admin_school', 'admin_report', 'admin_looks'];
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_on and v_key = any (v_keys || array['daily', 'weekly', 'monthly'])
    and exists (select 1 from mail_addresses where email = lower(p ->> '_by') and stopped_at is not null) then
    update mail_addresses set stopped_at = null where email = lower(p ->> '_by');
    if v_second then
      update partners set mail_off = v_keys, digest = '{}' where account_id = p_me;
    else
      update accounts set mail_off = v_keys, digest = '{}' where id = p_me;
    end if;
  end if;
  if v_key = 'all' then
    insert into mail_addresses (email, stopped_at) values (lower(p ->> '_by'), case when not v_on then now() end)
    on conflict (email) do update set stopped_at = excluded.stopped_at;
  elsif v_key = any (v_keys) then
    if v_second then
      update partners set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where account_id = p_me;
    else
      update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
    end if;
  elsif v_key in ('daily', 'weekly', 'monthly') then
    if v_second then
      update partners set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where account_id = p_me;
    else
      update accounts set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where id = p_me;
    end if;
  else
    return sbs_no('not_found');
  end if;
  return (select jsonb_build_object('ok', true, 'mail_off', m -> 'mail_off', 'digest', m -> 'digest') from sbs_me_as(p_me, p ->> '_by') m);
end $$;

create or replace function sbs_admin_waiting() returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('joining', (select count(*) from join_requests where approved_at is null), 'reports', (select count(*) from reports where status = 'open'),
    'messages', (select count(distinct account_id) from site_messages where not by_site and read_at is null))
$$;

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
      'joining', (select count(*) from join_requests where approved_at is null),
      'reports', (select count(*) from reports where status = 'open')),
    -- The newest members, with a school of theirs.
    'who', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'school', x.school) order by x.welcomed_at desc), '[]'::jsonb) from (
      select a.name, a.welcomed_at, (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = a.id) as school
      from accounts a where a.status = 'active' and a.name <> '' and a.welcomed_at > p_since order by a.welcomed_at desc limit 10) x))
$$;

create or replace function sbs_admin_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip, 'kind', s.kind, 'link', (select token from school_links where school_id = s.id), 'by', sbs_person(s.added_by), 'at', s.created_at,
        'families', (select count(*) from account_schools x where x.school_id = s.id)) order by s.name), '[]'::jsonb) from schools s));
end $$;

create or replace function sbs_admin_merge_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_from text := sbs_key(p ->> 'id');
  v_into text := sbs_key(p ->> 'into');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_from = v_into or (select count(*) from schools where id in (v_from, v_into)) <> 2 then return sbs_no('not_found'); end if;
  if (select kind from schools where id = v_into) <> 'school' and exists (select 1 from account_schools where school_id = v_from and by_kid) then return sbs_no('kids_school'); end if;
  insert into account_schools (account_id, school_id, by_kid, class_years) select account_id, v_into, by_kid, class_years from account_schools where school_id = v_from
  on conflict (account_id, school_id) do update set by_kid = account_schools.by_kid or excluded.by_kid,
    class_years = array(select distinct y from unnest(account_schools.class_years || excluded.class_years) y);
  update accounts set kids = (select jsonb_agg(case when x ->> 'school_id' = v_from then x || jsonb_build_object('school_id', v_into) else x end order by n) from jsonb_array_elements(kids) with ordinality t(x, n))
  where exists (select 1 from jsonb_array_elements(kids) x where x ->> 'school_id' = v_from);
  update join_requests set school_id = v_into where school_id = v_from;
  -- A link already shared goes on working, unless the school that stays has one of its own.
  if not exists (select 1 from school_links where school_id = v_into) then update school_links set school_id = v_into where school_id = v_from; end if;
  delete from schools where id = v_from;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_merge_school', jsonb_build_object('school', v_from, 'into', v_into));
  return jsonb_build_object('ok', true);
end $$;

-- Everyone who asked, whoever has waited longest first, then those let in who have not come yet.
create function sbs_admin_list(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'people', (select coalesce(jsonb_agg(jsonb_build_object('email', j.email, 'name', j.name, 'school', j.school, 'at', j.created_at, 'approved_at', j.approved_at)
      order by j.approved_at is not null, j.created_at), '[]'::jsonb)
    from (select * from join_requests where name <> '' order by approved_at is not null, created_at limit 2000) j));
end $$;

-- Lets in up to 10 at once, each with an email. One let in before is sent it again.
create function sbs_admin_let_in(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if jsonb_typeof(p -> 'emails') is distinct from 'array' or jsonb_array_length(p -> 'emails') not between 1 and 10 then return sbs_no('not_found'); end if;
  with let as (update join_requests set approved_at = now() where email in (select jsonb_array_elements_text(p -> 'emails')) and name <> '' returning email)
  select jsonb_agg(jsonb_build_object('kind', 'let_in', 'to', email)) into v_mail from let;
  if v_mail is null then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_let_in', jsonb_build_object('people', jsonb_array_length(v_mail)));
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), '_mail', v_mail);
end $$;

-- Takes someone off the list. They are not told, and may ask again.
create function sbs_admin_drop_asker(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from join_requests where email = p ->> 'email';
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'admin_drop_asker');
  return jsonb_build_object('ok', true);
end $$;

-- Makes a school's link, or a new one in its place, or turns it off. An old one stops at once.
create function sbs_admin_school_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_token text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from schools where id = v_id) then return sbs_no('not_found'); end if;
  delete from school_links where school_id = v_id;
  if sbs_bool(p, 'on') then
    insert into school_links (school_id, token) values (v_id, split_part(sbs_id('link'), '_', 2)) returning token into v_token;
  end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_school_link', jsonb_build_object('school', v_id, 'on', v_token is not null));
  return jsonb_build_object('ok', true, 'token', v_token);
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

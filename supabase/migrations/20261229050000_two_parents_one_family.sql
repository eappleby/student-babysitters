-- Each of two parents on an account has a name, a phone number and emails of their own. A
-- student who babysits is one of the family's kids, whose name and grade are kept once. See ADR 50.

alter table partners add column phone text not null default '' check (length(phone) <= 30), add column mail_off text[] not null default '{}';
update partners x set mail_off = a.mail_off from accounts a where a.id = x.account_id;

-- Which of the family's kids a page is for. Empty for a page made before this, until its parent says.
alter table sitters add column kid_id text;
create unique index sitters_kid on sitters (kid_id) where kid_id is not null;
update sitters s set kid_id = k ->> 'id', class_year = (k ->> 'class_year')::int
from accounts a, jsonb_array_elements(a.kids) k
where a.id = s.account_id and lower(k ->> 'name') = lower(s.first_name) and (k ->> 'class_year')::int between sbs_school_year() and sbs_school_year() + 6
  and (select count(*) from sitters t where t.account_id = a.id and lower(t.first_name) = lower(s.first_name)) = 1
  and (select count(*) from jsonb_array_elements(a.kids) o where lower(o ->> 'name') = lower(s.first_name)) = 1;

create or replace function sbs_kids_out(p_kids jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter', (select t.id from sitters t where t.kid_id = k ->> 'id'), 'id', k -> 'id', 'name', k -> 'name', 'born', k -> 'born', 'usual', k -> 'usual',
    'school', (select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'pending', s.pending) from schools s where s.id = k ->> 'school_id'),
    'grade', case when (k ->> 'class_year')::int >= sbs_school_year() then sbs_school_year() + 12 - (k ->> 'class_year')::int end) order by n), '[]'::jsonb)
  from jsonb_array_elements(p_kids) with ordinality t(k, n)
$$;

-- The account as the parent signed in with p_email sees it. The second one has a name, a phone number and emails of their own.
create function sbs_me_as(p_id text, p_email text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_me(p_id) || coalesce(
    (select jsonb_build_object('owner', false, 'login', x.email, 'called', x.name, 'agreed', x.agreed_at is not null, 'name', x.name, 'phone', x.phone, 'mail_off', x.mail_off, 'with', a.name)
      from partners x join accounts a on a.id = x.account_id where x.account_id = p_id and x.email = lower(p_email)),
    (select jsonb_build_object('owner', true, 'login', a.email, 'called', a.name, 'agreed', true, 'with', '') from accounts a where a.id = p_id))
$$;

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
    insert into accounts (email, name, by_link)
    values (e, coalesce((select name from invitations where email = e and name <> '' order by created_at limit 1), ''),
      not coalesce(p_admin, false) and not sbs_invited(e))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    -- What they wrote on the Join page starts their profile.
    delete from join_requests where email = e returning * into j;
    if found then
      update accounts set role = j.role, zip = j.zip, address = j.zip where id = v.id;
      if j.school_id is not null then
        insert into account_schools (account_id, school_id) values (v.id, j.school_id) on conflict do nothing;
      elsif j.school <> '' then
        insert into account_schools (account_id, school_id)
        values (v.id, sbs_school_named(v.id, j.school, j.city, j.state, j.school_zip, j.school_lat, j.school_lng)) on conflict do nothing;
      end if;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me_as(v.id, v.email));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  h jsonb;
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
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
      where v.account_id = p_me and v.declined_at is null order by a.id, v.created_at desc) x;
    update link_visits set told_at = now() where account_id = p_me and declined_at is null;
    v_mail := v_one;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me_as(p_me, p ->> '_by'), '_mail', v_mail);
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
    where not exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and told_at is not null) and me.id = p_me and me.by_link and me.welcomed_at is not null and o.id = s.account_id and not sbs_blocked(p_me, o.id);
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
  return jsonb_build_object('ok', true, 'again', v_again, '_mail', case when not v_again then
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'pronouns', s.pronouns, 'parent_is', s.parent_is, 'id', s.id, 'joins', v_to.id is null) end);
end $$;

-- Which emails each parent turned off is looked at when they are sent, since two parents may differ.
create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'from_id', p_me, 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    -- The time to answer by is said by the clock where the sit is.
    'change', case when p_kind in ('change', 'change_no', 'lapsed') then (select c - 'by' || jsonb_build_object('until', to_char((c ->> 'until')::timestamptz at time zone sbs_zone(r), 'YYYY-MM-DD HH24:MI'))
      from (select coalesce((select q.change from requests q where q.id = r.id), r.change) as c) x) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id and q.status in ('sent', 'accepted') and not sbs_over(q)),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.status = 'active'
$$;

-- For each address that is a member's: what they turned off, and the other parent on the account with theirs.
create or replace function sbs_also(p_emails text[]) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_object_agg(e, v), '{}'::jsonb) from (
    select a.email as e, jsonb_build_object('off', a.mail_off, 'also', x.email, 'also_off', x.mail_off) as v
    from accounts a left join partners x on x.account_id = a.id and x.agreed_at is not null where a.email = any (p_emails)
    union all
    select x.email, jsonb_build_object('off', x.mail_off, 'also', null, 'also_off', null) from partners x where x.email = any (p_emails)) t
$$;

create or replace function sbs_save_mail(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := p ->> 'key';
  v_on boolean := sbs_bool(p, 'on');
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_key = 'all' then
    insert into mail_addresses (email, stopped_at) values (lower(p ->> '_by'), case when not v_on then now() end)
    on conflict (email) do update set stopped_at = excluded.stopped_at;
  elsif v_key in ('requests', 'messages', 'reminders', 'after', 'referrals', 'links') then
    if v_second then
      update partners set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where account_id = p_me;
    else
      update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
    end if;
  elsif v_key in ('daily', 'weekly', 'monthly') and not v_second then
    update accounts set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where id = p_me;
  elsif v_key in ('admin_school', 'admin_report', 'admin_looks') and not v_second then
    update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
  else
    return sbs_no('not_found');
  end if;
  return (select jsonb_build_object('ok', true, 'mail_off', m -> 'mail_off', 'digest', m -> 'digest') from sbs_me_as(p_me, p ->> '_by') m);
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
    -- The other parent on their account, when they gave a number.
    'second', case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30)
      then (select jsonb_build_object('name', sbs_second(p_me, v_other), 'phone', x.phone) from partners x where x.account_id = v_other and x.agreed_at is not null and x.phone <> '') end,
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

create or replace function sbs_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, s) || jsonb_build_object('travel_miles', s.travel_miles,
      'zips', to_jsonb(s.zips), 'hours', s.hours, 'visible_to', s.visible_to, 'steps', to_jsonb(s.steps), 'kid_id', s.kid_id,
      'school', (select h.name from accounts a, jsonb_array_elements(a.kids) k join schools h on h.id = k ->> 'school_id' where a.id = p_me and k ->> 'id' = s.kid_id),
      'days', (select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'off', x.off,
          'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
        from sitter_days x where x.sitter_id = s.id and x.day >= sbs_today()),
      'booked', (select coalesce(jsonb_agg(q.day order by q.day), '[]'::jsonb) from requests q
        where q.sitter_id = s.id and q.status = 'accepted' and q.day >= sbs_today())) order by s.created_at), '[]'::jsonb)
    from sitters s where s.account_id = p_me));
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
  v_kid jsonb;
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
    if exists (select 1 from sitters where account_id = p_me and kid_id = v_id) then return sbs_no('kid_page'); end if;
    update accounts set kids = (select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n) where x ->> 'id' <> v_id) where id = p_me;
  else
    if v_name = '' then return sbs_no('name'); end if;
    if coalesce(v_born, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return sbs_no('born'); end if;
    if sbs_months(v_born, sbs_today()) not between 0 and 215 then return sbs_no('born'); end if;
    if exists (select 1 from sitters where account_id = p_me and kid_id = v_id) then
      -- One who has finished school stays finished.
      if v_year is null and (v_was ->> 'class_year')::int < sbs_school_year() then v_year := (v_was ->> 'class_year')::int; end if;
      if v_year is null or v_year > sbs_school_year() + 6 then return sbs_no('kid_grade'); end if;
      -- The name is on a page others read.
      if sbs_reach(v_name) then return sbs_no('reach'); end if;
      if position(' ' in v_name) > 0 and position(' ' in a.name) > 0 and lower(split_part(a.name, ' ', -1)) = any (string_to_array(lower(v_name), ' ')) then return sbs_no('last_name'); end if;
    end if;
    if v_id is null and jsonb_array_length(a.kids) >= 8 then return sbs_no('many_kids'); end if;
    if v_school is not null then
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
      'school_id', v_school, 'class_year', v_year, 'year', sbs_school_year());
    update accounts set kids = case when v_id is null then a.kids || v_kid
      else (select jsonb_agg(case when x ->> 'id' = v_id then v_kid else x end order by n) from jsonb_array_elements(a.kids) with ordinality t(x, n)) end where id = p_me;
    update sitters set first_name = v_name, class_year = v_year, updated_at = now() where account_id = p_me and kid_id = v_id;
  end if;
  perform sbs_kid_schools(p_me);
  return jsonb_build_object('ok', true, 'kids', (select sbs_kids_out(kids) from accounts where id = p_me), 'schools', sbs_own_schools(p_me));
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
  v_kid text;
  v_year int;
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
    p := jsonb_build_object('travel_miles', 1, 'visible_to', 'everyone') || p;
  end if;
  -- The name and grade are the kid's, kept in Kids and schools.
  v_kid := coalesce(p ->> 'kid_id', old.kid_id);
  if v_kid is not null then
    select k ->> 'name', (k ->> 'class_year')::int into v_first, v_year from accounts a, jsonb_array_elements(a.kids) k where a.id = p_me and k ->> 'id' = v_kid;
    if not found then return sbs_no('not_found'); end if;
    if exists (select 1 from sitters where kid_id = v_kid and id is distinct from v_id) then return sbs_no('kid_taken'); end if;
    p := p || jsonb_build_object('first_name', v_first, 'grade', sbs_school_year() + 12 - v_year);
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
    insert into sitters (kid_id, account_id, first_name, class_year, level, rate, rate_extra, travel_miles, zips, avatar, color, pronouns,
      about, ages, max_kids, training, training_on, training_other, helps, skills, needs_ride, paused, visible_to, parent_is, draft, steps)
    values (v_kid, p_me, v_first, sbs_school_year() + 12 - v_grade, v_level, v_rate, v_extra, v_miles, v_zips, v_avatar, v_color,
      v_pronouns, sbs_txt(p, 'about', 600), v_ages, v_kids, v_training, v_on, v_other, v_helps, sbs_line(p, 'skills', 200),
      sbs_bool(p, 'needs_ride'), sbs_bool(p, 'paused'), v_visible, v_parent, v_draft, v_steps)
    returning id into v_id;
  else
    update sitters set kid_id = v_kid, first_name = v_first, class_year = sbs_school_year() + 12 - v_grade, level = v_level, rate = v_rate,
      rate_extra = v_extra, travel_miles = v_miles, zips = v_zips, avatar = v_avatar, color = v_color, pronouns = v_pronouns,
      about = sbs_txt(p, 'about', 600), ages = v_ages, max_kids = v_kids, training = v_training, training_on = v_on, training_other = v_other, helps = v_helps,
      skills = sbs_line(p, 'skills', 200), needs_ride = sbs_bool(p, 'needs_ride'), paused = sbs_bool(p, 'paused'),
      visible_to = v_visible, parent_is = v_parent, draft = v_draft, steps = v_steps,
      updated_at = now()
    where id = v_id and account_id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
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

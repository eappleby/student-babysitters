-- Anyone may join, and nobody sees students until someone who knows them
-- says so. See docs/adr/0016-join-waitlist-and-leads.md.
--
-- accounts.by_link now means not approved yet, however the account came:
-- from the Join page or from a sitter's link.

-- What someone wrote on the Join page, until they prove the address. A row
-- lets that address sign in for a week.
create table join_requests (
  email text primary key check (length(email) <= 320),
  role text not null check (role in ('sitter', 'family')),
  zip text not null check (zip ~ '^[0-9]{5}$'),
  school_id text references schools (id) on delete set null,
  -- A school that is not on the list yet.
  school text not null default '' check (length(school) <= 120),
  city text not null default '' check (length(city) <= 80),
  state text not null default '' check (length(state) <= 2),
  created_at timestamptz not null default now()
);

-- What they came for: a student of theirs babysits, or they want a sitter.
alter table accounts add column role text not null default '' check (role in ('', 'sitter', 'family'));

-- An inviter who approved someone already here, and did not invite them.
alter table invitations add column approved boolean not null default false;

-- A student's parent who is not approved yet confirms a family for that student alone.
alter table link_visits add column confirmed_at timestamptz;

-- New pages are for the family's own school and people they know, unless the parent says otherwise.
alter table sitters alter column visible_to set default 'school';

-- The parents who approve people from a school, named by the platform admin.
create table school_leads (
  school_id text not null references schools (id) on delete cascade,
  account_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (school_id, account_id)
);
create index school_leads_account on school_leads (account_id);

create table lead_offers (
  school_id text not null references schools (id) on delete cascade,
  account_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  declined_at timestamptz,
  primary key (school_id, account_id)
);

-- Someone a lead does not know. They go on waiting, off that lead's list.
create table waiting_passes (
  lead_id text not null references accounts (id) on delete cascade,
  account_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (lead_id, account_id)
);

alter table join_requests enable row level security;
alter table school_leads enable row level security;
alter table lead_offers enable row level security;
alter table waiting_passes enable row level security;
revoke all on join_requests, school_leads, lead_offers, waiting_passes from anon, authenticated;

create or replace function sbs_person(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', id, 'name', name, 'by_link', by_link) from accounts where id = p_id
$$;

create or replace function sbs_invited_by(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'approved', i.approved) order by i.created_at), '[]'::jsonb)
  from invitations i join accounts a on a.id = i.inviter_id
  where i.account_id = p_id and a.status = 'active'
$$;

-- Who waits to be confirmed. A parent once approved is asked again about families they confirmed before.
create or replace function sbs_joined(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'sitters', x.sitters, 'avatar', x.face ->> 0, 'color', x.face ->> 1) order by x.at desc), '[]'::jsonb)
  from (select a.id, a.name, string_agg(s.first_name, ' and ' order by s.first_name) as sitters, max(v.created_at) as at,
      to_jsonb(string_to_array(min(s.avatar || ' ' || s.color), ' ')) as face
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.declined_at is null and (v.confirmed_at is null or not sbs_guest(p_me)) and a.by_link and a.status = 'active' and a.name <> '' group by a.id, a.name) x
$$;

-- The people waiting whom this member may approve, as a lead of a school of theirs.
create function sbs_waiting(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'role', a.role, 'zip', a.zip, 'sitters',
      (select count(*) from sitters s where s.account_id = a.id), 'schools', x.names) order by a.created_at), '[]'::jsonb)
  from (select m.account_id, string_agg(s.name, ', ' order by s.name) as names
    from school_leads l join account_schools m on m.school_id = l.school_id join schools s on s.id = l.school_id
    where l.account_id = p_me and m.account_id <> p_me group by m.account_id) x
  join accounts a on a.id = x.account_id
  where a.by_link and a.status = 'active' and a.name <> '' and not sbs_guest(p_me)
    and not exists (select 1 from waiting_passes w where w.lead_id = p_me and w.account_id = a.id)
    -- Someone who came by a link of this member's own is in sbs_joined().
    and not exists (select 1 from jsonb_array_elements(sbs_joined(p_me)) j where j ->> 'id' = a.id)
$$;

create or replace function sbs_unread(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_unread_talk(p_me) + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me)) + jsonb_array_length(sbs_waiting(p_me))
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_family_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_unread(a.id))
  from accounts a where a.id = p_id
$$;

-- A page whose parent is not approved yet is seen only by families who came by its link.
create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id)
      and ((s.visible_to = 'everyone' and not sbs_guest(p_me) and not sbs_guest(s.account_id))
        or sbs_knows(s.account_id, p_me)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        or (s.visible_to = 'school' and not sbs_guest(p_me) and not sbs_guest(s.account_id) and exists (
          select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
          where mine.account_id = p_me and theirs.account_id = s.account_id))
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

create or replace function sbs_linked(p_token text) returns setof sitters language sql stable security definer set search_path = public, pg_temp as $$
  select s.* from sitter_links l join sitters s on s.id = l.sitter_id
  where l.token = p_token and not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year()
    and sbs_active(s.account_id)
$$;

-- Wrote on the Join page in the last week.
create function sbs_applied(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from join_requests where email = e and created_at > now() - interval '7 days')
$$;

-- The Join page. It keeps what was written and says nothing about whether
-- the address is a member's. sbs_start() then decides on the email.
create function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
  v_school text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
begin
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if p ->> 'role' is null or p ->> 'role' not in ('sitter', 'family') then return sbs_no('role'); end if;
  if coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('zip'); end if;
  if v_school <> '' and (v_city = '' or v_state !~ '^[A-Z]{2}$') then return sbs_no('school'); end if;
  delete from join_requests where created_at < now() - interval '7 days';
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  if not exists (select 1 from accounts where email = e) then
    insert into join_requests (email, role, zip, school_id, school, city, state)
    values (e, p ->> 'role', p ->> 'zip', (select id from schools where id = sbs_key(p ->> 'school_id') and v_school = ''),
      v_school, case when v_school = '' then '' else v_city end, case when v_school = '' then '' else v_state end)
    on conflict (email) do update set role = excluded.role, zip = excluded.zip, school_id = excluded.school_id,
      school = excluded.school, city = excluded.city, state = excluded.state;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- The schools to choose from on the Join page.
create function sbs_school_list() returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state) order by name), '[]'::jsonb) from schools
$$;

create or replace function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_key text := md5(e);
begin
  if not sbs_email_ok(e) then return false; end if;
  if exists (select 1 from accounts where email = e and status <> 'active') then return false; end if;
  select id into v_sitter from sbs_linked(p_token);
  if v_sitter is not null and (select count(*) from link_visits where sitter_id = v_sitter and created_at > now() - interval '1 day') < 50 then
    insert into link_visits (sitter_id, email) values (v_sitter, e) on conflict do nothing;
  end if;
  if not coalesce(p_admin, false) and not exists (select 1 from accounts where email = e) and not sbs_invited(e) and not sbs_came(e) and not sbs_applied(e) then return false; end if;
  if (select count(*) from audit_log where actor_id = v_key and action = 'sign_in' and created_at > now() - interval '15 minutes') >= 10 then
    return false;
  end if;
  insert into audit_log (actor_id, action) values (v_key, 'sign_in');
  return true;
end $$;

create or replace function sbs_session(p_email text, p_admin boolean) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v accounts;
  j join_requests;
begin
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
        insert into school_requests (account_id, email, name, school, city, state) values (v.id, e, v.name, j.school, j.city, j.state);
      end if;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me(v.id));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb := '[]';
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  if jsonb_typeof(p -> 'school_ids') = 'array' then
    select coalesce(array_agg(sbs_key(x)), '{}') into v_ids from jsonb_array_elements_text(p -> 'school_ids') x;
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id)
    select p_me, s.id from schools s where s.id = any (v_ids) limit 10;
  end if;
  -- The parent of the sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) into v_one
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
    where v.account_id = p_me and v.declined_at is null and a.notify order by v.created_at desc limit 1;
    if v_one is not null then v_mail := v_mail || v_one; end if;
    -- The leads of their schools hear of them, or the platform admin when there are none.
    select coalesce(jsonb_agg(jsonb_build_object('kind', 'waiting', 'to', t.email, 'from', v_name)), '[]'::jsonb) into v_one
    from (select distinct a.email from account_schools m join school_leads l on l.school_id = m.school_id join accounts a on a.id = l.account_id
      where m.account_id = p_me and a.status = 'active' and a.notify and a.email is distinct from v_mail -> 0 ->> 'to' limit 3) t;
    v_mail := v_mail || case when jsonb_array_length(v_one) > 0 or jsonb_array_length(v_mail) > 0 then v_one
      else jsonb_build_array(jsonb_build_object('kind', 'waiting', 'admins', true, 'from', v_name)) end;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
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
  if v_grade is null or v_grade not between 6 and 12 then return sbs_no('grade'); end if;
  -- A page is not published before the parts that matter most were filled in.
  if old.draft and not v_draft and not v_steps @> array['name', 'kind', 'kids', 'price'] then return sbs_no('unfinished'); end if;
  if (v_rate is null and not v_draft) or v_rate not between 0 and 200 then return sbs_no('rate'); end if;
  if v_extra not between 0 and 50 then return sbs_no('rate_extra'); end if;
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

create or replace function sbs_sitter_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_token text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id') and account_id = p_me and not draft;
  if not found then return sbs_no('not_found'); end if;
  if p ->> 'do' in ('new', 'off') then
    delete from sitter_links where sitter_id = s.id;
    delete from link_visits where sitter_id = s.id;
    if p ->> 'do' = 'off' then return jsonb_build_object('ok', true); end if;
  end if;
  insert into sitter_links (sitter_id, token) values (s.id, split_part(sbs_id('link'), '_', 2)) on conflict do nothing;
  select token into v_token from sitter_links where sitter_id = s.id;
  return jsonb_build_object('ok', true, 'token', v_token);
end $$;

create or replace function sbs_bring_in(p_me text, p_other text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into invitations (inviter_id, email, name, account_id, accepted_at, approved)
  select p_me, a.email, a.name, a.id, now(), true from accounts a where a.id = p_other
  on conflict (inviter_id, email) do update set account_id = excluded.account_id, accepted_at = now();
  update accounts set by_link = false where id = p_other;
end $$;

create function sbs_approved_mail(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', 'approved', 'to', email, 'from', (select name from accounts where id = p_me)) from accounts where id = p_other
$$;

-- A parent not approved yet confirms a family for their own student and nothing more.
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
    update requests set status = 'declined', decided_at = now(), last_at = now(), last_by = p_me, to_read_at = now()
    where from_id = v_id and to_id = p_me and status in ('sent', 'chat');
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_status text := case when sbs_bool(p, 'accept') then 'accepted' else 'declined' end;
  v_from accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_status = 'accepted' and exists (select 1 from requests q where q.id = sbs_key(p ->> 'id') and q.to_id = p_me and sbs_over(q)) then
    return sbs_no('past');
  end if;
  if v_status = 'accepted' and exists (select 1 from requests q where q.id = sbs_key(p ->> 'id') and q.to_id = p_me and sbs_guest(q.from_id)
    and not exists (select 1 from link_visits v where v.sitter_id = q.sitter_id and v.account_id = q.from_id and v.confirmed_at is not null and v.declined_at is null)) then
    return sbs_no('unconfirmed');
  end if;
  update requests set status = v_status, decided_at = now(), last_at = now(), last_by = p_me, to_read_at = now()
  where id = sbs_key(p ->> 'id') and to_id = p_me and status = 'sent'
  returning * into r;
  if not found then return sbs_no('not_found'); end if;
  select * into v_from from accounts where id = r.from_id;
  return jsonb_build_object('ok', true, '_mail', case when v_from.notify then jsonb_build_object(
    'kind', v_status, 'to', v_from.email, 'from', (select name from accounts where id = p_me),
    'sitter', r.sitter_name, 'id', r.id) end);
end $$;

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'waiting', sbs_waiting(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(case when r.from_id = p_me then r.to_id else r.from_id end),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'last_at', r.last_at,
      'preview', (select left(m.body, 90) from messages m where m.request_id = r.id order by m.created_at desc limit 1),
      'unread', r.last_by is distinct from p_me
        and coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity') < r.last_at)
      order by r.last_at desc), '[]'::jsonb)
    from (select * from requests where p_me in (from_id, to_id) order by last_at desc limit 300) r));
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
    update requests set from_read_at = now() where id = r.id;
  else
    update requests set to_read_at = now() where id = r.id;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(v_other),
    'confirmed', exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' then (select phone from accounts where id = v_other) else '' end,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status, 'at', r.created_at,
    'hire_again', r.hire_again,
    'feedback_note', case when r.to_id = p_me or r.from_id = p_me then r.feedback_note else '' end,
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body,
      'at', m.created_at) order by m.created_at), '[]'::jsonb) from messages m where m.request_id = r.id)));
end $$;

-- A lead approves someone from their school whom they know, or passes and leaves them waiting.
create function sbs_approve(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from jsonb_array_elements(sbs_waiting(p_me)) x where x ->> 'id' = v_id) then return sbs_no('not_found'); end if;
  if not sbs_bool(p, 'yes') then
    insert into waiting_passes (lead_id, account_id) values (p_me, v_id) on conflict do nothing;
    return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me));
  end if;
  perform sbs_bring_in(p_me, v_id);
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), '_mail', sbs_approved_mail(p_me, v_id));
end $$;

-- Where a member stands with each of their schools: whether it has a lead, and whether that is them or could be.
create function sbs_standing(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
      'led', exists (select 1 from school_leads l join accounts a on a.id = l.account_id where l.school_id = s.id and a.status = 'active'),
      'lead', exists (select 1 from school_leads l where l.school_id = s.id and l.account_id = p_me),
      'offered', exists (select 1 from lead_offers f where f.school_id = s.id and f.account_id = p_me)) order by s.name), '[]'::jsonb)
    from account_schools m join schools s on s.id = m.school_id where m.account_id = p_me),
    'asked', (select coalesce(jsonb_agg(school order by created_at), '[]'::jsonb) from school_requests where account_id = p_me and status = 'pending'));
end $$;

create function sbs_offer_lead(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_school text := sbs_key(p ->> 'school_id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if not exists (select 1 from account_schools where account_id = p_me and school_id = v_school) then return sbs_no('not_found'); end if;
  if exists (select 1 from school_leads where account_id = p_me and school_id = v_school) then return jsonb_build_object('ok', true); end if;
  insert into lead_offers (school_id, account_id) values (v_school, p_me) on conflict do nothing;
  if not found then return jsonb_build_object('ok', true); end if;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'offer', 'admins', true,
    'from', (select name from accounts where id = p_me), 'school', (select name from schools where id = v_school)));
end $$;

-- The platform admin names a lead, which also approves them, answers an offer with no, or ends it.
create function sbs_admin_set_lead(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_school text := sbs_key(p ->> 'school_id');
  v_on boolean := sbs_bool(p, 'on');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_active(v_id) or not exists (select 1 from schools where id = v_school) then return sbs_no('not_found'); end if;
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

create function sbs_admin_approve(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_active(v_id) or not sbs_guest(v_id) then return sbs_no('not_found'); end if;
  perform sbs_bring_in(p_me, v_id);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_approve', jsonb_build_object('account', v_id));
  return jsonb_build_object('ok', true, '_mail', sbs_approved_mail(p_me, v_id));
end $$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'school_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'school', q.school, 'city', q.city,
        'state', q.state, 'district', q.district, 'name', coalesce(nullif(q.name, ''), (select name from accounts where id = q.account_id), ''), 'email', q.email, 'note', q.note,
        'member', q.account_id is not null, 'at', q.created_at) order by q.created_at), '[]'::jsonb)
      from school_requests q where q.status = 'pending'),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email, 'role', a.role, 'zip', a.zip,
        'at', a.created_at, 'schools', (select coalesce(string_agg(s.name, ', ' order by s.name), '') from account_schools m join schools s on s.id = m.school_id where m.account_id = a.id),
        'links', (select coalesce(string_agg(s.first_name, ', ' order by s.first_name), '') from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = a.id)) order by a.created_at), '[]'::jsonb)
      from (select * from accounts where by_link and status = 'active' and name <> '' order by created_at limit 200) a),
    'offers', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(f.account_id), 'school_id', f.school_id,
        'school', (select name from schools where id = f.school_id)) order by f.created_at), '[]'::jsonb)
      from lead_offers f join accounts a on a.id = f.account_id where f.declined_at is null and a.status = 'active'),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id,
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'waiting', a.by_link, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state,
        'district', s.district, 'leads', (select coalesce(jsonb_agg(sbs_person(l.account_id) order by l.created_at), '[]'::jsonb) from school_leads l where l.school_id = s.id),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s));
end $$;

create or replace function sbs_admin_set_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'status' = 'suspended' and v_id = p_me then return sbs_no('self'); end if;
  update accounts set
    status = case when p ->> 'status' in ('active', 'suspended') then p ->> 'status' else status end
  where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'admin_set_account', jsonb_build_object('account', v_id, 'status', p ->> 'status'));
  return jsonb_build_object('ok', true);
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

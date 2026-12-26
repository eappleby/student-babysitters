-- What a security review on 2026-12-26 found, closed. See ADR 21 and docs/security.md.

-- ---------------------------------------------------------------------
-- Where a student lives. A page answers whether a sitter comes to an
-- address, and enough yes and no answers draw a circle with their home in
-- the middle. So the circle is drawn around another point: up to a third of
-- a mile away, picked at random when the address is set and never shown.
-- The distance they go is stretched by as much, so nobody in reach is lost.
-- ---------------------------------------------------------------------

alter table accounts add column area_lat double precision;
alter table accounts add column area_lng double precision;

create function sbs_blur() returns trigger language plpgsql as $$
declare
  v_far double precision := 0.35 * sqrt(random());
  v_way double precision := 2 * pi() * random();
begin
  if new.lat is null or new.lng is null then
    new.area_lat := null;
    new.area_lng := null;
  elsif tg_op = 'INSERT' or new.area_lat is null or new.lat is distinct from old.lat or new.lng is distinct from old.lng then
    new.area_lat := new.lat + v_far * cos(v_way) / 69.0;
    new.area_lng := new.lng + v_far * sin(v_way) / (69.0 * cos(radians(new.lat)));
  end if;
  return new;
end $$;
create trigger accounts_blur before insert or update of lat, lng on accounts for each row execute function sbs_blur();
update accounts set lat = lat where lat is not null;

create or replace function sbs_in_area(s sitters, p_lat double precision, p_lng double precision, p_zip text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select (p_zip is not null and p_zip = any (s.zips))
    or exists (select 1 from accounts a where a.id = s.account_id and a.area_lat is not null and p_lat is not null
      and sbs_miles(a.area_lat, a.area_lng, p_lat, p_lng) <= s.travel_miles + 0.35)
$$;

-- ---------------------------------------------------------------------
-- Who a parent trusts. Inviting someone is that person's doing, not the
-- parent's, so it no longer opens a page kept for parents they know.
-- ---------------------------------------------------------------------

create function sbs_trusts(p_owner text, p_viewer text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from connections where account_id = p_owner and other_id = p_viewer)
    or exists (select 1 from invitations where inviter_id = p_owner and account_id = p_viewer)
$$;

-- A parent says they know another, or takes it back.
create function sbs_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if v_other = p_me then return sbs_no('self'); end if;
  if not coalesce(sbs_active(v_other), false) or sbs_blocked(p_me, v_other) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'on') then
    insert into connections (account_id, other_id) values (p_me, v_other) on conflict do nothing;
  else
    delete from connections where account_id = p_me and other_id = v_other;
  end if;
  return jsonb_build_object('ok', true);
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
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

-- ---------------------------------------------------------------------
-- Looking around. Nobody needs hundreds of pages of students in a day. The
-- admin hears when someone gets to the limit.
-- ---------------------------------------------------------------------

alter table accounts add column looks int not null default 0;
alter table accounts add column looks_day date;

create function sbs_look(p_me text) returns int language sql security definer set search_path = public, pg_temp as $$
  update accounts set looks = case when looks_day = current_date then looks + 1 else 1 end, looks_day = current_date where id = p_me returning looks
$$;
create function sbs_look_mail(p_me text, p_looks int) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_looks = 200 then jsonb_build_object('_mail', jsonb_build_object('kind', 'looks', 'admins', true, 'from', (select name from accounts where id = p_me))) else '{}'::jsonb end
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
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, x) || jsonb_build_object(
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- When they are free on the date searched: the stretch that holds the times asked for, or the longest.
        'free', case when v_day is not null then (select jsonb_build_array(sbs_clock(lower(f)), sbs_clock(upper(f))) from unnest(sbs_free(x, v_day)) f
          order by coalesce(f @> sbs_stretch(v_start, v_end), false) desc, upper(f) - lower(f) desc limit 1) end) order by x.first_name), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and sbs_sees(p_me, s) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and (sbs_knows(p_me, s.account_id)
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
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
      and q.status = 'accepted' and q.day <= current_date),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    -- spans are the stretches of that date still open. start and end are the first and the last of them.
    'calendar', (
      select coalesce(jsonb_agg(jsonb_build_object('day', g.d::date, 'start', sbs_clock(lower(x.f)), 'end', sbs_clock(upper(x.f)),
        'spans', (select jsonb_agg(jsonb_build_array(sbs_clock(lower(u)), sbs_clock(upper(u))) order by lower(u)) from unnest(x.f) u)) order by g.d), '[]'::jsonb)
      from generate_series(current_date::timestamp, current_date + 92, interval '1 day') g (d),
        lateral (select sbs_free(s, g.d::date) as f) x
      where not isempty(x.f)),
    'recommendations', (
      select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(r.author_id), 'relation', r.relation,
        'note', r.note, 'at', r.created_at, 'mine', r.author_id = p_me) order by r.created_at desc), '[]'::jsonb)
      from recommendations r join accounts a on a.id = r.author_id
      where r.sitter_id = s.id and a.status = 'active'),
    'may_refer', sbs_may_refer(p_me, s.id),
    -- A request of theirs that is still ahead: waiting for an answer, or accepted and not yet past.
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= current_date)))
      order by q.created_at desc limit 1))) || sbs_look_mail(p_me, v_looks);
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
  return jsonb_build_object('ok', true, 'member', sbs_person(a.id) || jsonb_build_object(
    'since', a.created_at, 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

-- A school is a member's own word, and it opens pages kept for that school. So it takes months, not minutes, to try them all.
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
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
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

-- ---------------------------------------------------------------------
-- What is written on a student's page.
-- ---------------------------------------------------------------------

-- Whether text holds a phone number, an email address or a link.
create function sbs_reach(t text) returns boolean language sql immutable as $$
  select t ~ '[^[:space:]@]+@[^[:space:]@]+\.[[:alpha:]]{2,}' or t ~* '(https?://|www\.)' or t ~* '\m[a-z0-9-]+\.(com|net|org|co|me|io|app|tv|gg|us|link|ly)\M'
    or t ~ '(^|[^0-9])(\+?1[ .-]?)?\(?[0-9]{3}\)?[ .-]*[0-9]{3}[ .-]*[0-9]{4}([^0-9]|$)'
$$;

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

create or replace function sbs_recommend(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_rel text := p ->> 'relation';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  if not sbs_may_refer(p_me, s.id) then return sbs_no('by_link'); end if;
  if v_rel is null or v_rel not in ('hired', 'friend', 'neighbor', 'coach', 'other') then return sbs_no('relation'); end if;
  if sbs_reach(sbs_txt(p, 'note', 300)) then return sbs_no('reach'); end if;
  if exists (select 1 from audit_log where action = 'drop_referral' and detail ->> 'sitter' = s.id and detail ->> 'author' = p_me) then return sbs_no('not_found'); end if;
  insert into recommendations (sitter_id, author_id, relation, note)
  values (s.id, p_me, v_rel, sbs_txt(p, 'note', 300))
  on conflict (sitter_id, author_id) do update set relation = excluded.relation, note = excluded.note;
  return jsonb_build_object('ok', true);
end $$;

-- A parent takes a referral off their student's page. Its writer cannot put another there.
create function sbs_drop_referral(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r recommendations;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from recommendations x where x.id = sbs_key(p ->> 'id') and exists (select 1 from sitters s where s.id = x.sitter_id and s.account_id = p_me) returning * into r;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'drop_referral', jsonb_build_object('sitter', r.sitter_id, 'author', r.author_id));
  return jsonb_build_object('ok', true);
end $$;

-- Blocking takes their words off each other's students too.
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
  with gone as (
    update requests q set status = 'canceled', change = null
    where p_me in (q.from_id, q.to_id) and v_other in (q.from_id, q.to_id) and q.status in ('sent', 'accepted') and not sbs_over(q) returning q.*)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from (select distinct on (coalesce(g.series, g.id)) sbs_tell(p_me, g::requests, 'canceled') as m from gone g order by coalesce(g.series, g.id), g.day) x where x.m is not null;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

-- ---------------------------------------------------------------------
-- Signing in.
-- ---------------------------------------------------------------------

-- Counts a code typed for an address, and says whether it may be tried.
-- Ten in a quarter of an hour, right or wrong. The link in the email is not counted.
create function sbs_try(p_email text) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := md5(lower(btrim(coalesce(p_email, ''))));
begin
  perform pg_advisory_xact_lock(hashtext('try' || v_key));
  if (select count(*) from audit_log where actor_id = v_key and action = 'try_code' and created_at > now() - interval '15 minutes') >= 10 then return false; end if;
  insert into audit_log (actor_id, action) values (v_key, 'try_code');
  return true;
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
  if v_sitter is not null and (select count(*) from link_visits where sitter_id = v_sitter and created_at > now() - interval '1 day') < 50 then
    insert into link_visits (sitter_id, email) values (v_sitter, e) on conflict do nothing;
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

-- Two answers at the same moment cannot both take a sitter for one time.
create or replace function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and to_id = p_me and status = 'sent';
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    perform pg_advisory_xact_lock(hashtext(r.sitter_id));
    if sbs_over(r) then return sbs_no('past'); end if;
    if sbs_guest(r.from_id) and not exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null) then
      return sbs_no('unconfirmed');
    end if;
    if sbs_taken(r.sitter_id, r.day, r.start_time, r.end_time, r.id) then return sbs_no('taken'); end if;
  end if;
  update requests q set decided_at = now(),
    status = case when v_accept and not sbs_over(q) and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id) then 'accepted' else 'declined' end
  where q.status = 'sent' and (q.id = r.id or q.series = r.series);
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', sbs_tell(p_me, r, case when v_accept then 'accepted' else 'declined' end));
end $$;

create or replace function sbs_answer_change(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_accept boolean := sbs_bool(p, 'accept');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status = 'accepted' and change is not null;
  if not found or (v_accept and r.change ->> 'by' = p_me) then return sbs_no('not_found'); end if;
  if v_accept then
    perform pg_advisory_xact_lock(hashtext(r.sitter_id));
    if (r.change ->> 'day')::date < current_date then return sbs_no('past'); end if;
    if sbs_taken(r.sitter_id, (r.change ->> 'day')::date, (r.change ->> 'start')::time, (r.change ->> 'end')::time, r.id) then return sbs_no('taken'); end if;
    update requests set day = (r.change ->> 'day')::date, start_time = (r.change ->> 'start')::time, end_time = (r.change ->> 'end')::time, change = null, reminded_at = null
    where id = r.id returning * into r;
  else
    update requests set change = null where id = r.id;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, '_mail', case when v_accept then sbs_tell(p_me, r, 'changed') when r.change ->> 'by' <> p_me then sbs_tell(p_me, r, 'kept') end);
end $$;

-- A phone number is shown from accepting until 30 days after the sit.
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
    update requests set from_read_at = now() where id = coalesce(r.series, r.id);
  else
    update requests set to_read_at = now() where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(v_other), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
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
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'signed', m.signed, 'body', m.body,
      'at', m.created_at) order by m.created_at), '[]'::jsonb) from messages m where m.request_id = coalesce(r.series, r.id))));
end $$;

create or replace function sbs_daily(p_now timestamptz default now()) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_today date := (p_now at time zone 'utc')::date;
  v_mail jsonb := '[]';
  v_more jsonb;
begin
  -- A week after a sit, or once it is off, where it was and what the sitter was told are emptied.
  update requests set address = '', info = '{}'
  where (address <> '' or info <> '{}') and (status in ('declined', 'canceled') or sbs_ends(requests) < p_now at time zone 'utc' - interval '7 days');
  -- What someone wrote on Join and never came back for, counts nobody needs, and second parents who never came.
  delete from join_requests where created_at < p_now - interval '7 days';
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'match_contacts', 'add_school', 'add_partner');
  delete from partners where agreed_at is null and created_at < p_now - interval '14 days';
  if extract(hour from p_now at time zone 'utc') < 15 then return '[]'; end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_more from (select sbs_tell(d.to_id, d::requests, 'after') as m from due d) x where x.m is not null;
  return v_mail || v_more;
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

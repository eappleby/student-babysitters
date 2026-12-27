-- A family's kids are kept once, with the month they were born, so nobody
-- types their ages again. A sitter can be found by their parent's name.
-- The admin can approve everyone waiting at a school together. See ADR 26.

alter table accounts add column kids jsonb not null default '[]';
-- What was written about kids until now stays, with the rest of the house info.
update accounts set sit_info = (sit_info - 'kids') || jsonb_build_object('other', left(btrim('Kids: ' || (sit_info ->> 'kids') || E'\n' || coalesce(sit_info ->> 'other', '')), 1000))
where coalesce(sit_info ->> 'kids', '') <> '';

-- Whole months from a birth month such as 2019-04 to a day.
create function sbs_months(p_born text, p_day date) returns int language sql immutable set search_path = public, pg_temp as $$
  select (extract(year from p_day)::int - left(p_born, 4)::int) * 12 + extract(month from p_day)::int - right(p_born, 2)::int
$$;

create function sbs_age_group(p_born text, p_day date) returns text language sql immutable set search_path = public, pg_temp as $$
  select case when m < 12 then 'infant' when m < 36 then 'toddler' when m < 60 then 'preschool' when m < 96 then 'school' else 'older' end from sbs_months(p_born, p_day) m
$$;

-- The kids named by p_ids as a sitter needs them on a day, such as Sam, 7. Never when they were born.
create function sbs_kids_say(p_kids jsonb, p_ids jsonb, p_day date) returns text language sql immutable set search_path = public, pg_temp as $$
  select coalesce(string_agg((k ->> 'name') || ', ' || case when m < 24 then greatest(m, 0) || case when m = 1 then ' month' else ' months' end else (m / 12)::text end, E'\n' order by m desc, k ->> 'name'), '')
  from jsonb_array_elements(p_kids) k, sbs_months(k ->> 'born', p_day) m where p_ids ? (k ->> 'id')
$$;

create function sbs_save_kids(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_id text := p ->> 'id';
  v_name text := sbs_line(p, 'name', 40);
  v_born text := p ->> 'born';
  v_kid jsonb;
begin
  -- One at a time, so two parents with the page open do not undo each other.
  select * into a from accounts where id = p_me and status = 'active' for update;
  if not found then return sbs_no('signed_out'); end if;
  if v_id is not null and not exists (select 1 from jsonb_array_elements(a.kids) x where x ->> 'id' = v_id) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'remove') then
    if v_id is null then return sbs_no('not_found'); end if;
    update accounts set kids = (select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(a.kids) with ordinality t(x, n) where x ->> 'id' <> v_id) where id = p_me;
  else
    if v_name = '' then return sbs_no('name'); end if;
    if coalesce(v_born, '') !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return sbs_no('born'); end if;
    if sbs_months(v_born, sbs_today()) not between 0 and 215 then return sbs_no('born'); end if;
    if v_id is null and jsonb_array_length(a.kids) >= 8 then return sbs_no('many_kids'); end if;
    v_kid := jsonb_build_object('id', coalesce(v_id, sbs_id('kidd')), 'name', v_name, 'born', v_born, 'usual', sbs_bool(p, 'usual'));
    update accounts set kids = case when v_id is null then a.kids || v_kid
      else (select jsonb_agg(case when x ->> 'id' = v_id then v_kid else x end order by n) from jsonb_array_elements(a.kids) with ordinality t(x, n)) end where id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'kids', (select kids from accounts where id = p_me));
end $$;

-- Whether what was typed is a name. A first name may be started, and a last name
-- has to be typed whole or as its initial, so a search never tells one that is held back.
create function sbs_is_named(p_name text, p_typed text) returns boolean language sql immutable set search_path = public, pg_temp as $$
  with n as (select w, i, count(*) over () as c from unnest(regexp_split_to_array(lower(btrim(p_name)), '\s+')) with ordinality u(w, i)),
    t as (select distinct w from regexp_split_to_table(lower(btrim(translate(p_typed, '.,', '  '))), '\s+') w where w <> '')
  select exists (select 1 from t where length(w) > 1)
    and not exists (select 1 from t where not exists (select 1 from n where n.w = t.w or (n.i = 1 and length(t.w) > 1 and left(n.w, length(t.w)) = t.w) or (n.i = n.c and n.c > 1 and left(n.w, 1) = t.w)))
$$;

-- The second parent on an account, who may be the one people know.
create function sbs_second(p_me text, p_id text) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select case when sbs_open_to(p_me, p_id) then name else sbs_short(name) end from partners where account_id = p_id and agreed_at is not null), '')
$$;

create or replace function sbs_info(p jsonb) returns jsonb language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object('contact', sbs_txt(p, 'contact', 600), 'wifi', sbs_line(p, 'wifi', 80), 'wifi_password', sbs_line(p, 'wifi_password', 80),
    'health', sbs_txt(p, 'health', 600), 'routine', sbs_txt(p, 'routine', 600), 'other', sbs_txt(p, 'other', 1000))
$$;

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
    'parent', sbs_person(p_me, s.account_id), 'second', sbs_second(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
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
  v_parent text := sbs_line(p, 'parent', 80);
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
        -- Someone they know from school, wherever they live.
        and (v_parent = '' or exists (select 1 from accounts a where a.id = s.account_id and sbs_is_named(a.name, v_parent))
          or exists (select 1 from partners x where x.account_id = s.account_id and x.agreed_at is not null and sbs_is_named(x.name, v_parent)))
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and (sbs_knows(p_me, s.account_id)
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'kids', a.kids, 'welcomed', a.welcomed_at is not null,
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
  v_kids int;
  v_mine jsonb := case when jsonb_typeof(p -> 'kid_ids') = 'array' then p -> 'kid_ids' else '[]' end;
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
  -- Their own kids are counted at the age they will be. One the other parent has removed since is asked about again.
  if (select count(*) from jsonb_array_elements(me.kids) k where v_mine ? (k ->> 'id')) <> jsonb_array_length(v_mine) then return sbs_no('kids'); end if;
  select coalesce(jsonb_object_agg(g, n), '{}'::jsonb), coalesce(sum(n), 0) into v_who, v_kids from (select g, sum(c)::int as n
    from (select key as g, value::int as c from jsonb_each_text(v_who) union all select sbs_age_group(k ->> 'born', coalesce(v_day, sbs_today())), 1 from jsonb_array_elements(me.kids) k where v_mine ? (k ->> 'id')) x group by g) y;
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
    insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, state_by, series, address, area, info)
    values (s.id, s.first_name, p_me, s.account_id, v_day + 7 * i, v_start, v_end, v_kids,
      v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
      s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me, v_first,
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80), case when v_mine = '[]' then '{}'::jsonb else jsonb_build_object('kids', v_mine) end)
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

create or replace function sbs_set_sit(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and from_id = p_me and status in ('sent', 'accepted');
  if not found then return sbs_no('not_found'); end if;
  if sbs_over(r) then return sbs_no('past'); end if;
  update requests q set address = sbs_line(p, 'address', 200), area = sbs_line(p, 'area', 80), info = info || jsonb_build_object('note', sbs_txt(p, 'note', 2000))
  where q.id = r.id;
  if r.status = 'accepted' then perform sbs_touch(p_me, r); end if;
  return jsonb_build_object('ok', true);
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
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'note', sbs_txt(r.info, 'note', 2000), 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids', '[]'), r.day)) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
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
    'offers', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(f.account_id), 'school_id', f.school_id,
        'school', (select name from schools where id = f.school_id)) order by f.created_at), '[]'::jsonb)
      from lead_offers f join accounts a on a.id = f.account_id where f.declined_at is null and a.status = 'active'),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id,
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'waiting', a.by_link, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip,
        'leads', (select coalesce(jsonb_agg(sbs_person(l.account_id) order by l.created_at), '[]'::jsonb) from school_leads l where l.school_id = s.id),
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s where not s.pending));
end $$;

create or replace function sbs_admin_approve(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_mail jsonb := '[]';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- One, or the people of a school together. Any already let in are passed over.
  for v_id in select distinct sbs_key(x) from jsonb_array_elements_text(case when jsonb_typeof(p -> 'ids') = 'array' then p -> 'ids' else jsonb_build_array(p ->> 'id') end) x limit 10 loop
    if not coalesce(sbs_active(v_id) and sbs_guest(v_id), false) then continue; end if;
    perform sbs_bring_in(p_me, v_id);
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_approve', jsonb_build_object('account', v_id));
    v_mail := v_mail || sbs_approved_mail(p_me, v_id);
  end loop;
  if v_mail = '[]' then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'approved', jsonb_array_length(v_mail), '_mail', v_mail);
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

-- Any family nearby may ask to book, and the student's parent answers. A family one degree away, which a parent known
-- to both vouches for, sees the whole page. One with no connection asks from the short page, and by default the
-- student's parent comes along the first time. See ADR 56.

alter table sitters add column strangers text not null default 'with_adult' check (strangers in ('with_adult', 'any', 'none'));
-- Whether it was asked with no connection between the two, and whether a parent comes along because of that.
alter table requests add column stranger boolean not null default false, add column with_adult boolean not null default false;

-- How many parents the first has said they know who say they know the second. The second cannot add to it alone.
create function sbs_mutual(p_owner text, p_viewer text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from accounts c
  where p_owner <> p_viewer and c.status = 'active' and c.id not in (p_owner, p_viewer)
    and c.id in (select other_id from connections where account_id = p_owner union select account_id from invitations where inviter_id = p_owner and account_id is not null and not by_admin
      union select case when r.from_id = p_owner then r.to_id else r.from_id end from requests r where p_owner in (r.from_id, r.to_id) and r.status = 'accepted' and r.day <= sbs_today())
    and sbs_trusts(p_owner, c.id) and sbs_trusts(c.id, p_viewer) and not sbs_blocked(p_owner, c.id) and not sbs_blocked(p_viewer, c.id)
$$;

create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and (sbs_trusts(s.account_id, p_me)
        -- One degree away, for a page they may find.
        or (sbs_lists(p_me, s) and sbs_mutual(s.account_id, p_me) > 0)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        -- Their parent asked for a referral.
        or exists (select 1 from referral_asks r where r.sitter_id = s.id and r.account_id = p_me and r.declined_at is null)
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and (q.status = 'accepted' or (q.status = 'sent' and not q.stranger)))))
$$;

create or replace function sbs_tie(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('known', p_me <> p_other and sbs_knows(p_me, p_other),
    -- Said by a tap, which can be taken back. An invitation cannot.
    'tapped', exists (select 1 from connections where account_id = p_me and other_id = p_other), 'class', sbs_class_say(p_me, p_other), 'parents', sbs_known_at(p_me, p_other), 'mutual', sbs_mutual(p_other, p_me))
$$;

create or replace function sbs_brief(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'limited', true, 'mine', false, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'strangers', s.strangers, 'training', to_jsonb(s.training), 'helps', to_jsonb(s.helps),
    'parent', (select jsonb_build_object('id', a.id, 'name', sbs_short(a.name)) from accounts a where a.id = s.account_id),
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status = 'sent' and not sbs_over(q) order by q.created_at desc limit 1),
    'known', sbs_knows(p_me, s.account_id), 'tie', sbs_tie(p_me, s.account_id), 'hired_at', sbs_hired_at(p_me, s))
$$;

-- A student as one of the two parents in a request may know them: by name, or as Dana R.'s 9th grader until a family with no connection is accepted.
create function sbs_called(p_me text, r requests) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when r.stranger and r.from_id = p_me and r.status <> 'accepted' and not exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s))
    then (select sbs_short(a.name) from accounts a where a.id = r.to_id) || '''s ' || coalesce((select g || 'th grader' from (select 12 - (s.class_year - sbs_school_year()) as g from sitters s where s.id = r.sitter_id) x), 'student')
    else r.sitter_name end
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
  v_strangers text;
  v_zips text[];
  v_ages text[];
  v_training text[];
  v_helps text[];
  v_steps text[];
  v_on jsonb;
  v_other jsonb;
  v_kid text;
  v_year int;
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'id' is not null then
    select * into old from sitters where id = v_id and account_id = p_me;
    if not found then return sbs_no('not_found'); end if;
    p := jsonb_build_object('first_name', old.first_name, 'grade', 12 - (old.class_year - sbs_school_year()), 'rate', old.rate,
      'rate_extra', old.rate_extra, 'max_kids', old.max_kids, 'travel_miles', old.travel_miles, 'draft', old.draft, 'level', old.level,
      'parent_is', case when v_second then old.partner_is else old.parent_is end, 'avatar', old.avatar, 'color', old.color, 'pronouns', old.pronouns, 'visible_to', old.visible_to, 'strangers', old.strangers,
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
  v_strangers := case when p ->> 'strangers' in ('any', 'none') then p ->> 'strangers' else 'with_adult' end;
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
      about, ages, max_kids, training, training_on, training_other, helps, skills, needs_ride, paused, visible_to, strangers, parent_is, partner_is, draft, steps)
    values (v_kid, p_me, v_first, sbs_school_year() + 12 - v_grade, v_level, v_rate, v_extra, v_miles, v_zips, v_avatar, v_color,
      v_pronouns, sbs_txt(p, 'about', 600), v_ages, v_kids, v_training, v_on, v_other, v_helps, sbs_line(p, 'skills', 200),
      sbs_bool(p, 'needs_ride'), sbs_bool(p, 'paused'), v_visible, v_strangers, case when v_second then 'parent' else v_parent end, case when v_second then v_parent else '' end, v_draft, v_steps)
    returning id into v_id;
  else
    update sitters set kid_id = v_kid, first_name = v_first, class_year = sbs_school_year() + 12 - v_grade, level = v_level, rate = v_rate,
      rate_extra = v_extra, travel_miles = v_miles, zips = v_zips, avatar = v_avatar, color = v_color, pronouns = v_pronouns,
      about = sbs_txt(p, 'about', 600), ages = v_ages, max_kids = v_kids, training = v_training, training_on = v_on, training_other = v_other, helps = v_helps,
      skills = sbs_line(p, 'skills', 200), needs_ride = sbs_bool(p, 'needs_ride'), paused = sbs_bool(p, 'paused'),
      visible_to = v_visible, strangers = v_strangers, parent_is = case when v_second then parent_is else v_parent end, partner_is = case when v_second then v_parent else partner_is end, draft = v_draft, steps = v_steps,
      updated_at = now()
    where id = v_id and account_id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function sbs_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, s) || jsonb_build_object('parent_is', case when sbs_owner(p_me, p) then s.parent_is else s.partner_is end, 'travel_miles', s.travel_miles,
      'zips', to_jsonb(s.zips), 'hours', s.hours, 'visible_to', s.visible_to, 'strangers', s.strangers, 'steps', to_jsonb(s.steps), 'kid_id', s.kid_id,
      'school', (select h.name from accounts a, jsonb_array_elements(a.kids) k join schools h on h.id = k ->> 'school_id' where a.id = p_me and k ->> 'id' = s.kid_id),
      'days', (select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'off', x.off,
          'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
        from sitter_days x where x.sitter_id = s.id and x.day >= sbs_today()),
      'booked', (select coalesce(jsonb_agg(q.day order by q.day), '[]'::jsonb) from requests q
        where q.sitter_id = s.id and q.status = 'accepted' and q.day >= sbs_today())) order by s.created_at), '[]'::jsonb)
    from sitters s where s.account_id = p_me));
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
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found then return sbs_no('not_found'); end if;
  v_stranger := not sbs_sees(p_me, s);
  if v_stranger and (s.strangers = 'none' or not sbs_lists(p_me, s)) then return sbs_no('not_found'); end if;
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
    if (select count(*) from requests where from_id = p_me and to_id = s.account_id and stranger and created_at > now() - interval '30 days') >= 3 then return sbs_no('asked'); end if;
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
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80), v_stranger, v_stranger and s.strangers = 'with_adult')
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
    if not exists (select 1 from requests q where q.status = 'sent' and (q.id = r.id or q.series = r.series) and not sbs_over(q)
      and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id)) then return sbs_no('taken'); end if;
  end if;
  update requests q set decided_at = now(), to_by = p ->> '_by',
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
  else
    update requests set change = jsonb_build_object('by', p_me, 'day', v_day, 'start', to_char(v_start, 'HH24:MI'), 'end', to_char(v_end, 'HH24:MI'), 'until', sbs_answer_by(r, v_day, v_start)) where id = r.id and status = 'accepted';
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'asked', r.status = 'accepted', '_mail', sbs_tell(p_me, r, case when r.status = 'accepted' then 'change' else 'changed' end));
end $$;

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r.r), 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', case when r.from_id = p_me then sbs_person_as(p_me, r.to_id, r.to_by) else sbs_person_as(p_me, r.from_id, r.from_by) end,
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

create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'from_id', p_me, 'sitter', case when r.sitter_name = '' then '' else sbs_called(o.id, r) end, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    -- The time to answer by is said by the clock where the sit is.
    'change', case when p_kind in ('change', 'change_no', 'lapsed') then (select c - 'by' || jsonb_build_object('until', to_char((c ->> 'until')::timestamptz at time zone sbs_zone(r), 'YYYY-MM-DD HH24:MI'))
      from (select coalesce((select q.change from requests q where q.id = r.id), r.change) as c) x) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id and q.status in ('sent', 'accepted') and not sbs_over(q)),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.status = 'active'
$$;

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
    'unconfirmed', sbs_newcomer(v_other) and not sbs_trusts(p_me, v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me)
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null and v.declined_at is null),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r), 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from requests r left join sitters s on s.id = r.sitter_id where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) and r.status in ('sent', 'accepted') and not sbs_over(r)),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, case when r.sitter_name = '' then '' else sbs_called(p_me, r) end as sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) order by m.created_at desc limit 500) m)));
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
    -- What came with the request is shown here, so it has been read.
    update requests set from_seen_at = now(), from_read_at = greatest(from_read_at, created_at) where id = coalesce(r.series, r.id);
  else
    update requests set to_seen_at = now(), to_read_at = greatest(to_read_at, created_at) where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', sbs_called(p_me, r), 'stranger', r.stranger, 'with_adult', r.with_adult,
    -- For the parent answering: whether the hours are usual, and what there is to know of who asks.
    'usual', case when r.to_id = p_me and r.status = 'sent' then (select sbs_fits(s, r.day, r.start_time, r.end_time, r.id) from sitters s where s.id = r.sitter_id) end,
    'about', case when r.to_id = p_me then (select jsonb_build_object('since', a.created_at,
        'hired', (select count(*) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'schools', (select coalesce(jsonb_agg(h.name order by h.name), '[]'::jsonb) from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id where m.account_id = p_me and t.account_id = a.id))
      from accounts a where a.id = r.from_id) end, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person_as(p_me, v_other, v_by), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me and sbs_called(p_me, r) = r.sitter_name),
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again,
    'feedback_note', r.feedback_note,
    -- Whether the parent who hired could still write a referral.
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
      and not exists (select 1 from audit_log l where l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id and l.detail ->> 'author' = p_me)),
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', sbs_tie(p_me, v_other) || jsonb_build_object('mutual', sbs_mutual(r.to_id, r.from_id), 'says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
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
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), ''))
    -- Phone numbers are shared once the request is accepted, and not before.
    || case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30) then sbs_numbers(p_me, v_other, v_by) else jsonb_build_object('phone', '', 'second', null) end);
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

-- With a family the student's own do not know, a parent comes along. That is no longer a setting, and who may ask is who sees the page. See ADR 65.

create or replace function sbs_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, s) || jsonb_build_object('parent_is', case when sbs_owner(p_me, p) then s.parent_is else s.partner_is end, 'travel_miles', s.travel_miles,
      'zips', to_jsonb(s.zips), 'hours', s.hours, 'visible_to', s.visible_to, 'steps', to_jsonb(s.steps), 'kid_id', s.kid_id,
      'school', (select h.name from accounts a, jsonb_array_elements(a.kids) k join schools h on h.id = k ->> 'school_id' where a.id = p_me and k ->> 'id' = s.kid_id),
      'days', (select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'off', x.off,
          'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
        from sitter_days x where x.sitter_id = s.id and x.day >= sbs_today()),
      'booked', (select coalesce(jsonb_agg(q.day order by q.day), '[]'::jsonb) from requests q
        where q.sitter_id = s.id and q.status = 'accepted' and q.day >= sbs_today())) order by s.created_at), '[]'::jsonb)
    from sitters s where s.account_id = p_me));
end $$;

create or replace function sbs_brief(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'limited', true, 'mine', false, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training), 'helps', to_jsonb(s.helps),
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status = 'sent' and not sbs_over(q) order by q.created_at desc limit 1),
    -- Nothing here may differ by what the reader has said about a parent they can name.
    'tie', jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null, 'mutual', 0), 'hired_at', sbs_hired_at(p_me, s))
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
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80), v_stranger, v_stranger)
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
  v_second boolean := exists (select 1 from partners where account_id = p_me and email = p ->> '_by');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'id' is not null then
    select * into old from sitters where id = v_id and account_id = p_me;
    if not found then return sbs_no('not_found'); end if;
    p := jsonb_build_object('first_name', old.first_name, 'grade', 12 - (old.class_year - sbs_school_year()), 'rate', old.rate,
      'rate_extra', old.rate_extra, 'max_kids', old.max_kids, 'travel_miles', old.travel_miles, 'draft', old.draft, 'level', old.level,
      'parent_is', case when v_second then old.partner_is else old.parent_is end, 'avatar', old.avatar, 'color', old.color, 'pronouns', old.pronouns, 'visible_to', old.visible_to,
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
      about, ages, max_kids, training, training_on, training_other, helps, skills, needs_ride, paused, visible_to, parent_is, partner_is, draft, steps)
    values (v_kid, p_me, v_first, sbs_school_year() + 12 - v_grade, v_level, v_rate, v_extra, v_miles, v_zips, v_avatar, v_color,
      v_pronouns, sbs_txt(p, 'about', 600), v_ages, v_kids, v_training, v_on, v_other, v_helps, sbs_line(p, 'skills', 200),
      sbs_bool(p, 'needs_ride'), sbs_bool(p, 'paused'), v_visible, case when v_second then 'parent' else v_parent end, case when v_second then v_parent else '' end, v_draft, v_steps)
    returning id into v_id;
  else
    update sitters set kid_id = v_kid, first_name = v_first, class_year = sbs_school_year() + 12 - v_grade, level = v_level, rate = v_rate,
      rate_extra = v_extra, travel_miles = v_miles, zips = v_zips, avatar = v_avatar, color = v_color, pronouns = v_pronouns,
      about = sbs_txt(p, 'about', 600), ages = v_ages, max_kids = v_kids, training = v_training, training_on = v_on, training_other = v_other, helps = v_helps,
      skills = sbs_line(p, 'skills', 200), needs_ride = sbs_bool(p, 'needs_ride'), paused = sbs_bool(p, 'paused'),
      visible_to = v_visible, parent_is = case when v_second then parent_is else v_parent end, partner_is = case when v_second then v_parent else partner_is end, draft = v_draft, steps = v_steps,
      updated_at = now()
    where id = v_id and account_id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

alter table sitters drop column strangers;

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

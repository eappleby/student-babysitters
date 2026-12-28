-- Nobody waits to be let in. A family sees the whole page of a student whose parent knows them, and of any other
-- nearby only the grade, the kind of sitter, the price and about how far. A school counts from the moment it is added,
-- and the admin corrects, merges or removes it after. See ADR 55.

alter table accounts rename column by_link to newcomer;
comment on column accounts.newcomer is 'Nobody who was here before them has said they know them yet.';
update schools set pending = false;
drop function sbs_admin_approve(text, jsonb);
drop function sbs_approved_mail(text, text);
drop function sbs_admin_decide_school(text, jsonb);
drop function sbs_guest(text);

create function sbs_newcomer(p_me text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select newcomer from accounts where id = p_me), true)
$$;

-- The whole page: their own, or its parent knows them, sent them its link, asked them for a referral or has a request of theirs.

create or replace function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and (sbs_trusts(s.account_id, p_me)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        -- Their parent asked for a referral.
        or exists (select 1 from referral_asks r where r.sitter_id = s.id and r.account_id = p_me and r.declined_at is null)
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

-- A page they may know is there without seeing whose it is, unless its parent said they do not know them.
create function sbs_lists(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id <> p_me and not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
    and not exists (select 1 from link_visits v join sitters t on t.id = v.sitter_id where t.account_id = s.account_id and v.account_id = p_me and v.declined_at is not null)
    and (s.visible_to = 'everyone' or (s.visible_to = 'school' and exists (
      select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
      where mine.account_id = p_me and theirs.account_id = s.account_id)))
$$;

-- What anyone nearby sees of a student: no name, school or words of theirs, and the parent as Dana R.
create function sbs_brief(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'limited', true, 'mine', false, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training), 'helps', to_jsonb(s.helps),
    'parent', (select jsonb_build_object('id', a.id, 'name', sbs_short(a.name)) from accounts a where a.id = s.account_id),
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'known', sbs_knows(p_me, s.account_id), 'tie', sbs_tie(p_me, s.account_id), 'hired_at', sbs_hired_at(p_me, s))
$$;

create function sbs_shown(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_sees(p_me, s) then sbs_card(p_me, s) else sbs_brief(p_me, s) end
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
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids,
    'says', (select count(*) from sbs_says(p_me)),
    -- Parents in the same grades, for someone who has not said they know anyone.
    'to_know', case when exists (select 1 from connections where account_id = p_me) then 0 else (select count(distinct id) from sbs_classes(p_me)) end, 'sitters', (
    select coalesce(jsonb_agg(sbs_shown(p_me, x) || jsonb_build_object(
        'away', sbs_away(x, p_me, v_lat, v_lng),
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- When they are free on the date searched: the stretch that holds the times asked for, or the longest.
        'free', case when v_day is not null and sbs_sees(p_me, x) then (select jsonb_build_array(sbs_clock(lower(f)), sbs_clock(upper(f))) from unnest(sbs_free(x, v_day)) f
          order by coalesce(f @> sbs_stretch(v_start, v_end), false) desc, upper(f) - lower(f) desc limit 1) end) order by x.first_name), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and (sbs_sees(p_me, s) or (sbs_lists(p_me, s) and not sbs_bool(p, 'saved'))) and s.max_kids >= v_kids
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
  if not found then return sbs_no('not_found'); end if;
  if not sbs_sees(p_me, s) then
    if not sbs_lists(p_me, s) then return sbs_no('not_found'); end if;
    return jsonb_build_object('ok', true, 'sitter', sbs_brief(p_me, s) || jsonb_build_object('away', sbs_away(s, p_me, null, null))) || sbs_look_mail(p_me, v_looks);
  end if;
  return jsonb_build_object('ok', true, 'sitter', sbs_card(p_me, s) || jsonb_build_object(
    'since', (select created_at from accounts where id = s.account_id),
    -- How many times the viewer has hired them.
    'hired', (select count(*) from requests q where q.sitter_id = s.id and q.from_id = p_me
      and q.status = 'accepted' and q.day <= sbs_today()),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    'ride', case when s.account_id <> p_me then sbs_ride(s, v_lat, v_lng) end,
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
    'since', a.created_at, 'tie', sbs_tie(p_me, a.id), 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(p_me, a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_shown(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and (sbs_sees(p_me, s) or sbs_lists(p_me, s)))));
end $$;

create or replace function sbs_trusts(p_owner text, p_viewer text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  -- They said so, invited them, or a booking between the two has happened.
  select exists (select 1 from connections where account_id = p_owner and other_id = p_viewer)
    or exists (select 1 from invitations where inviter_id = p_owner and account_id = p_viewer and not by_admin)
    or exists (select 1 from requests r where (r.from_id, r.to_id) in ((p_owner, p_viewer), (p_viewer, p_owner)) and r.status = 'accepted' and r.day <= sbs_today() and sbs_over(r))
$$;

create or replace function sbs_knows(p_me text, p_other text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_trusts(p_me, p_other)
$$;

-- Tells a family that another says they know them, or, when they had said so first, that it goes both ways.
create function sbs_says_mail(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', 'says', 'to', o.email, 'from', me.name, 'from_id', me.id,
      'back', exists (select 1 from connections where account_id = p_other and other_id = p_me) or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = p_other and s.account_id = p_me),
      'opens', exists (select 1 from sitters s where s.account_id = p_other and not s.draft), 'sitters', (select count(*) from sitters s where s.account_id = p_me and sbs_sees(p_other, s)))
    || (select w from sbs_why(p_other, p_me) w)
  from accounts me, accounts o where me.id = p_me and o.id = p_other and me.name <> ''
$$;

create or replace function sbs_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb;
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_other = p_me then return sbs_no('self'); end if;
  if not coalesce(sbs_active(v_other), false) or sbs_blocked(p_me, v_other) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'on') then
    if (select count(*) from connections where account_id = p_me and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 30 else 100 end) then return sbs_no('slow_down'); end if;
    v_mail := sbs_say_known(p_me, v_other);
  else
    delete from connections where account_id = p_me and other_id = v_other;
  end if;
  return jsonb_build_object('ok', true, '_mail', v_mail);
end $$;

-- Who says they know the reader, or invited them, and has not been answered.
create or replace function sbs_says(p_me text) returns table (id text, at timestamptz) language sql stable security definer set search_path = public, pg_temp as $$
  select a.id, c.at from (select account_id, max(created_at) as at from (
      select account_id, created_at from connections where other_id = p_me
      union all select inviter_id, created_at from invitations where account_id = p_me and not by_admin) y group by account_id) c join accounts a on a.id = c.account_id
  where a.status = 'active' and not sbs_blocked(p_me, a.id) and not sbs_knows(p_me, a.id)
$$;

create or replace function sbs_classes(p_me text, p_other text default null) returns table (id text, school_id text, school text, grade int) language sql stable security definer set search_path = public, pg_temp as $$
  select t.account_id, s.id, s.name, sbs_school_year() + 12 - y
  from accounts me join account_schools m on m.account_id = me.id join account_schools t on t.school_id = m.school_id and t.account_id <> me.id
    join accounts a on a.id = t.account_id join schools s on s.id = m.school_id, unnest(m.class_years) y
  where me.id = p_me and (p_other is null or t.account_id = p_other) and y = any (t.class_years) and y >= sbs_school_year()
    and a.status = 'active' and not sbs_blocked(p_me, a.id)
$$;

create or replace function sbs_classmates(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  return jsonb_build_object('ok', true, 'says', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) || sbs_why(p_me, x.id) order by x.at desc, x.id), '[]'::jsonb) from (select * from sbs_says(p_me) order by at desc, id limit 100) x), 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) order by sbs_named(p_me, x.id), x.id), '[]'::jsonb)
    from (select distinct id from sbs_classes(p_me) where id not in (select y.id from sbs_says(p_me) y) order by id limit 300) x)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_known_at(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('school', s.name, 'count', count(*))
  from account_schools m join schools s on s.id = m.school_id join account_schools t on t.school_id = m.school_id
    join accounts a on a.id = t.account_id and a.status = 'active' and not a.newcomer
  where m.account_id = p_me and p_me <> p_other and a.id not in (p_me, p_other)
    and a.id in (select sbs_circle(p_other)) and not sbs_blocked(p_other, a.id)
  group by s.id, s.name order by count(*) desc, s.name, s.id limit 1
$$;

create or replace function sbs_hired_at(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('school', h.name, 'count', count(*))
  from account_schools m join schools h on h.id = m.school_id join account_schools t on t.school_id = m.school_id
    join accounts a on a.id = t.account_id and a.status = 'active' and not a.newcomer
  where m.account_id = p_me and s.account_id <> p_me and a.id not in (p_me, s.account_id) and not sbs_blocked(s.account_id, a.id)
    and exists (select 1 from requests r where r.sitter_id = s.id and r.from_id = a.id and r.status = 'accepted' and r.day <= sbs_today() and sbs_over(r))
  group by h.id, h.name order by count(*) desc, h.name, h.id limit 1
$$;

create or replace function sbs_away(s sitters, p_me text, p_lat double precision, p_lng double precision) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select round(sbs_miles(a.area_lat, a.area_lng, coalesce(p_lat, me.lat), coalesce(p_lng, me.lng)))::int from accounts a, accounts me
  where a.id = s.account_id and me.id = p_me and a.id <> me.id and a.area_lat is not null and coalesce(p_lat, me.lat) is not null and coalesce(p_lng, me.lng) is not null
$$;

create or replace function sbs_may_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me accounts;
  v_looks int;
  v_max int := case when sbs_bool(p, 'all') then 300 else 60 end;
  v_people jsonb;
  v_more boolean;
begin
  select * into me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id), 'tie', sbs_tie(p_me, x.id),
      'why', case x.rank when 0 then 'class' when 1 then 'school' else 'near' end, 'at', coalesce(x.class ->> 'school', x.school, ''), 'grade', (x.class ->> 'grade')::int)
      order by x.n) filter (where x.n <= v_max), '[]'::jsonb), count(*) > v_max
  into v_people, v_more
  from (select c.*, row_number() over (order by c.rank, (c.class ->> 'grade')::int, c.school, c.miles nulls last, c.name, c.id) as n
    from (select b.*, case when b.class is not null then 0 when b.school is not null then 1 else 2 end as rank
      from (select a.id, a.name,
          (select jsonb_build_object('school', k.school, 'grade', k.grade) from sbs_classes(p_me, a.id) k order by k.grade, k.school limit 1) as class,
          (select min(s.name) from account_schools m join account_schools t on t.school_id = m.school_id join schools s on s.id = m.school_id
            where m.account_id = p_me and t.account_id = a.id) as school,
          case when a.area_lat is not null and me.lat is not null then sbs_miles(a.area_lat, a.area_lng, me.lat, me.lng) end as miles
        from accounts a
        where a.id <> p_me and a.status = 'active' and a.welcomed_at is not null and not sbs_blocked(p_me, a.id) and not sbs_knows(p_me, a.id)
          and a.id not in (select y.id from sbs_says(p_me) y)) b) c
    where c.class is not null or c.school is not null or c.miles <= 1) x;
  return jsonb_build_object('ok', true, 'people', v_people, 'more', v_more) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_why(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('why', case when c.school is not null then 'class' when s.name is not null then 'school'
      when sbs_miles(a.area_lat, a.area_lng, me.lat, me.lng) <= 1 then 'near' else '' end,
    'at', coalesce(c.school, s.name, ''), 'grade', c.grade)
  from accounts me join accounts a on a.id = p_other
    left join lateral (select k.school, k.grade from sbs_classes(p_me, p_other) k order by k.grade, k.school limit 1) c on true
    left join lateral (select min(h.name) as name from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id
      where m.account_id = p_me and t.account_id = p_other) s on true
  where me.id = p_me
$$;

create or replace function sbs_full_name(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_open_to(p_me, p_id) or (not sbs_newcomer(p_me) and not coalesce((select initial_only from accounts where id = p_id), true))
$$;

create or replace function sbs_open_to(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select p_me = p_id or sbs_trusts(p_id, p_me)
    or exists (select 1 from invitations where (inviter_id, account_id) in ((p_me, p_id), (p_id, p_me)))
    -- Theirs once accepted, or theirs because they asked.
    or exists (select 1 from requests where from_id = p_me and to_id = p_id and status = 'accepted')
    or exists (select 1 from requests where from_id = p_id and to_id = p_me)
    or exists (select 1 from referral_asks r join sitters s on s.id = r.sitter_id where r.account_id = p_me and s.account_id = p_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id and a.newcomer where v.account_id = p_id and s.account_id = p_me)
$$;

create or replace function sbs_person(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', id, 'name', name, 'newcomer', newcomer) from accounts where id = p_id
$$;

create or replace function sbs_person(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', id, 'name', sbs_named(p_me, id), 'newcomer', newcomer) from accounts where id = p_id
$$;

create or replace function sbs_joined(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'sitters', x.sitters, 'avatar', x.face ->> 0, 'color', x.face ->> 1) order by x.at desc), '[]'::jsonb)
  from (select a.id, a.name, string_agg(s.first_name, ' and ' order by s.first_name) as sitters, max(v.created_at) as at,
      to_jsonb(string_to_array(min(s.avatar || ' ' || s.color), ' ')) as face
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.declined_at is null and v.confirmed_at is null and a.newcomer and not sbs_trusts(p_me, a.id) and not sbs_blocked(p_me, a.id) and a.status = 'active' and a.name <> '' group by a.id, a.name) x
$$;

-- Says that one family knows another. Someone a family that is known here knows is no longer new.
create function sbs_say_known(p_me text, p_other text) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into connections (account_id, other_id) values (p_me, p_other) on conflict do nothing;
  if not sbs_newcomer(p_me) then update accounts set newcomer = false where id = p_other and newcomer; end if;
  -- One email for each family, however often it is taken back and said again.
  if exists (select 1 from audit_log where actor_id = p_me and action = 'says' and detail ->> 'to' = p_other) then return null; end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'says', jsonb_build_object('to', p_other));
  return sbs_says_mail(p_me, p_other);
end $$;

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
  if sbs_newcomer(v_id) and sbs_bool(p, 'yes') then
    update link_visits v set confirmed_at = now(), declined_at = null from sitters s where s.id = v.sitter_id and s.account_id = p_me and v.account_id = v_id;
    v_mail := coalesce(sbs_say_known(p_me, v_id), v_mail);
  elsif sbs_newcomer(v_id) then
    update link_visits set declined_at = now() where account_id = v_id and sitter_id in (select id from sitters where account_id = p_me);
    v_ids := array(select id from requests where from_id = v_id and to_id = p_me and status = 'sent');
    update requests set status = 'declined', decided_at = now(), last_at = now(), state_at = now(), state_by = p_me, to_seen_at = now()
    where from_id = v_id and to_id = p_me and status in ('sent', 'chat');
    select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail from (select distinct on (coalesce(q.series, q.id)) sbs_tell(p_me, q::requests, 'declined') as m from requests q
      where q.id = any (v_ids) order by coalesce(q.series, q.id), q.day) x where x.m is not null;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), '_mail', v_mail);
end $$;

drop function sbs_bring_in(text, text);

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
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email or exists (select 1 from partners where account_id = p_me and email = v_email) then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= (case when v_me.newcomer then 10 else 100 end) then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where status = 'active' and (email = v_email or id in (select account_id from partners where email = v_email and agreed_at is not null)) and id <> p_me;
  if found then
    v_mail := sbs_say_known(p_me, v_there);
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there), '_mail', v_mail);
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name));
end $$;

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me, p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, case when sbs_newcomer(p_me) then 10 else 100 end - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', case when i.approved then '' else i.email end,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    -- Everyone they know, however it came about: said, invited, invited by, or a sit.
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'second', sbs_second(p_me, a.id),
        'tapped', exists (select 1 from connections c where c.account_id = p_me and c.other_id = a.id),
        'how', case when exists (select 1 from invitations i where i.inviter_id = p_me and i.account_id = a.id and not i.by_admin) then 'invited'
          when exists (select 1 from invitations i where i.inviter_id = a.id and i.account_id = p_me and not i.by_admin) then 'invited_by' else '' end) order by sbs_named(p_me, a.id), a.id), '[]'::jsonb)
      from accounts a where a.status = 'active' and not sbs_blocked(p_me, a.id) and sbs_knows(p_me, a.id)
        and a.id in (select other_id from connections where account_id = p_me union select sbs_circle(p_me))));
end $$;

create or replace function sbs_may_refer(p_me text, p_sitter text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not sbs_newcomer(p_me) or exists (select 1 from sitters s where s.id = p_sitter and sbs_trusts(s.account_id, p_me)) or exists (select 1 from referral_asks where sitter_id = p_sitter and account_id = p_me)
    or exists (select 1 from requests where sitter_id = p_sitter and from_id = p_me and status = 'accepted' and day <= sbs_today())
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
  if not sbs_may_refer(p_me, s.id) then return sbs_no('newcomer'); end if;
  if v_rel is null or v_rel not in ('hired', 'friend', 'neighbor', 'coach', 'other') then return sbs_no('relation'); end if;
  if sbs_reach(sbs_txt(p, 'note', 300)) then return sbs_no('reach'); end if;
  if exists (select 1 from audit_log where action = 'drop_referral' and detail ->> 'sitter' = s.id and detail ->> 'author' = p_me) then return sbs_no('not_found'); end if;
  insert into recommendations (sitter_id, author_id, relation, note)
  values (s.id, p_me, v_rel, sbs_txt(p, 'note', 300))
  on conflict (sitter_id, author_id) do update set relation = excluded.relation, note = excluded.note;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_message_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_to text := sbs_key(p ->> 'account_id');
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if sbs_txt(p, 'body', 2000) = '' then return sbs_no('body'); end if;
  if p ->> 'sitter_id' is not null then
    select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
    if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
    v_to := s.account_id;
  end if;
  if v_to = p_me then return sbs_no('self'); end if;
  if not sbs_active(v_to) then return sbs_no('not_found'); end if;
  if sbs_blocked(p_me, v_to) then return sbs_no('blocked'); end if;
  select id into v_id from requests
  where status = 'chat' and sitter_id is not distinct from s.id
    and ((from_id = p_me and to_id = v_to) or (from_id = v_to and to_id = p_me))
  order by created_at desc limit 1;
  if v_id is null then
    if (select count(*) from requests where from_id = p_me and (series is null or series = id) and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 5 else 10 end) then
      return sbs_no('slow_down');
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, status)
    values (s.id, coalesce(s.first_name, ''), p_me, v_to, 'chat') returning id into v_id;
  end if;
  return sbs_send_message(p_me, jsonb_build_object('id', v_id, 'body', p ->> 'body', '_by', p ->> '_by')) || jsonb_build_object('id', v_id, 'with', v_to);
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
    values (e, coalesce((select name from invitations where email = e and name <> '' order by created_at limit 1), ''),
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
    where not exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and told_at is not null) and me.id = p_me and me.newcomer and me.welcomed_at is not null and o.id = s.account_id and not sbs_blocked(p_me, o.id);
    insert into link_visits (sitter_id, email, account_id, told_at) select s.id, email, id, case when v_mail is not null then now() end from accounts where id = p_me
    on conflict (sitter_id, email) do update set account_id = excluded.account_id, told_at = coalesce(link_visits.told_at, excluded.told_at);
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, '_mail', v_mail);
end $$;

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
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_add_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p ->> 'email', '')));
  v_name text := sbs_line(p, 'name', 80);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_owner(p_me, p) then return sbs_no('owner'); end if;
  if v_name = '' then return sbs_no('fields'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if exists (select 1 from accounts where email = e) or exists (select 1 from partners where email = e and account_id <> p_me) then return sbs_no('has_account'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_partner' and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 2 else 5 end) then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_partner');
  delete from partners where account_id = p_me;
  insert into partners (email, account_id, name) values (e, p_me, v_name);
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', jsonb_build_object('kind', 'partner', 'to', e, 'from', (select name from accounts where id = p_me)));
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
    if sbs_newcomer(r.from_id) and not sbs_trusts(p_me, r.from_id) and not exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null) then
      return sbs_no('unconfirmed');
    end if;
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
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from requests r left join sitters s on s.id = r.sitter_id where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me)) and r.status in ('sent', 'accepted') and not sbs_over(r)),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, r.sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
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
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person_as(p_me, v_other, v_by), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'confirmed', sbs_trusts(r.to_id, r.from_id) or exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me),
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
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), ''))
    -- Phone numbers are shared once the request is accepted, and not before.
    || case when r.status = 'accepted' and not sbs_blocked(p_me, v_other) and (r.day is null or r.day > current_date - 30) then sbs_numbers(p_me, v_other, v_by) else jsonb_build_object('phone', '', 'second', null) end);
end $$;

create or replace function sbs_school_named(p_by text, p_name text, p_city text, p_state text, p_zip text, p_lat double precision, p_lng double precision, p_kind text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  select id into v_id from schools where kind = p_kind and state = p_state and (lower(city) = lower(p_city) or zip = p_zip)
    and (sbs_school_key(name) = sbs_school_key(p_name) and sbs_school_key(p_name) <> '' or lower(name) = lower(p_name)) order by created_at, id limit 1;
  if v_id is not null then return v_id; end if;
  insert into schools (kind, name, city, state, zip, lat, lng, added_by) values (p_kind, p_name, p_city, p_state, p_zip, p_lat, p_lng, p_by)
  on conflict do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from schools where lower(name) = lower(p_name) and lower(city) = lower(p_city) and state = p_state and kind = p_kind;
  end if;
  return v_id;
end $$;

create or replace function sbs_family_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id
  where x.account_id = p_id
$$;

create or replace function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
  v_find text := sbs_line(p, 'find', 80);
  v_key text := sbs_school_key(v_find);
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if not p ? 'find' then return jsonb_build_object('ok', true, 'schools', sbs_schools_near(sbs_num(p, 'lat'), sbs_num(p, 'lng'), p ->> 'only')); end if;
  if length(v_key) < 2 then return jsonb_build_object('ok', true, 'schools', '[]'::jsonb); end if;
  return jsonb_build_object('ok', true, 'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state, 'kind', kind) order by same desc, miles nulls last, name), '[]'::jsonb)
    from (select id, name, city, state, kind, sbs_school_key(name) ~ ('(^|[^0-9])' || v_key || '([^0-9]|$)') as same,
        sbs_miles(coalesce(sbs_num(p, 'lat'), a.lat), coalesce(sbs_num(p, 'lng'), a.lng), lat, lng) as miles
      from schools where (p ->> 'only' is null or kind = p ->> 'only') and sbs_school_found(v_find, name, city)
      order by 6 desc, 7 nulls last, name limit 8) s));
end $$;

create or replace function sbs_schools_near(p_lat double precision, p_lng double precision, p_only text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state, 'kind', kind) order by miles nulls last, name), '[]'::jsonb)
  from (select id, name, city, state, kind, case when lat is not null then sbs_miles(p_lat, p_lng, lat, lng) end as miles
    from schools where (p_only is null or kind = p_only) and p_lat is not null and p_lng is not null order by 6 nulls last, name limit 60) s
  where miles is null or miles <= 20
$$;

create or replace function sbs_own_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind, 'by_kid', x.by_kid,
    'grades', (select coalesce(jsonb_agg(sbs_school_year() + 12 - y order by y desc), '[]'::jsonb) from unnest(x.class_years) y where y >= sbs_school_year())) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id where x.account_id = p_id
$$;

create or replace function sbs_kids_out(p_kids jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter', (select t.id from sitters t where t.kid_id = k ->> 'id'), 'id', k -> 'id', 'name', k -> 'name', 'born', k -> 'born', 'usual', k -> 'usual',
    'babysits', coalesce((k ->> 'babysits')::boolean, false) or exists (select 1 from sitters t where t.kid_id = k ->> 'id'),
    'draft', exists (select 1 from sitters t where t.kid_id = k ->> 'id' and t.draft),
    'school', (select jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'kind', s.kind) from schools s where s.id = k ->> 'school_id'),
    'grade', case when (k ->> 'class_year')::int >= sbs_school_year() then sbs_school_year() + 12 - (k ->> 'class_year')::int end) order by n), '[]'::jsonb)
  from jsonb_array_elements(p_kids) with ordinality t(k, n)
$$;

create or replace function sbs_school_refused(p_me text, p_school text) returns text language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from account_schools where account_id = p_me and school_id = p_school) then return null; end if;
  if not exists (select 1 from schools where id = p_school) then return 'not_found'; end if;
  if (select count(*) from account_schools where account_id = p_me) >= 8 then return 'schools'; end if;
  -- One taken off by mistake can be put back.
  if exists (select 1 from accounts where id = p_me and created_at < now() - interval '1 day')
    and not exists (select 1 from audit_log where actor_id = p_me and action = 'claim_school' and detail ->> 'school' = p_school and created_at > now() - interval '30 days') then
    if (select count(*) from audit_log where actor_id = p_me and action = 'claim_school' and created_at > now() - interval '30 days') >= 3 then return 'schools'; end if;
    insert into audit_log (actor_id, action, detail) values (p_me, 'claim_school', jsonb_build_object('school', p_school));
  end if;
  return null;
end $$;

create or replace function sbs_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
  s schools;
  v_new timestamptz;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_school' and created_at > now() - interval '1 day') >= 5
    or (select count(*) from account_schools where account_id = p_me) >= 12 then return sbs_no('slow_down'); end if;
  if (select count(*) from account_schools where account_id = p_me) >= 8 then return sbs_no('schools'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_school');
  if sbs_reach(v_name) then return sbs_no('school'); end if;
  v_new := now();
  v_id := sbs_school_named(p_me, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'), case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end);
  insert into account_schools (account_id, school_id) values (p_me, v_id) on conflict do nothing;
  select * into s from schools where id = v_id;
  return jsonb_build_object('ok', true, 'school', jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'kind', s.kind), 'schools', sbs_own_schools(p_me),
    '_mail', case when s.added_by = p_me and s.created_at >= v_new then jsonb_build_object('kind', 'school', 'admins', true,
      'from', (select coalesce(nullif(name, ''), 'A new member') from accounts where id = p_me), 'from_id', p_me, 'school', s.name, 'what', s.kind, 'city', s.city, 'state', s.state, 'zip', s.zip) end);
end $$;

create or replace function sbs_admin_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' or coalesce(p ->> 'zip', '') !~ '^[0-9]{5}$' then return sbs_no('school'); end if;
  select id into v_id from schools where lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state and kind = case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end;
  if not found then
    insert into schools (kind, name, city, state, zip, lat, lng)
    values (case when p ->> 'what' in ('faith', 'sports', 'other') then p ->> 'what' else 'school' end, v_name, v_city, v_state, p ->> 'zip', sbs_num(p, 'lat'), sbs_num(p, 'lng'))
    returning id into v_id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_add_school', jsonb_build_object('school', v_id));
  else
    update schools set zip = p ->> 'zip', lat = sbs_num(p, 'lat'), lng = sbs_num(p, 'lng') where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- Moves every family of one record to another, for one place added twice.
create function sbs_admin_merge_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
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
  delete from schools where id = v_from;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_merge_school', jsonb_build_object('school', v_from, 'into', v_into));
  return jsonb_build_object('ok', true);
end $$;

create function sbs_admin_remove_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from schools where id = v_id) then return sbs_no('not_found'); end if;
  update accounts set kids = (select jsonb_agg(case when x ->> 'school_id' = v_id then x || '{"school_id": null}' else x end order by n) from jsonb_array_elements(kids) with ordinality t(x, n))
  where exists (select 1 from jsonb_array_elements(kids) x where x ->> 'school_id' = v_id);
  delete from schools where id = v_id;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_remove_school', jsonb_build_object('school', v_id));
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip, 'kind', s.kind,
        'by', sbs_person(s.added_by), 'at', s.created_at,
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s));
end $$;

create or replace function sbs_digest(p_since timestamptz) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'new', jsonb_build_object(
      'members', (select count(*) from accounts where status = 'active' and welcomed_at > p_since),
      'sitters', (select count(*) from sitters where not draft and created_at > p_since),
      'schools', (select count(*) from schools where added_by is not null and created_at > p_since),
      'requests', (select count(*) from requests where day is not null and created_at > p_since),
      'booked', (select count(*) from requests where status = 'accepted' and state_at > p_since),
      'reports', (select count(*) from reports where created_at > p_since)),
    'open', jsonb_build_object(
      'reports', (select count(*) from reports where status = 'open')),
    -- The newest members, with a school of theirs.
    'who', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'school', x.school) order by x.welcomed_at desc), '[]'::jsonb) from (
      select a.name, a.welcomed_at, (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = a.id) as school
      from accounts a where a.status = 'active' and a.name <> '' and a.welcomed_at > p_since order by a.welcomed_at desc limit 10) x))
$$;

alter table schools drop column pending;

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

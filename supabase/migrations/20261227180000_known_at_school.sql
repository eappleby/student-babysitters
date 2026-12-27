-- How many parents at the reader's own school know a family, in place of the
-- names of friends in common. A finished sit is knowing each other. Whoever
-- says they know someone is shown to them, to say it back. See ADR 30.

create or replace function sbs_circle(p_id text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select account_id from invitations where inviter_id = p_id and account_id is not null and not by_admin
  union select inviter_id from invitations where account_id = p_id and not by_admin
  union select c.other_id from connections c join connections d on d.account_id = c.other_id and d.other_id = c.account_id where c.account_id = p_id
  -- A sit that has happened.
  union select case when r.from_id = p_id then r.to_id else r.from_id end from requests r
    where p_id in (r.from_id, r.to_id) and r.status = 'accepted' and r.day <= sbs_today() and sbs_over(r)
$$;

create or replace function sbs_knows(p_me text, p_other text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from connections where account_id = p_me and other_id = p_other)
    or exists (select 1 from invitations where inviter_id = p_me and account_id = p_other and not by_admin)
    or exists (select 1 from invitations where inviter_id = p_other and account_id = p_me and not by_admin)
    or exists (select 1 from requests r where (r.from_id, r.to_id) in ((p_me, p_other), (p_other, p_me)) and r.status = 'accepted' and r.day <= sbs_today() and sbs_over(r))
$$;

-- The school of p_me's where the most parents know p_other and are known back, and how many. Never who.
create function sbs_known_at(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('school', s.name, 'count', count(*))
  from account_schools m join schools s on s.id = m.school_id and not s.pending join account_schools t on t.school_id = m.school_id
    join accounts a on a.id = t.account_id and a.status = 'active' and not a.by_link
  where m.account_id = p_me and p_me <> p_other and not sbs_guest(p_me) and a.id not in (p_me, p_other)
    and a.id in (select sbs_circle(p_other)) and not sbs_blocked(p_other, a.id)
  group by s.id, s.name order by count(*) desc, s.name, s.id limit 1
$$;

create or replace function sbs_tie(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('known', p_me <> p_other and sbs_knows(p_me, p_other),
    -- Said by a tap, which can be taken back. An invitation cannot.
    'tapped', exists (select 1 from connections where account_id = p_me and other_id = p_other), 'class', sbs_class_say(p_me, p_other), 'parents', sbs_known_at(p_me, p_other))
$$;

-- Who says they know p_me and has not been answered.
create function sbs_says(p_me text) returns table (id text, at timestamptz) language sql stable security definer set search_path = public, pg_temp as $$
  select a.id, c.created_at from connections c join accounts a on a.id = c.account_id
  where c.other_id = p_me and a.status = 'active' and not a.by_link and not sbs_guest(p_me) and not sbs_blocked(p_me, a.id) and not sbs_knows(p_me, a.id)
$$;

create or replace function sbs_classmates(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  return jsonb_build_object('ok', true, 'says', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) order by x.at desc, x.id), '[]'::jsonb) from (select * from sbs_says(p_me) order by at desc, id limit 100) x), 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) order by sbs_named(p_me, x.id), x.id), '[]'::jsonb)
    from (select distinct id from sbs_classes(p_me) where id not in (select y.id from sbs_says(p_me) y) order by id limit 300) x)) || sbs_look_mail(p_me, v_looks);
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
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids,
    'says', (select count(*) from sbs_says(p_me)),
    -- Parents in the same grades, for someone who has not said they know anyone.
    'to_know', case when exists (select 1 from connections where account_id = p_me) then 0 else (select count(distinct id) from sbs_classes(p_me)) end, 'sitters', (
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

drop function sbs_friends(text, text);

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

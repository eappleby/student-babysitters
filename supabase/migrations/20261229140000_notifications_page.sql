-- What is new and is not a booking or a message is on one page, Notifications, and the bell at the top counts it.
-- See ADR 59.
alter table accounts rename column parents_seen_at to notices_seen_at;

-- Everything on a member's Notifications page. who is the other parent and sitter the student it is about. What waits for
-- an answer stays until it has one, and the rest for 30 days.
create function sbs_notices(p_me text) returns table (kind text, at timestamptz, who text, sitter text) language sql stable security definer set search_path = public, pg_temp as $$
  with joined as (
    select v.account_id as id, max(v.created_at) as at, min(s.id) as sitter from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.declined_at is null and v.confirmed_at is null and a.newcomer and a.status = 'active' and a.name <> '' and not sbs_trusts(p_me, a.id) and not sbs_blocked(p_me, a.id)
    group by v.account_id)
  -- Someone who joined from a student's link, to confirm or decline.
  select 'joined', j.at, j.id, j.sitter from joined j
  -- A referral another parent asked for.
  union all select 'ask', r.created_at, s.account_id, s.id from referral_asks r join sitters s on s.id = r.sitter_id
    where r.account_id = p_me and r.declined_at is null and not s.hidden and not s.paused and not s.draft and sbs_active(s.account_id) and not sbs_blocked(p_me, s.account_id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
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

-- The page. Opening it is having seen it.
create function sbs_open_notices(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
  v_seen timestamptz := (select notices_seen_at from accounts where id = p_me);
  v_list jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('kind', n.kind, 'at', n.at, 'new', n.at > v_seen,
      'person', case when n.who is not null then sbs_person(p_me, n.who) || jsonb_build_object('tie', sbs_tie(p_me, n.who)) || sbs_why(p_me, n.who) end,
      'sitter', (select jsonb_build_object('id', s.id, 'name', s.first_name) from sitters s where s.id = n.sitter)) order by n.at desc, n.kind, n.who), '[]'::jsonb)
  into v_list from (select * from sbs_notices(p_me) order by at desc, kind, who limit 100) n;
  update accounts set notices_seen_at = now() where id = p_me;
  return jsonb_build_object('ok', true, 'notices', v_list, 'unread', sbs_new(p_me)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.day is not null and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me))))),
    'notices', (select count(*) from sbs_notices(p_me) n where n.at > (select notices_seen_at from accounts where id = p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_has_news(p_me, r)))
$$;

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r.r), 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_other(p_me, r.r),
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
    'unread', sbs_new(p_me),
    'sitters', (
    select coalesce(jsonb_agg(sbs_shown(p_me, x) || jsonb_build_object(
        'away', sbs_away(x, p_me, v_lat, v_lng),
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- When they are free on the date searched: the stretch that holds the times asked for, or the longest.
        'free', case when v_day is not null and sbs_sees(p_me, x) then (select jsonb_build_array(sbs_clock(lower(f)), sbs_clock(upper(f))) from unnest(sbs_free(x, v_day)) f
          order by coalesce(f @> sbs_stretch(v_start, v_end), false) desc, upper(f) - lower(f) desc limit 1) end) order by sbs_sees(p_me, x) desc, case when sbs_sees(p_me, x) then x.first_name end, x.id), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and (sbs_sees(p_me, s) or (sbs_lists(p_me, s) and not sbs_bool(p, 'saved'))) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and ((sbs_knows(p_me, s.account_id) and sbs_sees(p_me, s))
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
end $$;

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

drop function sbs_asks(text);
drop function sbs_joined(text);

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

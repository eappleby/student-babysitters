-- About how far a ride home is, for a sitter who needs one. See ADR 37.

-- Whole miles from the moved point sbs_in_area() measures from, never from the home, and only for one who needs a ride.
create function sbs_ride(s sitters, p_lat double precision, p_lng double precision) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select round(sbs_miles(a.area_lat, a.area_lng, p_lat, p_lng))::int from accounts a
  where a.id = s.account_id and s.needs_ride and s.level <> 'with_adult' and a.area_lat is not null and p_lat is not null and p_lng is not null
$$;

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
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', sbs_tie(p_me, v_other) || jsonb_build_object('says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'note', sbs_txt(r.info, 'note', 2000), 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids',
        -- The saved kids of the ages asked for.
        (select jsonb_agg(k ->> 'id') from jsonb_array_elements(a.kids) k where r.who ? sbs_age_group(k ->> 'born', r.day)), '[]'), r.day)) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    -- For the family that hires, when the sit is at their home.
    'ride', case when r.from_id = p_me and not sbs_blocked(p_me, v_other) then (select sbs_ride(s, a.lat, a.lng) from sitters s, accounts a where s.id = r.sitter_id and a.id = p_me and r.address <> '' and r.address = a.address) end,
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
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

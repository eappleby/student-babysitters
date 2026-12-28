-- Accepted bookings that p_by called off before they happened, for one student or as the parent who hires. A change nobody answered in time is
-- nobody's doing, and a booking that ended with a block is not held against anyone. See ADR 67.
create function sbs_called_off(p_by text, p_sitter text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from requests r join requests h on h.id = coalesce(r.series, r.id)
  where r.status = 'canceled' and r.decided_at is not null and r.day is not null and h.state_by = p_by
    and case when p_sitter is null then r.from_id = p_by else r.sitter_id = p_sitter and r.to_id = p_by end
    and not exists (select 1 from blocks b where (b.account_id, b.other_id) in ((r.from_id, r.to_id), (r.to_id, r.from_id)))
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
    'canceled', sbs_called_off(s.account_id, s.id),
    'dropped', (select count(*) from audit_log l where l.actor_id = s.account_id and l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id),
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
    update requests set from_seen_at = now(), from_read_at = greatest(from_read_at, created_at) where id = coalesce(r.series, r.id);
  else
    -- What came with it is shown while it waits for an answer, and in Messages after that.
    update requests set to_seen_at = now(), to_read_at = case when r.status = 'sent' then greatest(to_read_at, created_at) else to_read_at end where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', sbs_called(p_me, r), 'stranger', r.stranger, 'with_adult', r.with_adult,
    -- For the parent answering: whether the hours are usual, and what there is to know of who asks.
    'usual', case when r.to_id = p_me and r.status = 'sent' then (select sbs_fits(s, r.day, r.start_time, r.end_time, r.id) from sitters s where s.id = r.sitter_id) end,
    'about', case when r.to_id = p_me then (select jsonb_build_object('since', a.created_at,
        'canceled', sbs_called_off(a.id, null),
        'hired', (select count(*) from requests q where q.from_id = a.id and q.status = 'accepted' and q.day <= sbs_today() and sbs_over(q)),
        'schools', (select coalesce(jsonb_agg(h.name order by h.name), '[]'::jsonb) from account_schools m join account_schools t on t.school_id = m.school_id join schools h on h.id = m.school_id where m.account_id = p_me and t.account_id = a.id))
      from accounts a where a.id = r.from_id) end, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_other(p_me, r), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other), 'writable', r.status in ('sent', 'accepted') and not sbs_blocked(p_me, v_other),
    'parent_is', (select case when exists (select 1 from partners x where x.account_id = r.to_id and x.email = r.to_by) then coalesce(nullif(s.partner_is, ''), 'parent') else s.parent_is end from sitters s where s.id = r.sitter_id and r.from_id = p_me and sbs_called(p_me, r) = r.sitter_name),
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status,
    'hire_again', r.hire_again,
    -- Whether the parent who hired could still write a referral.
    'may_review', r.from_id = p_me and exists (select 1 from sitters s where s.id = r.sitter_id and sbs_sees(p_me, s) and sbs_may_refer(p_me, s.id)
      and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
      and not exists (select 1 from audit_log l where l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id and l.detail ->> 'author' = p_me)),
    -- How they are connected, and for the sitter's parent whether the one asking says they know them.
    'tie', case when sbs_hidden(p_me, r) then jsonb_build_object('known', false, 'tapped', false, 'class', '[]'::jsonb, 'parents', null) else sbs_tie(p_me, v_other) end || jsonb_build_object('mutual', sbs_mutual(r.to_id, r.from_id), 'says', r.to_id = p_me and not sbs_blocked(p_me, v_other) and exists (select 1 from connections where account_id = v_other and other_id = p_me)),
    -- The town and ZIP code, which the sitter's parent needs to answer.
    'area', case when sbs_blocked(p_me, v_other) then '' else r.area end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and not sbs_blocked(p_me, v_other) and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then jsonb_build_object('address', r.address, 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids',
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

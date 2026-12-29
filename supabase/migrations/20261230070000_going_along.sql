-- Before accepting a family they do not know, the sitter's parent says whether they go along or the student may go
-- without them. with_adult is true before that only for a sitter whose parent always comes. See ADR 71.
update requests r set with_adult = false where r.stranger and r.status = 'sent'
  and not exists (select 1 from sitters s where s.id = r.sitter_id and s.level = 'with_adult');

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
      case when p ? 'address' then v_address else me.address end, sbs_line(p, 'area', 80), v_stranger, v_stranger and s.level = 'with_adult')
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
  v_comes boolean;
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
  v_comes := v_accept and r.stranger and (sbs_bool(p, 'with_adult') or exists (select 1 from sitters s where s.id = r.sitter_id and s.level = 'with_adult'));
  if v_accept and r.stranger and not v_comes and jsonb_typeof(p -> 'with_adult') is distinct from 'boolean' and not sbs_knows(p_me, r.from_id) then return sbs_no('going'); end if;
  update requests q set decided_at = now(), with_adult = case when v_accept then v_comes else q.with_adult end, to_by = p ->> '_by',
    status = case when v_accept and not sbs_over(q) and not sbs_taken(q.sitter_id, q.day, q.start_time, q.end_time, q.id) then 'accepted' else 'declined' end
  where q.status = 'sent' and (q.id = r.id or q.series = r.series);
  if not found then return sbs_no('not_found'); end if;
  if v_accept then
    select * into r from requests q where q.status = 'accepted' and (q.id = r.id or q.series = r.series) and not sbs_over(q) order by q.id <> r.id, q.day limit 1;
    if not found then return sbs_no('not_found'); end if;
  end if;
  perform sbs_touch(p_me, r);
  return jsonb_build_object('ok', true, 'id', r.id, '_mail', sbs_tell(p_me, r, case when v_accept then 'accepted' else 'declined' end) || jsonb_build_object('stranger', r.stranger, 'with_adult', r.with_adult));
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

-- Saying one knows a parent, or saying so back, sends no email. The other parent sees it on the site, and the number at
-- the top counts what they have not looked at. See ADR 58.
alter table accounts add column parents_seen_at timestamptz not null default now();
drop function sbs_say_known(text, text);
drop function sbs_says_mail(text, text);

create function sbs_say_known(p_me text, p_other text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into connections (account_id, other_id) values (p_me, p_other) on conflict do nothing;
  if not sbs_newcomer(p_me) then update accounts set newcomer = false where id = p_other and newcomer; end if;
end $$;

-- Parents the member said they know who have said so back since, in the last 30 days.
create function sbs_knows_too(p_me text) returns table (id text, at timestamptz) language sql stable security definer set search_path = public, pg_temp as $$
  select a.id, c.created_at from connections c join connections m on m.account_id = p_me and m.other_id = c.account_id and m.created_at < c.created_at join accounts a on a.id = c.account_id
  where c.other_id = p_me and c.created_at > now() - interval '30 days' and a.status = 'active' and not sbs_blocked(p_me, a.id)
$$;

create or replace function sbs_know(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_other = p_me then return sbs_no('self'); end if;
  if not coalesce(sbs_active(v_other), false) or sbs_blocked(p_me, v_other) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'on') then
    if (select count(*) from connections where account_id = p_me and created_at > now() - interval '1 day') >= (case when sbs_newcomer(p_me) then 30 else 100 end) then return sbs_no('slow_down'); end if;
    perform sbs_say_known(p_me, v_other);
  else
    delete from connections where account_id = p_me and other_id = v_other;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me));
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
    perform sbs_say_known(p_me, v_id);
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

create or replace function sbs_invite(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_me accounts;
  v_there text;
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
    perform sbs_say_known(p_me, v_there);
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there));
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name));
end $$;

create or replace function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.day is not null and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me)))))
      + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me)),
    'parents', (select count(*) from (select id, at from sbs_says(p_me) union all select id, at from sbs_knows_too(p_me)) x where x.at > (select parents_seen_at from accounts where id = p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_has_news(p_me, r)))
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
    'unread', sbs_new(p_me),
    -- Parents in the same grades, for someone who has not said they know anyone.
    'to_know', case when exists (select 1 from connections where account_id = p_me) then 0 else (select count(distinct id) from sbs_classes(p_me)) end, 'sitters', (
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
  v_seen timestamptz := (select parents_seen_at from accounts where id = p_me);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  -- The page of who knows the member has been opened.
  if sbs_bool(p, 'seen') then update accounts set parents_seen_at = now() where id = p_me; end if;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'too', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id), 'new', x.at > v_seen) order by x.at desc, x.id), '[]'::jsonb) from (select * from sbs_knows_too(p_me) order by at desc, id limit 100) x), 'says', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id), 'new', x.at > v_seen) || sbs_why(p_me, x.id) order by x.at desc, x.id), '[]'::jsonb) from (select * from sbs_says(p_me) order by at desc, id limit 100) x), 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'tie', sbs_tie(p_me, x.id)) order by sbs_named(p_me, x.id), x.id), '[]'::jsonb)
    from (select distinct id from sbs_classes(p_me) where id not in (select y.id from sbs_says(p_me) y) order by id limit 300) x)) || sbs_look_mail(p_me, v_looks);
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

-- Whether a text may have a kid's name in it, told from the writing alone. It was told from the names the family had saved,
-- which let a parent who once babysat for them find those out by trying one name after another. See ADR 81.
-- A name is a word with a capital inside a sentence, or at the start of one where a person would be. p_not is names that may be there.
create function sbs_maybe_named(t text, p_not text[]) returns boolean language sql stable set search_path = public, pg_temp as $$
  with x as (select regexp_replace(t, '\m(I|I''m|I''d|I''ll|I''ve|He|She|It|They|We|You|This|That|There|These|Those|Who|What|Everyone|Everybody|Everything|Nobody|Nothing|All|Both|Each|One|Kids|Mom|Dad|Parents|Bedtime|Dinner|Lunch|Breakfast|Homework|Pickup|Payment|Communication|House|Home|Everyone''s|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|January|February|March|April|May|June|July|August|September|October|November|December|Christmas|Thanksgiving|Halloween'
    || coalesce((select string_agg('|' || regexp_replace(n, '([^[:alnum:]])', '\\\1', 'g'), '') from unnest(p_not) n where n <> ''), '') || ')\M', 'x', 'g') as t)
  select t ~ '[[:lower:][:digit:],;:)]\s+["''(]*[[:upper:]][[:lower:]]' or t ~ '\m[[:upper:]][[:lower:]]+\s+(is|was|has|had|loves|loved|likes|liked|adores|adored|enjoys|enjoyed|said|says|came|went|got|gets|felt)\M' from x
$$;

create or replace function sbs_refer_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_family text;
  v_note text := sbs_txt(p, 'note', 300);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select from_id into v_family from requests where id = sbs_key(p ->> 'id') and to_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_note = '' then
    delete from family_referrals where account_id = v_family and author_id = p_me;
    return jsonb_build_object('ok', true);
  end if;
  if not sbs_may_refer_family(p_me, v_family) then return sbs_no('not_found'); end if;
  if sbs_reach(v_note) then return sbs_no('reach'); end if;
  -- Asked about once, and kept if the parent says so.
  if not coalesce(sbs_bool(p, 'sure'), false) and sbs_maybe_named(v_note, array(select w from accounts a, unnest(string_to_array(a.name, ' ')) w where a.id = v_family)) then return jsonb_build_object('ok', true, 'named', true); end if;
  insert into family_referrals (account_id, author_id, note) values (v_family, p_me, v_note)
  on conflict (account_id, author_id) do update set note = excluded.note;
  return jsonb_build_object('ok', true);
end $$;

create or replace function sbs_family_referrals(p_me text, p_family text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'list', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(p_me, r.author_id), 'note', r.note, 'at', r.created_at) order by r.created_at desc), '[]'::jsonb)
      from family_referrals r join accounts a on a.id = r.author_id where r.account_id = p_family and a.status = 'active' and not sbs_blocked(p_me, a.id)),
    'dropped', (select count(*) from audit_log where action = 'drop_family_referral' and actor_id = p_family))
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
      where r.sitter_id = s.id and a.status = 'active' and not sbs_blocked(p_me, a.id)),
    'canceled', sbs_called_off(s.account_id, s.id),
    'dropped', (select count(*) from audit_log l where l.actor_id = s.account_id and l.action = 'drop_referral' and l.detail ->> 'sitter' = s.id),
    'may_refer', sbs_may_refer(p_me, s.id),
    -- A request of theirs that is still ahead: waiting for an answer, or accepted and not yet past.
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= sbs_today())))
      order by q.created_at desc limit 1))) || sbs_look_mail(p_me, v_looks);
end $$;

drop function sbs_names_kid(text, text, text);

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

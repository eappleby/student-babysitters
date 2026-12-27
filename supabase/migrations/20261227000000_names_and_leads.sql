-- A parent's last name and the schools a viewer does not share stay back
-- until the two families have something to do with each other. Leads no
-- longer approve anyone, and may invite more. See ADR 22.

-- Whether p_me may see all of p_id's name and schools. Saying "I know them" opens nothing for the one who says it.
create function sbs_open_to(p_me text, p_id text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select p_me = p_id or sbs_trusts(p_id, p_me)
    or exists (select 1 from invitations where (inviter_id, account_id) in ((p_me, p_id), (p_id, p_me)))
    -- Theirs once accepted, or theirs because they asked.
    or exists (select 1 from requests where from_id = p_me and to_id = p_id and status = 'accepted')
    or exists (select 1 from requests where from_id = p_id and to_id = p_me)
    or exists (select 1 from referral_asks r join sitters s on s.id = r.sitter_id where r.account_id = p_me and s.account_id = p_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where v.account_id = p_id and s.account_id = p_me)
$$;

-- Marcus Chen to someone he has nothing to do with is Marcus C.
create function sbs_short(p_name text) returns text language sql immutable set search_path = public, pg_temp as $$
  select case when btrim(p_name) !~ '\s' then btrim(p_name)
    else split_part(regexp_replace(btrim(p_name), '\s+', ' ', 'g'), ' ', 1) || ' ' || upper(left(regexp_replace(btrim(p_name), '^.*\s', ''), 1)) || '.' end
$$;

create function sbs_named(p_me text, p_id text) returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_open_to(p_me, p_id) then name else sbs_short(name) end from accounts where id = p_id
$$;

-- What one member is shown of another. sbs_person(id) is for admins, and for someone whose name was given on purpose.
create function sbs_person(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', id, 'name', sbs_named(p_me, id), 'by_link', by_link) from accounts where id = p_id
$$;

create function sbs_family_schools(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(sbs_family_schools(p_id)) x
  where sbs_open_to(p_me, p_id) or exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x ->> 'id')
$$;

create function sbs_invited_by(p_me text, p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(x || jsonb_build_object('name', sbs_named(p_me, x ->> 'id'))), '[]'::jsonb) from jsonb_array_elements(sbs_invited_by(p_id)) x
$$;

create or replace function sbs_card(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'pronouns', s.pronouns, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training),
    'training_on', s.training_on, 'training_other', s.training_other,
    'helps', to_jsonb(s.helps), 'skills', s.skills, 'needs_ride', s.needs_ride, 'paused', s.paused, 'hidden', s.hidden,
    'mine', s.account_id = p_me, 'about', s.about, 'parent_is', s.parent_is, 'draft', s.draft,
    -- What another parent wrote, for the tile: from one who hired them if there is one, then the newest.
    'quote', (select jsonb_build_object('note', r.note, 'name', sbs_named(p_me, a.id), 'relation', r.relation)
              from recommendations r join accounts a on a.id = r.author_id
              where r.sitter_id = s.id and a.status = 'active' and r.note <> ''
              order by (r.relation = 'hired') desc, r.created_at desc limit 1),
    'parent', sbs_person(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= current_date),
    'families', (select count(distinct q.from_id) from requests q
                 where q.sitter_id = s.id and q.status = 'accepted' and q.day <= current_date),
    'repeat', (select count(distinct q.from_id) from requests q where q.sitter_id = s.id and q.hire_again),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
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
      and q.status = 'accepted' and q.day <= current_date),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    -- spans are the stretches of that date still open. start and end are the first and the last of them.
    'calendar', (
      select coalesce(jsonb_agg(jsonb_build_object('day', g.d::date, 'start', sbs_clock(lower(x.f)), 'end', sbs_clock(upper(x.f)),
        'spans', (select jsonb_agg(jsonb_build_array(sbs_clock(lower(u)), sbs_clock(upper(u))) order by lower(u)) from unnest(x.f) u)) order by g.d), '[]'::jsonb)
      from generate_series(current_date::timestamp, current_date + 92, interval '1 day') g (d),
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
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= current_date)))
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
    'since', a.created_at, 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(p_me, a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

create or replace function sbs_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_other text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  v_other := case when r.from_id = p_me then r.to_id else r.from_id end;
  if r.from_id = p_me then
    update requests set from_read_at = now() where id = coalesce(r.series, r.id);
  else
    update requests set to_read_at = now() where id = coalesce(r.series, r.id);
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(p_me, v_other), 'blocked', exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'confirmed', exists (select 1 from link_visits v where v.sitter_id = r.sitter_id and v.account_id = r.from_id and v.confirmed_at is not null and v.declined_at is null), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' and (r.day is null or r.day > current_date - 30) then (select phone from accounts where id = v_other) else '' end,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status, 'at', r.created_at,
    'hire_again', r.hire_again,
    'feedback_note', case when r.to_id = p_me or r.from_id = p_me then r.feedback_note else '' end,
    -- For the sit: the hiring parent's always, the sitter's parent's from accepting until a day after.
    'sit', case when r.day is not null and (r.from_id = p_me or (r.status = 'accepted' and sbs_ends(r) + interval '1 day' > now() at time zone 'Pacific/Honolulu'))
      then sbs_info(r.info) || jsonb_build_object('address', r.address) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'signed', case when m.author_id = p_me or sbs_open_to(p_me, m.author_id) then m.signed else sbs_short(m.signed) end, 'body', m.body,
      'at', m.created_at) order by m.created_at), '[]'::jsonb) from messages m where m.request_id = coalesce(r.series, r.id))));
end $$;

create or replace function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(p_me, case when r.from_id = p_me then r.to_id else r.from_id end),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'last_at', h.last_at, 'more', r.n - 1,
      'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end,
      'preview', (select left(m.body, 90) from messages m where m.request_id = h.id order by m.created_at desc limit 1),
      'unread', h.last_by is distinct from p_me
        and coalesce(case when h.from_id = p_me then h.from_read_at else h.to_read_at end, '-infinity') < h.last_at)
      order by h.last_at desc, r.day desc), '[]'::jsonb)
    from (select q.*, row_number() over w as k, count(*) over (partition by q.line) as n
        from (select x.*, case when x.series is null or (x.status = 'accepted' and x.day < current_date) then x.id else x.series || x.status end as line
          from requests x where p_me in (x.from_id, x.to_id) order by x.last_at desc limit 600) q
        window w as (partition by q.line order by q.day)) r
    join requests h on h.id = coalesce(r.series, r.id)
    where r.k = 1));
end $$;

create or replace function sbs_unread(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_unread_talk(p_me) + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me))
$$;

create or replace function sbs_referral_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id),
      'state', case when exists (select 1 from recommendations r where r.sitter_id = v_id and r.author_id = a.id) then 'done'
        when exists (select 1 from referral_asks r where r.sitter_id = v_id and r.email = a.email) then 'asked' else '' end)
      order by a.name), '[]'::jsonb) from accounts a where a.id in (select sbs_askable(p_me, v_id))));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by o.name), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_unread(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_match_contacts(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_hashes text[];
  v_out jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if jsonb_typeof(p -> 'hashes') <> 'array' or jsonb_array_length(p -> 'hashes') > 5000 then return sbs_no('fields'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'match_contacts' and created_at > now() - interval '1 day') >= 5 then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'match_contacts', jsonb_build_object('count', jsonb_array_length(p -> 'hashes')));
  select coalesce(array_agg(x), '{}') into v_hashes from jsonb_array_elements_text(p -> 'hashes') x where x ~ '^[0-9a-f]{64}$';
  insert into connections (account_id, other_id)
  select p_me, a.id from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes)
  on conflict do nothing;
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id), 'hash', a.email_hash,
    'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by a.name), '[]'::jsonb)
  into v_out from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes);
  return jsonb_build_object('ok', true, 'matches', v_out);
end $$;

-- The name in an email is the one its reader sees on the site.
create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', sbs_named(o.id, p_me), 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    'change', case when p_kind = 'change' then (select q.change from requests q where q.id = r.id) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.notify
$$;

drop function sbs_approve(text, jsonb);
drop function sbs_waiting(text);
drop table waiting_passes;

create function sbs_invites_a_day(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select case when exists (select 1 from school_leads where account_id = p_me) then 100 else 20 end
$$;

create or replace function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me, p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, sbs_invites_a_day(p_me) - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', sbs_named(p_me, a.id),
        'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by a.name), '[]'::jsonb)
      from connections c join accounts a on a.id = c.other_id where c.account_id = p_me and a.status = 'active'));
end $$;

-- Someone who was waiting is told they are in.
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
  if v_me.by_link then return sbs_no('by_link'); end if;
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= sbs_invites_a_day(p_me) then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where email = v_email and status = 'active';
  if found then
    insert into connections (account_id, other_id) values (p_me, v_there) on conflict do nothing;
    if sbs_guest(v_there) then
      perform sbs_bring_in(p_me, v_there);
      v_mail := sbs_approved_mail(p_me, v_there);
    end if;
    return jsonb_build_object('ok', true, 'member', sbs_person(p_me, v_there), '_mail', v_mail);
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name, 'name', v_name));
end $$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
  v_one jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  if jsonb_typeof(p -> 'school_ids') = 'array' then
    -- A pending school may be kept by whoever has it, and picked by nobody else.
    select coalesce(array_agg(s.id), '{}') into v_ids from schools s
    where s.id in (select sbs_key(x) from jsonb_array_elements_text(p -> 'school_ids') x)
      and (not s.pending or exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = s.id));
    if cardinality(v_ids) > 5 then return sbs_no('schools'); end if;
    if exists (select 1 from accounts where id = p_me and created_at < now() - interval '1 day')
      and exists (select 1 from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x)) then
      if (select count(*) from audit_log where actor_id = p_me and action = 'claim_school' and created_at > now() - interval '30 days')
        + (select count(*) from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x)) > 3 then return sbs_no('schools'); end if;
      insert into audit_log (actor_id, action, detail)
      select p_me, 'claim_school', jsonb_build_object('school', x) from unnest(v_ids) x where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = x);
    end if;
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id)
    select p_me, s.id from schools s where s.id = any (v_ids) limit 10;
  end if;
  -- The parent of the sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) into v_one
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
    where v.account_id = p_me and v.declined_at is null and a.notify order by v.created_at desc limit 1;
    -- The admin hears of anyone who has no such parent to confirm them.
    v_mail := coalesce(v_one, jsonb_build_object('kind', 'waiting', 'admins', true, 'from', v_name,
      'school', (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = p_me and not h.pending)));
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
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

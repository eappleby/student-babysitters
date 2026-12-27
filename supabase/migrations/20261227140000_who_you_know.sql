-- How two families are connected: one said they know the other, someone
-- both know, or kids in the same grade at the same school. See ADR 27.

-- The years the family's kids at a school finish 12th grade, so a grade moves up by itself.
alter table account_schools add column class_years int[] not null default '{}';
alter table accounts add column show_grades boolean not null default true;
-- The admin lets in people they have never met, which is not knowing them.
alter table invitations add column by_admin boolean not null default false;
update invitations i set by_admin = true where approved and exists (select 1 from audit_log l where l.action = 'admin_approve' and l.actor_id = i.inviter_id and l.detail ->> 'account' = i.account_id);
create index if not exists connections_other on connections (other_id);

-- Pre-K is grade -1 and kindergarten is 0.
create function sbs_class_years(p jsonb) returns int[] language sql stable set search_path = public, pg_temp as $$
  select coalesce(array_agg(y order by y), '{}') from (select distinct sbs_school_year() + 12 - x::int as y
    from jsonb_array_elements_text(case when jsonb_typeof(p) = 'array' then p else '[]' end) x where x ~ '^(-1|[0-9]|1[0-2])$' order by y limit 6) z
$$;

-- Everyone p_id knows who knows them back. One family's word alone never counts here.
create function sbs_circle(p_id text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select account_id from invitations where inviter_id = p_id and account_id is not null and not by_admin
  union select inviter_id from invitations where account_id = p_id and not by_admin
  union select c.other_id from connections c join connections d on d.account_id = c.other_id and d.other_id = c.account_id where c.account_id = p_id
$$;

create function sbs_friends(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(sbs_person(p_me, id) order by name, id), '[]'::jsonb) from (
    select a.id, a.name from (select sbs_circle(p_me) as x intersect select sbs_circle(p_other)) c join accounts a on a.id = c.x
    where p_me <> p_other and not sbs_guest(p_me) and a.status = 'active' and not a.by_link and a.id not in (p_me, p_other)
      and not sbs_blocked(p_me, a.id) and not sbs_blocked(p_other, a.id) order by a.name, a.id limit 3) f
$$;

-- The families with a kid in the same grade at the same school, and which. Whoever hides their own grades sees nobody else's.
create function sbs_classes(p_me text, p_other text default null) returns table (id text, school_id text, school text, grade int) language sql stable security definer set search_path = public, pg_temp as $$
  select t.account_id, s.id, s.name, sbs_school_year() + 12 - y
  from accounts me join account_schools m on m.account_id = me.id join account_schools t on t.school_id = m.school_id and t.account_id <> me.id
    join accounts a on a.id = t.account_id join schools s on s.id = m.school_id, unnest(m.class_years) y
  where me.id = p_me and (p_other is null or t.account_id = p_other) and y = any (t.class_years) and y >= sbs_school_year() and not s.pending
    and me.show_grades and a.show_grades and not me.by_link and not a.by_link and a.status = 'active' and not sbs_blocked(p_me, a.id)
$$;

create function sbs_class_say(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('school_id', school_id, 'school', school, 'grade', grade) order by grade, school, school_id), '[]'::jsonb) from sbs_classes(p_me, p_other)
$$;

-- What p_me is told of how they are connected to p_other. It starts from who p_me said they know, so nobody can put themselves in it.
create function sbs_tie(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('known', p_me <> p_other and sbs_knows(p_me, p_other), 'friends', sbs_friends(p_me, p_other), 'class', sbs_class_say(p_me, p_other))
$$;

create function sbs_classmates(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_looks int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  v_looks := sbs_look(p_me);
  if v_looks > 200 then return sbs_no('slow_down'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(sbs_person(p_me, x.id) || jsonb_build_object('second', sbs_second(p_me, x.id),
      'known', sbs_knows(p_me, x.id), 'trusted', sbs_trusts(p_me, x.id), 'class', sbs_class_say(p_me, x.id)) order by sbs_named(p_me, x.id), x.id), '[]'::jsonb)
    from (select distinct id from sbs_classes(p_me) order by id limit 300) x)) || sbs_look_mail(p_me, v_looks);
end $$;

create or replace function sbs_knows(p_me text, p_other text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from connections where account_id = p_me and other_id = p_other)
    or exists (select 1 from invitations where inviter_id = p_me and account_id = p_other and not by_admin)
    or exists (select 1 from invitations where inviter_id = p_other and account_id = p_me and not by_admin)
$$;

create or replace function sbs_trusts(p_owner text, p_viewer text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from connections where account_id = p_owner and other_id = p_viewer)
    or exists (select 1 from invitations where inviter_id = p_owner and account_id = p_viewer and not by_admin)
$$;

create or replace function sbs_admin_approve(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_mail jsonb := '[]';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- One, or the people of a school together. Any already let in are passed over.
  for v_id in select distinct sbs_key(x) from jsonb_array_elements_text(case when jsonb_typeof(p -> 'ids') = 'array' then p -> 'ids' else jsonb_build_array(p ->> 'id') end) x limit 10 loop
    if not coalesce(sbs_active(v_id) and sbs_guest(v_id), false) then continue; end if;
    perform sbs_bring_in(p_me, v_id);
    -- Someone the admin had already invited is someone they know.
    update invitations set by_admin = true where inviter_id = p_me and account_id = v_id and approved and created_at = now();
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_approve', jsonb_build_object('account', v_id));
    v_mail := v_mail || sbs_approved_mail(p_me, v_id);
  end loop;
  if v_mail = '[]' then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'approved', jsonb_array_length(v_mail), '_mail', v_mail);
end $$;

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
    'parent', sbs_person(p_me, s.account_id), 'second', sbs_second(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'families', (select count(distinct q.from_id) from requests q
                 where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'repeat', (select count(distinct q.from_id) from requests q where q.sitter_id = s.id and q.hire_again),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id), 'tie', sbs_tie(p_me, s.account_id),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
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
  v_parent text := sbs_line(p, 'parent', 80);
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
        -- Someone they know from school, wherever they live.
        and (v_parent = '' or exists (select 1 from accounts a where a.id = s.account_id and sbs_is_named(a.name, v_parent))
          or exists (select 1 from partners x where x.account_id = s.account_id and x.agreed_at is not null and sbs_is_named(x.name, v_parent)))
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (sbs_bool(p, 'saved') or (v_lat is not null and sbs_in_area(s, v_lat, v_lng, v_zip))
          or (coalesce(p ->> 'where', '') = '' and (sbs_knows(p_me, s.account_id)
            or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
            or exists (select 1 from account_schools m join account_schools t on t.school_id = m.school_id where m.account_id = p_me and t.account_id = s.account_id))))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x)) || sbs_look_mail(p_me, v_looks);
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
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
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
      then jsonb_build_object('address', r.address, 'note', sbs_txt(r.info, 'note', 2000), 'house', (select sbs_info(a.sit_info) || jsonb_build_object('kids', sbs_kids_say(a.kids, coalesce(r.info -> 'kids', '[]'), r.day)) from accounts a where a.id = r.from_id)) end,
    'change', case when r.change is not null then jsonb_build_object('mine', r.change ->> 'by' = p_me, 'day', r.change ->> 'day', 'start', r.change ->> 'start', 'end', r.change ->> 'end') end,
    'dates', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'day', x.day, 'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI'), 'status', x.status) order by x.day), '[]'::jsonb)
      from requests x where x.series = r.series),
    'needs_ride', (select s.needs_ride from sitters s where s.id = r.sitter_id), 'level', (select s.level from sitters s where s.id = r.sitter_id),
    -- What the asking parent wrote with the request.
    'note', coalesce((select m.body from messages m join requests h on h.id = m.request_id where h.id = coalesce(r.series, r.id) and m.created_at = h.created_at limit 1), '')));
end $$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'show_grades', a.show_grades, 'kids', a.kids, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by sbs_named(p_id, o.id), o.id), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_own_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'pending', s.pending,
    'grades', (select coalesce(jsonb_agg(sbs_school_year() + 12 - y order by y desc), '[]'::jsonb) from unnest(x.class_years) y where y >= sbs_school_year())) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id where x.account_id = p_id
$$;

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
  v_one jsonb;
  v_grades jsonb;
  v_more int;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  -- Everything is checked before any of it is saved, so a refusal leaves a new member new.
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
  end if;
  -- What is kept of each school's grades, and what is new. A member cannot go through the grades of a school one after another.
  if v_ids is not null then
    select coalesce(jsonb_object_agg(x, to_jsonb(case when p -> 'grades' ? x then sbs_class_years(p -> 'grades' -> x) else coalesce(m.class_years, '{}') end)), '{}'::jsonb)
    into v_grades from unnest(v_ids) x left join account_schools m on m.account_id = p_me and m.school_id = x;
    select count(*) into v_more from jsonb_each(v_grades) g, jsonb_array_elements_text(g.value) y
    where not exists (select 1 from account_schools m where m.account_id = p_me and m.school_id = g.key and y::int = any (m.class_years));
    if v_more > 0 then
      if v_more + (select count(*) from audit_log where actor_id = p_me and action = 'claim_grade' and created_at > now() - interval '30 days') > 10 then return sbs_no('grades'); end if;
      insert into audit_log (actor_id, action) select p_me, 'claim_grade' from generate_series(1, v_more);
    end if;
  end if;
  update accounts set show_grades = case when p ->> 'show_grades' in ('true', 'false') then (p ->> 'show_grades')::boolean else show_grades end, name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    role = case when p ->> 'role' in ('sitter', 'family') then p ->> 'role' else role end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  if v_ids is not null then
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id, class_years)
    select p_me, s.id, array(select y::int from jsonb_array_elements_text(v_grades -> s.id) y) from schools s where s.id = any (v_ids) limit 10;
  end if;
  -- Each parent of a sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_agg(m) into v_one from (select distinct on (a.id) jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) as m
      from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
      where v.account_id = p_me and v.declined_at is null and a.notify order by a.id, v.created_at desc) x;
    update link_visits set told_at = now() where account_id = p_me and declined_at is null;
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

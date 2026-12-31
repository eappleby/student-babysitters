-- Asking to join takes a ZIP code and what someone wants here, in place of their kids' school. See ADR 78.
-- Whoever asked before this keeps the school they wrote, for the admin to read.
alter table join_requests add column zip text not null default '' check (zip ~ '^([0-9]{5})?$'),
  add column wants text not null default '' check (wants in ('', 'family', 'sitter', 'both'));

create or replace function sbs_join(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_zip text := coalesce(p ->> 'zip', '');
  v_wants text := coalesce(p ->> 'wants', '');
begin
  if v_name = '' or sbs_reach(v_name) then return sbs_no('name'); end if;
  if sbs_sites_name(v_name) then return sbs_no('site_name'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if v_zip !~ '^[0-9]{5}$' then return sbs_no('zip'); end if;
  if v_wants not in ('family', 'sitter', 'both') then return sbs_no('wants'); end if;
  perform sbs_in_turn('join');
  if (select count(*) from join_requests where created_at > now() - interval '1 day') >= 300 then return sbs_no('busy'); end if;
  -- One who may sign in already is sent a link to, and is not put on the list. The page is told the same.
  if sbs_expected(e) then return jsonb_build_object('ok', true); end if;
  -- Anyone may type anyone's address, so what was written first stays.
  insert into join_requests (email, name, zip, wants) values (e, v_name, v_zip, v_wants) on conflict (email) do nothing;
  if not found then
    -- Let in once, and too long ago to still sign in, they ask again.
    update join_requests set approved_at = null, created_at = now(), name = v_name, school = '', zip = v_zip, wants = v_wants where email = e and approved_at is not null;
    if not found then return jsonb_build_object('ok', true); end if;
  end if;
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'join', 'admins', true, 'from', v_name, 'email', e, 'zip', v_zip, 'wants', v_wants));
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
    values (e, coalesce((select name from invitations where email = e and name <> '' and not sbs_sites_name(name) order by created_at limit 1),
      (select name from join_requests where email = e), ''),
      not coalesce(p_admin, false) and not exists (select 1 from invitations i join accounts a on a.id = i.inviter_id where i.email = e and a.status = 'active' and not a.newcomer))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    -- What they wrote when they asked, or the school whose link they used, starts their profile. One who wants both is a sitter's parent, who may hire too.
    delete from join_requests where email = e returning * into j;
    if found then
      update accounts set zip = j.zip, role = case j.wants when 'both' then 'sitter' else j.wants end where id = v.id;
      insert into account_schools (account_id, school_id) select v.id, j.school_id where j.school_id is not null on conflict do nothing;
    end if;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me_as(v.id, v.email));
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
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and not sbs_turned_away((select t.account_id from sitters t where t.id = v.sitter_id), a.id) order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

create or replace function sbs_admin_list(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), 'people', (select coalesce(jsonb_agg(jsonb_build_object('email', j.email, 'name', j.name, 'school', j.school, 'zip', j.zip, 'wants', j.wants, 'at', j.created_at, 'approved_at', j.approved_at)
      order by j.approved_at is not null, j.created_at), '[]'::jsonb)
    from (select * from join_requests where name <> '' order by approved_at is not null, created_at limit 2000) j));
end $$;

alter table accounts drop column asked_school;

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

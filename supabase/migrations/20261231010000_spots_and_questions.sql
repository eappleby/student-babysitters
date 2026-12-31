-- A spot is saved for 14 days and then goes back to the end of the waitlist, and anyone may write to the site. See ADR 76 and 77.

-- Whoever goes back on the list has no sign-in while they wait, as one who is taken off has none.
create trigger join_requests_back after update on join_requests for each row when (old.approved_at is not null and new.approved_at is null) execute function sbs_queue_drop();

create or replace function sbs_applied(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from join_requests where email = e and approved_at > now() - interval '14 days')
$$;

create or replace function sbs_daily(p_now timestamptz default now()) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_today date := (p_now at time zone 'utc')::date;
  v_mail jsonb := '[]';
  v_more jsonb;
  v_gone text[];
begin
  -- A week after a sit, or once it is off, where it was and what the sitter was told are emptied.
  update requests set address = '', area = '', info = '{}'
  where (address <> '' or area <> '' or info <> '{}') and (status in ('declined', 'canceled') or sbs_ends(requests) < p_now at time zone 'utc' - interval '7 days');
  -- A spot nobody took goes to the end of the list. One from a school's link had no place on it.
  update join_requests set approved_at = null, created_at = p_now where approved_at < p_now - interval '14 days' and name <> '';
  -- Someone who used a school's link and never came, someone waiting for half a year, counts nobody needs, and second parents who never came.
  delete from join_requests where approved_at < p_now - interval '14 days' or (approved_at is null and created_at < p_now - interval '180 days');
  delete from link_visits where account_id is null and created_at < p_now - interval '7 days';
  delete from partners where agreed_at is null and created_at < p_now - interval '14 days';
  -- Their sign-ins go too, unless something else here still lets them in.
  delete from login_drops where sbs_expected(email);
  -- The ones tried least go first, so one that cannot be deleted does not hold up the rest.
  delete from login_drops where tries > 50;
  with next as (update login_drops set tries = tries + 1 where email in (select email from login_drops order by tries, created_at limit 15) returning email)
  select coalesce(array_agg(email), '{}') into v_gone from next;
  -- A link in an email works for 60 days after it. An address that stopped is kept.
  delete from mail_addresses where stopped_at is null and sent_at < p_now - interval '60 days';
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'add_school', 'add_partner', 'school_link', 'ask_us');
  if extract(hour from p_now at time zone 'utc') < 15 then return jsonb_build_object('mail', '[]'::jsonb, 'gone', to_jsonb(v_gone)); end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) and reminded_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.sitter_id is not null
        -- Only the first time a family has this sitter.
        and not exists (select 1 from requests e where e.from_id = q.from_id and e.sitter_id = q.sitter_id and e.id <> q.id and e.status = 'accepted' and (e.asked_at is not null or e.hire_again is not null or sbs_ends(e) < sbs_ends(q)))
        and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) and asked_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_more from (select sbs_tell(d.to_id, d::requests, 'after') as m from due d) x where x.m is not null;
  return jsonb_build_object('mail', v_mail || v_more, 'gone', to_jsonb(v_gone));
end $$;

create or replace function sbs_admin_let_in(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if jsonb_typeof(p -> 'emails') is distinct from 'array' or jsonb_array_length(p -> 'emails') not between 1 and 10 then return sbs_no('not_found'); end if;
  with let as (update join_requests set approved_at = now() where email in (select jsonb_array_elements_text(p -> 'emails')) and name <> '' returning email, name)
  select jsonb_agg(jsonb_build_object('kind', 'let_in', 'to', email, 'name', name)) into v_mail from let;
  if v_mail is null then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_let_in', jsonb_build_object('people', jsonb_array_length(v_mail)));
  return jsonb_build_object('ok', true, 'waiting', sbs_admin_waiting(), '_mail', v_mail);
end $$;

-- A question from the contact page, which goes to the admins by email and is not kept. A member's name is the one on their account.
-- What is counted goes by a hash, so an address is not kept for having asked.
create function sbs_ask(p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_text text := sbs_txt(p, 'text', 2000);
  v_id text;
begin
  if p ->> 'account_id' is not null then
    select a.id, coalesce((select nullif(r.name, '') from partners r where r.account_id = a.id and r.email = e), nullif(a.name, ''), v_name) into v_id, v_name from accounts a where a.id = p ->> 'account_id';
  end if;
  if coalesce(v_name, '') = '' then return sbs_no('name'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if v_text = '' then return sbs_no('body'); end if;
  perform sbs_in_turn('ask');
  if (select count(*) from audit_log where action = 'ask_us' and actor_id = md5(e) and created_at > now() - interval '1 day') >= 5
    or (select count(*) from audit_log where action = 'ask_us' and created_at > now() - interval '1 day') >= 200 then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (md5(e), 'ask_us');
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'question', 'admins', true, 'from', v_name, 'from_id', v_id, 'email', e, 'topic', sbs_line(p, 'topic', 20), 'text', v_text));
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

-- Anyone who gets an email can stop them from a link in it, with no account and no sign-in. See ADR 47.

-- Every address the site has written to, with the key in its unsubscribe link. One that stopped is kept, so it stays stopped.
create table mail_addresses (
  email text primary key check (length(email) <= 320),
  token text not null unique default sbs_id('mail'),
  stopped_at timestamptz,
  sent_at timestamptz not null default now()
);
alter table mail_addresses enable row level security;
revoke all on mail_addresses from anon, authenticated;

-- The key for each address about to be written to, and whether it stopped.
create function sbs_mail_keys(p_emails text[]) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into mail_addresses (email) select distinct lower(e) from unnest(p_emails) e on conflict (email) do update set sent_at = now();
  return (select coalesce(jsonb_object_agg(email, jsonb_build_object('token', token, 'stopped', stopped_at is not null)), '{}'::jsonb) from mail_addresses where email in (select lower(e) from unnest(p_emails) e));
end $$;

-- Stops or starts emails for whoever holds the link. False when there is no such link.
create function sbs_stop_mail(p_token text, p_stop boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update mail_addresses set stopped_at = case when p_stop then coalesce(stopped_at, now()) end where token = p_token;
  return found;
end $$;

-- Whether the parent asking, of the two who may share an account, stopped all emails.
create function sbs_mail(p_me text, p jsonb) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select case when sbs_active(p_me) then jsonb_build_object('ok', true, 'stopped', exists (select 1 from mail_addresses where email = lower(p ->> '_by') and stopped_at is not null)) else sbs_no('signed_out') end
$$;

create or replace function sbs_save_mail(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_key text := p ->> 'key';
  v_on boolean := sbs_bool(p, 'on');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_key = 'all' then
    insert into mail_addresses (email, stopped_at) values (lower(p ->> '_by'), case when not v_on then now() end)
    on conflict (email) do update set stopped_at = excluded.stopped_at;
  elsif v_key in ('daily', 'weekly', 'monthly') then
    update accounts set digest = array_remove(digest, v_key) || case when v_on then array[v_key] else '{}' end where id = p_me;
  elsif v_key in ('requests', 'messages', 'reminders', 'after', 'referrals', 'links', 'admin_school', 'admin_report', 'admin_looks') then
    update accounts set mail_off = array_remove(mail_off, v_key) || case when v_on then '{}' else array[v_key] end where id = p_me;
  else
    return sbs_no('not_found');
  end if;
  return jsonb_build_object('ok', true, 'mail_off', (select to_jsonb(mail_off) from accounts where id = p_me), 'digest', (select to_jsonb(digest) from accounts where id = p_me));
end $$;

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
  -- What someone wrote on Join and never came back for, counts nobody needs, and second parents who never came.
  delete from join_requests where created_at < p_now - interval '7 days';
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
  delete from audit_log where created_at < p_now - interval '90 days' and action in ('sign_in', 'try_code', 'invite', 'ask_referral', 'match_contacts', 'add_school', 'add_partner');
  if extract(hour from p_now at time zone 'utc') < 15 then return jsonb_build_object('mail', '[]'::jsonb, 'gone', to_jsonb(v_gone)); end if;
  with due as (
    update requests set reminded_at = p_now where id in (
      select id from requests where status = 'accepted' and day = v_today + 1 and reminded_at is null limit 10) and reminded_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_mail
  from due d, lateral (values (sbs_tell(d.from_id, d::requests, 'remind') || jsonb_build_object('mine', true)), (sbs_tell(d.to_id, d::requests, 'remind'))) x (m) where x.m is not null;
  with due as (
    update requests set asked_at = p_now where id in (
      select q.id from requests q where q.status = 'accepted' and q.asked_at is null and q.hire_again is null and q.day >= v_today - 7 and sbs_ends(q) < p_now at time zone 'Pacific/Honolulu' limit 10) and asked_at is null returning *)
  select coalesce(jsonb_agg(x.m), '[]'::jsonb) into v_more from (select sbs_tell(d.to_id, d::requests, 'after') as m from due d) x where x.m is not null;
  return jsonb_build_object('mail', v_mail || v_more, 'gone', to_jsonb(v_gone));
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

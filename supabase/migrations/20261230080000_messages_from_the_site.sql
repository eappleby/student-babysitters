-- Messages between the site and a parent, one conversation for each account, which any admin can read and
-- answer. They are apart from the messages between parents, so they open no page and connect nobody. See ADR 72.
create table site_messages (
  id text primary key default sbs_id('smsg'),
  account_id text not null references accounts (id) on delete cascade,
  -- Which admin wrote it. The parent is told only that it is from the site.
  admin_id text references accounts (id) on delete set null,
  by_site boolean not null,
  signed text not null default '',
  body text not null check (length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index site_messages_account on site_messages (account_id, created_at);
alter table site_messages enable row level security;
revoke all on site_messages from anon, authenticated;

create function sbs_site_thread(p_id text, p_site boolean) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.by_site = p_site, 'body', m.body, 'at', m.created_at, 'signed', case when m.by_site then 'Student Babysitters' else m.signed end) order by m.created_at), '[]'::jsonb)
  from (select * from site_messages where account_id = p_id order by created_at desc limit 500) m
$$;

-- The parent's side. There is nothing to read or answer until the site has written.
create function sbs_support(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from site_messages where account_id = p_me) then return sbs_no('not_found'); end if;
  update site_messages set read_at = now() where account_id = p_me and by_site and read_at is null;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'messages', sbs_site_thread(p_me, false));
end $$;

create function sbs_support_send(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_body text := sbs_txt(p, 'body', 2000);
  v_told boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from site_messages where account_id = p_me) then return sbs_no('not_found'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  if (select count(*) from site_messages where account_id = p_me and not by_site and created_at > now() - interval '1 day') >= 30 then return sbs_no('slow_down'); end if;
  select exists (select 1 from site_messages where account_id = p_me and not by_site and read_at is null) into v_told;
  insert into site_messages (account_id, by_site, signed, body) values (p_me, false, coalesce((select name from partners where account_id = p_me and email = p ->> '_by'), ''), v_body);
  return jsonb_build_object('ok', true, '_mail', case when not v_told then jsonb_build_object('kind', 'site_answer', 'admins', true, 'from', (select name from accounts where id = p_me), 'from_id', p_me) end);
end $$;

create function sbs_admin_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from accounts where id = v_id) then return sbs_no('not_found'); end if;
  update site_messages set read_at = now() where account_id = v_id and not by_site and read_at is null;
  return jsonb_build_object('ok', true, 'person', sbs_person(v_id), 'open', sbs_active(v_id), 'messages', sbs_site_thread(v_id, true));
end $$;

create function sbs_admin_message(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_body text := sbs_txt(p, 'body', 2000);
  v_told boolean;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from accounts where id = v_id) then return sbs_no('not_found'); end if;
  if not sbs_active(v_id) then return sbs_no('suspended'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  -- One email for a run of messages, as between parents.
  select exists (select 1 from site_messages where account_id = v_id and by_site and read_at is null) into v_told;
  insert into site_messages (account_id, admin_id, by_site, body) values (v_id, p_me, true, v_body);
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_message', jsonb_build_object('account', v_id));
  return jsonb_build_object('ok', true, '_mail', case when not v_told then jsonb_build_object('kind', 'site_message', 'to', (select email from accounts where id = v_id)) end);
end $$;

create or replace function sbs_new(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'bookings', (select count(distinct coalesce(r.series, r.id)) from requests r join requests h on h.id = coalesce(r.series, r.id)
        where p_me in (r.from_id, r.to_id) and r.day is not null and (sbs_unseen(p_me, h)
          or (not sbs_over(r) and ((r.to_id = p_me and r.status = 'sent') or (r.status = 'accepted' and r.change ->> 'by' <> p_me))))),
    'notices', (select count(*) from sbs_notices(p_me) n where n.at > (select notices_seen_at from accounts where id = p_me)),
    'messages', (select count(distinct case when r.from_id = p_me then r.to_id else r.from_id end) from requests r
      where p_me in (r.from_id, r.to_id) and sbs_has_news(p_me, r))
      + (exists (select 1 from site_messages m where m.account_id = p_me and m.by_site and m.read_at is null))::int)
$$;

create or replace function sbs_talks(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_q text := lower(sbs_line(p, 'q', 80));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    -- The conversation with the site, when there is one.
    'support', (select jsonb_build_object('at', m.created_at, 'mine', not m.by_site, 'preview', left(m.body, 240),
        'unread', exists (select 1 from site_messages u where u.account_id = p_me and u.by_site and u.read_at is null))
      from site_messages m where m.account_id = p_me and (v_q = '' or strpos(lower(m.body), v_q) > 0) order by m.created_at desc limit 1),
    'talks', (
    select coalesce(jsonb_agg(jsonb_build_object('other', case when x.hid then sbs_other(p_me, (select r from requests r where r.id = x.rid)) else sbs_person(p_me, x.other) end, 'at', x.created_at, 'mine', x.author_id = p_me, 'preview', case when strpos(lower(x.body), v_q) > 30 then '…' || substr(x.body, strpos(lower(x.body), v_q) - 20, 240) else left(x.body, 240) end,
      'unread', not x.hid and exists (select 1 from requests r where p_me in (r.from_id, r.to_id) and x.other in (r.from_id, r.to_id) and sbs_has_news(p_me, r))) order by x.created_at desc), '[]'::jsonb)
    from (select distinct on (y.line) y.other, y.rid, y.hid, m.* from (select z.*, case when z.hid then z.key else z.other end as line
        from (select r.id as rid, coalesce(r.sitter_id, r.id) as key, sbs_hidden(p_me, r) as hid, case when r.from_id = p_me then r.to_id else r.from_id end as other from requests r where p_me in (r.from_id, r.to_id)) z) y
      join messages m on m.request_id = y.rid where v_q = '' or strpos(lower(m.body), v_q) > 0 order by y.line, m.created_at desc) x));
end $$;

create or replace function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'note', r.admin_note, 'at', r.created_at, 'open', r.status = 'open',
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id, 'booking', sbs_booking_facts(r.request_id),
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from (select * from reports order by status = 'open' desc, created_at desc limit 500) r),
    'talks', (select coalesce(jsonb_agg(jsonb_build_object('person', sbs_person(m.account_id), 'at', m.created_at, 'mine', m.by_site, 'preview', left(m.body, 160),
        'unread', exists (select 1 from site_messages u where u.account_id = m.account_id and not u.by_site and u.read_at is null)) order by m.created_at desc), '[]'::jsonb)
      from (select distinct on (account_id) * from site_messages order by account_id, created_at desc) m),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state, 'zip', s.zip, 'kind', s.kind,
        'by', sbs_person(s.added_by), 'at', s.created_at,
        'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s));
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

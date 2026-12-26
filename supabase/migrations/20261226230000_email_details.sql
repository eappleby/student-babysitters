-- What the emails need to say plainly what is asked: the school someone
-- waiting chose, what an approved parent came for, and when a sit is.

create or replace function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb := '[]';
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
    if v_one is not null then v_mail := v_mail || v_one; end if;
    -- The leads of their schools hear of them, or the platform admin when there are none.
    select coalesce(jsonb_agg(jsonb_build_object('kind', 'waiting', 'to', t.email, 'from', v_name, 'school', t.school)), '[]'::jsonb) into v_one
    from (select a.email, min(h.name) as school from account_schools m join schools h on h.id = m.school_id join school_leads l on l.school_id = m.school_id join accounts a on a.id = l.account_id
      where m.account_id = p_me and a.status = 'active' and a.notify and a.email is distinct from v_mail -> 0 ->> 'to' group by a.email limit 3) t;
    v_mail := v_mail || case when jsonb_array_length(v_one) > 0 or jsonb_array_length(v_mail) > 0 then v_one
      else jsonb_build_array(jsonb_build_object('kind', 'waiting', 'admins', true, 'from', v_name,
        'school', (select min(h.name) from account_schools m join schools h on h.id = m.school_id where m.account_id = p_me and not h.pending))) end;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

create or replace function sbs_approved_mail(p_me text, p_other text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', 'approved', 'to', email, 'role', role, 'from', (select name from accounts where id = p_me)) from accounts where id = p_other
$$;

-- more is how many other dates of a repeat stand the same way. repeats says there are other dates at all.
-- change is read again, since r can be the row as it was before the change was asked for.
create or replace function sbs_tell(p_me text, r requests, p_kind text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('kind', p_kind, 'to', o.email, 'from', (select name from accounts where id = p_me), 'sitter', r.sitter_name, 'id', r.id,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'asked', r.status = 'sent',
    'change', case when p_kind = 'change' then (select q.change from requests q where q.id = r.id) end,
    'repeats', exists (select 1 from requests q where q.series = r.series and q.id <> r.id),
    'more', (select count(*) from requests q where q.series = r.series and q.id <> r.id and q.status = case p_kind when 'request' then 'sent' else p_kind end))
  from accounts o where o.id = case when r.from_id = p_me then r.to_id else r.from_id end and o.notify
$$;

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

-- A school the admin approves is led by the parent who added it. See ADR 43.

create or replace function sbs_admin_decide_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  v_lead text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not exists (select 1 from schools where id = v_id and pending) then return sbs_no('not_found'); end if;
  if sbs_bool(p, 'approve') then update schools set pending = false where id = v_id; else delete from schools where id = v_id; end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, case when sbs_bool(p, 'approve') then 'admin_approve_school' else 'admin_decline_school' end, jsonb_build_object('school', v_id));
  -- Whoever added it, and still has it, leads it. That approves nobody: someone on the waitlist stays there, and hears of it once let in.
  if sbs_bool(p, 'approve') then
    insert into school_leads (school_id, account_id)
    select s.id, a.id from schools s join accounts a on a.id = s.added_by and a.status = 'active' join account_schools m on m.account_id = a.id and m.school_id = s.id
    where s.id = v_id on conflict do nothing returning account_id into v_lead;
  end if;
  return jsonb_build_object('ok', true, '_mail', (select jsonb_build_object('kind', 'lead', 'to', a.email, 'from', (select name from accounts where id = p_me), 'school', s.name)
    from accounts a, schools s where a.id = v_lead and s.id = v_id and a.id <> p_me and not a.by_link));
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

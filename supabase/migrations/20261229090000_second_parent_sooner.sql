-- A second parent can be added before the family is approved. Someone not approved yet can write to fewer addresses a day. See ADR 54.

create or replace function sbs_add_partner(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p ->> 'email', '')));
  v_name text := sbs_line(p, 'name', 80);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if not sbs_owner(p_me, p) then return sbs_no('owner'); end if;
  if v_name = '' then return sbs_no('fields'); end if;
  if not sbs_email_ok(e) then return sbs_no('email'); end if;
  if exists (select 1 from accounts where email = e) or exists (select 1 from partners where email = e and account_id <> p_me) then return sbs_no('has_account'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'add_partner' and created_at > now() - interval '1 day') >= (case when sbs_guest(p_me) then 2 else 5 end) then return sbs_no('slow_down'); end if;
  insert into audit_log (actor_id, action) values (p_me, 'add_partner');
  delete from partners where account_id = p_me;
  insert into partners (email, account_id, name) values (e, p_me, v_name);
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', jsonb_build_object('kind', 'partner', 'to', e, 'from', (select name from accounts where id = p_me)));
end $$;

-- The page of someone waiting no longer lists their schools.
drop function sbs_standing(text, jsonb);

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

-- The page of a parent who joined from the link of one of the reader's students says so, for the reader to confirm or decline.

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
    'since', a.created_at, 'joined', (select s.first_name from sbs_notices(p_me) n join sitters s on s.id = n.sitter where n.kind = 'joined' and n.who = a.id), 'tie', sbs_tie(p_me, a.id), 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(p_me, a.id), 'blocked', sbs_blocked(p_me, a.id), 'trusted', sbs_trusts(p_me, a.id), 'schools', sbs_family_schools(p_me, a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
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

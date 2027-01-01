-- Whether a text has the name of a kid of either family: one they saved, or one of their students. Only as it is written
-- with a capital, since some names are also words. See ADR 81.
create function sbs_names_kid(t text, p_a text, p_b text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from (
      select k ->> 'name' as name from accounts a, jsonb_array_elements(a.kids) k where a.id in (p_a, p_b)
      union select s.first_name from sitters s where s.account_id in (p_a, p_b)) n
    where length(split_part(btrim(n.name), ' ', 1)) > 1
      and t ~ ('\m' || regexp_replace(initcap(split_part(btrim(n.name), ' ', 1)), '([^[:alnum:]])', '\\\1', 'g') || '\M'))
$$;

create or replace function sbs_refer_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_family text;
  v_note text := sbs_txt(p, 'note', 300);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select from_id into v_family from requests where id = sbs_key(p ->> 'id') and to_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_note = '' then
    delete from family_referrals where account_id = v_family and author_id = p_me;
    return jsonb_build_object('ok', true);
  end if;
  if not sbs_may_refer_family(p_me, v_family) then return sbs_no('not_found'); end if;
  if sbs_reach(v_note) then return sbs_no('reach'); end if;
  -- Asked about once, and kept if the parent says so. Nothing is said of which word it is.
  if not coalesce(sbs_bool(p, 'sure'), false) and sbs_names_kid(v_note, p_me, v_family) then return jsonb_build_object('ok', true, 'named', true); end if;
  insert into family_referrals (account_id, author_id, note) values (v_family, p_me, v_note)
  on conflict (account_id, author_id) do update set note = excluded.note;
  return jsonb_build_object('ok', true);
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

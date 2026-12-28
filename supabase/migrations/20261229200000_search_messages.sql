-- With q, each conversation the member can see that has those words in a message, with the newest of them. See ADR 60.

create or replace function sbs_talks(p_me text, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_q text := lower(sbs_line(p, 'q', 80));
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'talks', (
    select coalesce(jsonb_agg(jsonb_build_object('other', case when x.hid then sbs_other(p_me, (select r from requests r where r.id = x.rid)) else sbs_person(p_me, x.other) end, 'at', x.created_at, 'mine', x.author_id = p_me, 'preview', case when strpos(lower(x.body), v_q) > 30 then '…' || substr(x.body, strpos(lower(x.body), v_q) - 20, 240) else left(x.body, 240) end,
      'unread', not x.hid and exists (select 1 from requests r where p_me in (r.from_id, r.to_id) and x.other in (r.from_id, r.to_id) and sbs_has_news(p_me, r))) order by x.created_at desc), '[]'::jsonb)
    from (select distinct on (y.line) y.other, y.rid, y.hid, m.* from (select z.*, case when z.hid then z.key else z.other end as line
        from (select r.id as rid, coalesce(r.sitter_id, r.id) as key, sbs_hidden(p_me, r) as hid, case when r.from_id = p_me then r.to_id else r.from_id end as other from requests r where p_me in (r.from_id, r.to_id)) z) y
      join messages m on m.request_id = y.rid where v_q = '' or strpos(lower(m.body), v_q) > 0 order by y.line, m.created_at desc) x));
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

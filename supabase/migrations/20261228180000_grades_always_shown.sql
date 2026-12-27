-- Parents with a kid in the same grade at the same school always see each
-- other. Nobody is asked. See ADR 35.

create or replace function sbs_classes(p_me text, p_other text default null) returns table (id text, school_id text, school text, grade int) language sql stable security definer set search_path = public, pg_temp as $$
  select t.account_id, s.id, s.name, sbs_school_year() + 12 - y
  from accounts me join account_schools m on m.account_id = me.id join account_schools t on t.school_id = m.school_id and t.account_id <> me.id
    join accounts a on a.id = t.account_id join schools s on s.id = m.school_id, unnest(m.class_years) y
  where me.id = p_me and (p_other is null or t.account_id = p_other) and y = any (t.class_years) and y >= sbs_school_year() and not s.pending
    and not me.by_link and not a.by_link and a.status = 'active' and not sbs_blocked(p_me, a.id)
$$;

create or replace function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'home', a.home, 'zip', a.zip, 'located', a.lat is not null, 'notify', a.notify,
    'role', a.role, 'kids', sbs_kids_out(a.kids),
    -- A new school year has begun since a kid's grade was last looked at.
    'new_year', exists (select 1 from jsonb_array_elements(a.kids) k where (k ->> 'class_year')::int >= sbs_school_year() and (k ->> 'year')::int < sbs_school_year()), 'welcomed', a.welcomed_at is not null,
    'schools', sbs_own_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    'partner', (select jsonb_build_object('name', x.name, 'email', x.email, 'joined', x.agreed_at is not null) from partners x where x.account_id = a.id),
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', sbs_named(p_id, o.id)) order by sbs_named(p_id, o.id), o.id), '[]'::jsonb) from blocks b join accounts o on o.id = b.other_id where b.account_id = a.id),
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_new(a.id))
  from accounts a where a.id = p_id
$$;

drop function sbs_show_grades(text, jsonb);
alter table accounts drop column show_grades;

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

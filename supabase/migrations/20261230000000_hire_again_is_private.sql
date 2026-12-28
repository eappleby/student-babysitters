-- Whether a parent would hire a student again is for the student's own parent, who sees it on the booking. No count of it, or of families, is sent
-- to anyone. See ADR 64.

create or replace function sbs_card(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'pronouns', s.pronouns, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training),
    'training_on', s.training_on, 'training_other', s.training_other,
    'helps', to_jsonb(s.helps), 'skills', s.skills, 'needs_ride', s.needs_ride, 'paused', s.paused, 'hidden', s.hidden,
    'mine', s.account_id = p_me, 'about', s.about, 'parent_is', s.parent_is, 'draft', s.draft,
    -- What another parent wrote, for the tile: from one who hired them if there is one, then the newest.
    'quote', (select jsonb_build_object('note', r.note, 'name', sbs_named(p_me, a.id), 'relation', r.relation)
              from recommendations r join accounts a on a.id = r.author_id
              where r.sitter_id = s.id and a.status = 'active' and r.note <> ''
              order by (r.relation = 'hired') desc, r.created_at desc limit 1),
    'parent', sbs_person(p_me, s.account_id), 'second', sbs_second(p_me, s.account_id), 'schools', sbs_family_schools(p_me, s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= sbs_today()),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id), 'tie', sbs_tie(p_me, s.account_id),
    'hired_at', sbs_hired_at(p_me, s),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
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

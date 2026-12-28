-- Every booking asked for in a conversation is a small box among its messages, so each comes with when it was asked for and
-- answered, over or not. See ADR 60.

create or replace function sbs_talk(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_other text := sbs_key(p ->> 'id');
  v_hid boolean := false;
  v_ids text[];
  v_one requests;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- By the student asked about, while their parent is not named. Once they are, it is the conversation with them.
  select * into v_one from requests where from_id = p_me and coalesce(sitter_id, id) = v_other order by last_at desc limit 1;
  if found then
    v_hid := sbs_hidden(p_me, v_one);
    v_other := v_one.to_id;
  end if;
  select array_agg(r.id) into v_ids from requests r where (r.from_id, r.to_id) in ((p_me, v_other), (v_other, p_me))
    and case when v_hid then r.from_id = p_me and coalesce(r.sitter_id, r.id) = coalesce(v_one.sitter_id, v_one.id) else not sbs_hidden(p_me, r) end;
  if v_ids is null then return sbs_no('not_found'); end if;
  update requests set from_read_at = now() where id = any (v_ids) and from_id = p_me;
  update requests set to_read_at = now() where id = any (v_ids) and to_id = p_me;
  return jsonb_build_object('ok', true, 'unread', sbs_new(p_me), 'talk', jsonb_build_object('other', case when v_hid then sbs_other(p_me, v_one) else sbs_person(p_me, v_other) end,
    'blocked', not v_hid and exists (select 1 from blocks where account_id = p_me and other_id = v_other),
    'open', exists (select 1 from requests where id = any (v_ids) and status in ('sent', 'accepted', 'chat')) and not sbs_blocked(p_me, v_other) and sbs_active(v_other),
    -- They came by a link and wrote, and nobody has confirmed them.
    'unconfirmed', sbs_newcomer(v_other) and not sbs_trusts(p_me, v_other) and exists (select 1 from requests where from_id = v_other and to_id = p_me)
      and not exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_other and v.confirmed_at is not null and v.declined_at is null),
    'bookings', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', sbs_called(p_me, r), 'avatar', s.avatar, 'color', s.color, 'asked', r.from_id = p_me, 'series', r.series, 'at', r.created_at, 'state_at', r.state_at, 'over', sbs_over(r), 'day', r.day,
        'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'), 'status', r.status, 'who', r.who, 'kids', r.kids, 'rate', r.rate, 'area', r.area,
        'change', case when r.change is null then null when r.change ->> 'by' = p_me then 'mine' else 'theirs' end) order by r.day, r.start_time), '[]'::jsonb)
      from (select * from requests where id = any (v_ids) and day is not null order by created_at desc, day limit 100) x join requests r on r.id = x.id left join sitters s on s.id = r.sitter_id),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body, 'at', m.created_at,
        'signed', case when sbs_full_name(p_me, m.author_id) then m.signed else sbs_short(m.signed) end,
        -- What it began: a booking, or a question about a sitter.
        'about', case when m.created_at = m.began then jsonb_build_object('sitter', m.sitter_name, 'booking', case when m.day is not null then m.request_id end, 'day', m.day,
          'start', to_char(m.start_time, 'HH24:MI'), 'end', to_char(m.end_time, 'HH24:MI')) end) order by m.created_at), '[]'::jsonb)
      from (select m.*, r.created_at as began, case when r.sitter_name = '' then '' else sbs_called(p_me, r) end as sitter_name, r.status, r.day, r.start_time, r.end_time from messages m join requests r on r.id = m.request_id
        where r.id = any (v_ids) order by m.created_at desc limit 500) m)));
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

-- Student Babysitters. The first schema.
--
-- Every table has row level security on and no policy, and anon and
-- authenticated hold no rights, so nothing here is readable through
-- Supabase's public API. The only way in is the sbs_ functions, which only
-- the service key may run. The Pages Functions hold that key, work out who
-- is signed in, and pass that account as p_me. Each function decides for
-- itself what p_me may see or change, and reads everything else it is given
-- from p as untrusted text.
--
-- Every account belongs to an adult. A student who babysits is a row in
-- sitters, kept by their parent's account, and never signs in.

-- Every id is a 4 letter prefix that says what it names, an underscore, and
-- 16 random letters and digits, such as sitr_4fK9mQ2xLb7TnY0c. The random
-- part comes from the bytes of UUIDs, skipping the two that are not random.
create function sbs_id(p_prefix text) returns text language sql volatile as $$
  select p_prefix || '_' || string_agg(
    substr('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz', 1 + get_byte(r.b, i) % 62, 1), '')
  from (select uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()) as b) r,
    unnest(array[0, 1, 2, 3, 4, 5, 7, 9, 10, 11, 12, 13, 14, 15, 16, 17]) i
$$;

create table accounts (
  id text primary key default sbs_id('acct'),
  email text not null unique
    check (email = lower(email) and length(email) <= 320 and email ~ '^[^@[:space:]\\]+@[^@[:space:]\\]+\.[^@[:space:]\\]+$'),
  email_hash text not null default '',
  name text not null default '' check (length(name) <= 80),
  phone text not null default '' check (length(phone) <= 30),
  zip text not null default '' check (zip ~ '^([0-9]{5})?$'),
  -- Their home, as they typed it and as a point rounded to about a block.
  -- Only they ever see the address. The point is what distances are measured from.
  address text not null default '' check (length(address) <= 200),
  lat double precision,
  lng double precision,
  -- The last other address they searched from, so a search run again is not looked up again.
  place text not null default '',
  place_lat double precision,
  place_lng double precision,
  place_zip text not null default '',
  -- How many addresses they have had looked up today.
  lookups int not null default 0,
  lookups_day date,
  -- How many times their typing has asked for suggestions today.
  suggests int not null default 0,
  suggests_day date,
  status text not null default 'active' check (status in ('active', 'suspended')),
  verified_at timestamptz,
  notify boolean not null default true,
  -- Joined from a sitter's link, and neither confirmed by that sitter's
  -- parent nor invited by a member since. They see the sitters whose links
  -- they opened and no others.
  by_link boolean not null default false,
  welcomed_at timestamptz,
  created_at timestamptz not null default now(),
  seen_at timestamptz
);
create index accounts_email_hash on accounts (email_hash);

-- The SHA-256 of the email, which is what a browser sends when it checks
-- someone's contacts, so addresses that are not members never arrive here.
create function sbs_hash_email() returns trigger language plpgsql as $$
begin
  new.email_hash := encode(sha256(convert_to(new.email, 'UTF8')), 'hex');
  return new;
end $$;
create trigger accounts_hash_email before insert or update of email on accounts
  for each row execute function sbs_hash_email();

-- Who asked whom to join. Everyone who invited a person before they joined
-- is named on that person's page, for good.
create table invitations (
  id text primary key default sbs_id('invt'),
  inviter_id text not null references accounts (id) on delete cascade,
  email text not null check (email = lower(email) and length(email) <= 320),
  name text not null default '' check (length(name) <= 80),
  account_id text references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  unique (inviter_id, email)
);
create index invitations_email on invitations (email);
create index invitations_account on invitations (account_id);

-- People a member already knows: found in their contacts, or invited when
-- already here. Private to account_id.
create table connections (
  account_id text not null references accounts (id) on delete cascade,
  other_id text not null references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (account_id, other_id),
  check (account_id <> other_id)
);

-- A school is a label to filter by. It gates nothing.
create table schools (
  id text primary key default sbs_id('schl'),
  name text not null check (length(name) between 1 and 120),
  city text not null check (length(city) between 1 and 80),
  state text not null check (state ~ '^[A-Z]{2}$'),
  district text not null default '' check (length(district) <= 120),
  created_at timestamptz not null default now()
);
create unique index schools_name_place on schools (lower(name), lower(city), state);

create table account_schools (
  account_id text not null references accounts (id) on delete cascade,
  school_id text not null references schools (id) on delete cascade,
  primary key (account_id, school_id)
);

create table school_requests (
  id text primary key default sbs_id('sreq'),
  account_id text references accounts (id) on delete cascade,
  email text not null,
  name text not null default '',
  school text not null,
  city text not null,
  state text not null,
  district text not null default '',
  note text not null default '',
  status text not null default 'pending' check (status in ('pending', 'approved', 'declined')),
  school_id text references schools (id) on delete set null,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);

create table sitters (
  id text primary key default sbs_id('sitr'),
  account_id text not null references accounts (id) on delete cascade,
  first_name text not null check (length(first_name) between 1 and 40),
  -- What the account's owner is to the student.
  parent_is text not null default 'parent'
    check (parent_is in ('mom', 'dad', 'parent', 'guardian', 'grandmother', 'grandfather', 'aunt', 'uncle')),
  -- A page still being filled in. Only its own parent sees it. steps are
  -- the parts of the form they have saved so far.
  draft boolean not null default false,
  steps text[] not null default '{}'
    check (steps <@ array['name', 'kind', 'kids', 'price', 'area', 'hours', 'training', 'about', 'seen']),
  -- The year they finish 12th grade, so the grade moves up by itself.
  class_year int not null check (class_year between 2020 and 2100),
  -- sitter: on their own. helper: an adult of the house stays home.
  -- with_adult: the sitter's own parent comes along.
  level text not null default 'helper' check (level in ('helper', 'sitter', 'with_adult')),
  -- Dollars an hour for one child, and what each further child adds. Only
  -- a draft may have no price.
  rate int check (rate between 0 and 200),
  rate_extra int not null default 0 check (rate_extra between 0 and 50),
  -- How far from home they go, in miles, and any ZIP codes they go to
  -- whatever the distance. Other parents are never shown either. A search
  -- only learns whether an address is inside.
  -- Null for a sitter who goes only to the ZIP codes named.
  travel_miles numeric default 1 check (travel_miles between 0.25 and 25),
  zips text[] not null default '{}',
  -- The avatar that stands for them, and its background. There are no photos of students.
  avatar text not null default 'bear'
    check (avatar in ('bear', 'cat', 'fox', 'owl', 'panda', 'rabbit', 'frog', 'penguin', 'koala', 'lion')),
  color text not null default 'sky'
    check (color in ('sky', 'mint', 'butter', 'peach', 'pink', 'lilac', 'sand', 'aqua')),
  pronouns text not null default '' check (pronouns in ('', 'she', 'he', 'they')),
  about text not null default '' check (length(about) <= 600),
  -- school is ages 5 to 7 and older is 8 and up.
  ages text[] not null default '{}' check (ages <@ array['infant', 'toddler', 'preschool', 'school', 'older']),
  max_kids int not null default 2 check (max_kids between 1 and 6),
  training text[] not null default '{}' check (training <@ array['course', 'cpr', 'first_aid', 'epinephrine']),
  -- When each was finished, for the ones with a date: {"cpr": "2026-05-02"}.
  training_on jsonb not null default '{}',
  -- Any other training, at most five: [{"name": "Water safety", "on": "2026-05-02"}].
  training_other jsonb not null default '[]',
  -- The hours they are free in an ordinary week: day of the week, 0 for
  -- Sunday, to a start and an end, such as {"5": ["17:00", "22:00"]}.
  -- sitter_days changes a single date.
  hours jsonb not null default '{}',
  -- Who may see the page, as their parent chose: every member, parents
  -- with a kid at one of the family's schools, or only parents the
  -- sitter's parent knows. Each choice takes in the ones after it.
  visible_to text not null default 'everyone' check (visible_to in ('everyone', 'school', 'known')),
  -- The longest one sit may run, in hours.
  max_hours int not null default 4 check (max_hours between 1 and 12),
  needs_ride boolean not null default false,
  helps text[] not null default '{}' check (helps <@ array['homework', 'bedtime', 'dinner']),
  skills text not null default '' check (length(skills) <= 200),
  paused boolean not null default false,
  -- Set by the platform admin, usually while a report is looked into.
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (draft or rate is not null)
);
create index sitters_account on sitters (account_id);

-- One date that differs from the ordinary week: not free, or free at other hours.
create table sitter_days (
  sitter_id text not null references sitters (id) on delete cascade,
  day date not null,
  off boolean not null default false,
  start_time time,
  end_time time,
  primary key (sitter_id, day),
  check (off or (start_time is not null and end_time is not null and end_time > start_time))
);

-- A sitter a member has hearted, to find again. Theirs alone: nobody is told.
create table saved (
  account_id text not null references accounts (id) on delete cascade,
  sitter_id text not null references sitters (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (account_id, sitter_id)
);

-- One adult vouching for one sitter, under their own name.
create table recommendations (
  id text primary key default sbs_id('recm'),
  sitter_id text not null references sitters (id) on delete cascade,
  author_id text not null references accounts (id) on delete cascade,
  relation text not null check (relation in ('hired', 'friend', 'neighbor', 'coach', 'other')),
  note text not null default '' check (length(note) <= 300),
  created_at timestamptz not null default now(),
  unique (sitter_id, author_id)
);

-- Someone the sitter's parent asked for a referral. It is answered by a row
-- in recommendations, or put away by the one asked. account_id is empty
-- until an address that was invited signs in.
create table referral_asks (
  sitter_id text not null references sitters (id) on delete cascade,
  email text not null,
  account_id text references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  declined_at timestamptz,
  primary key (sitter_id, email)
);
create index referral_asks_account on referral_asks (account_id);

-- The link a family shares for one sitter, at /s/<token>. A new one ends the last.
create table sitter_links (
  sitter_id text primary key references sitters (id) on delete cascade,
  token text not null unique,
  created_at timestamptz not null default now()
);

-- Who came by a sitter's link. It lets that address sign in, and lets that
-- account see that sitter. account_id is empty until the address is proved.
-- declined_at is set when the sitter's parent turned them away.
create table link_visits (
  sitter_id text not null references sitters (id) on delete cascade,
  email text not null check (length(email) <= 320),
  account_id text references accounts (id) on delete cascade,
  created_at timestamptz not null default now(),
  declined_at timestamptz,
  primary key (sitter_id, email)
);
create index link_visits_email on link_visits (email);
create index link_visits_account on link_visits (account_id);

-- One parent asking another about a sitter. It carries the conversation.
-- A row with status chat is a conversation alone: one parent writing to
-- another with no date asked for, and nothing to accept or decline.
create table requests (
  id text primary key default sbs_id('rqst'),
  sitter_id text references sitters (id) on delete set null,
  sitter_name text not null,
  from_id text not null references accounts (id) on delete cascade,
  to_id text not null references accounts (id) on delete cascade,
  day date,
  start_time time,
  end_time time,
  kids int not null default 1 check (kids between 1 and 8),
  -- How many of the kids are of each age, and which animals are at home: {"school": 2}, {"cat": 1}.
  who jsonb not null default '{}',
  -- No animals is {}. Null is not asked.
  pets jsonb,
  parent_home boolean not null default false,
  -- Dollars an hour for this many kids, as the sitter's page said when the request was sent.
  rate int,
  status text not null default 'sent' check (status in ('sent', 'accepted', 'declined', 'canceled', 'chat')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  last_at timestamptz not null default now(),
  last_by text,
  from_read_at timestamptz,
  to_read_at timestamptz,
  -- From the parent who hired, once the day has come. The note goes to the sitter's parent alone.
  hire_again boolean,
  feedback_note text not null default '' check (length(feedback_note) <= 500),
  feedback_at timestamptz,
  check (from_id <> to_id)
);
create index requests_from on requests (from_id);
create index requests_to on requests (to_id);
create index requests_sitter on requests (sitter_id);

create table messages (
  id text primary key default sbs_id('mesg'),
  request_id text not null references requests (id) on delete cascade,
  author_id text not null references accounts (id) on delete cascade,
  body text not null check (length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index messages_request on messages (request_id, created_at);

create table reports (
  id text primary key default sbs_id('rprt'),
  reporter_id text not null references accounts (id) on delete cascade,
  account_id text references accounts (id) on delete set null,
  sitter_id text references sitters (id) on delete set null,
  request_id text references requests (id) on delete set null,
  reason text not null check (length(reason) between 1 and 1000),
  status text not null default 'open' check (status in ('open', 'closed')),
  admin_note text not null default '',
  created_at timestamptz not null default now(),
  closed_at timestamptz
);

-- What the platform admin did, and the few member actions worth counting.
create table audit_log (
  id bigint generated always as identity primary key,
  actor_id text,
  action text not null,
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index audit_actor on audit_log (actor_id, action, created_at);

alter table accounts enable row level security;
alter table invitations enable row level security;
alter table connections enable row level security;
alter table schools enable row level security;
alter table account_schools enable row level security;
alter table school_requests enable row level security;
alter table sitters enable row level security;
alter table sitter_days enable row level security;
alter table saved enable row level security;
alter table recommendations enable row level security;
alter table requests enable row level security;
alter table messages enable row level security;
alter table reports enable row level security;
alter table audit_log enable row level security;
alter table referral_asks enable row level security;
alter table sitter_links enable row level security;
alter table link_visits enable row level security;

revoke all on accounts, invitations, connections, schools, account_schools, school_requests, sitters, sitter_days, saved,
  recommendations, requests, messages, reports, audit_log, referral_asks, sitter_links, link_visits from anon, authenticated;

-- ---------------------------------------------------------------------
-- Reading what a request sent. None of these raise on bad input.
-- ---------------------------------------------------------------------

create function sbs_no(p_reason text) returns jsonb language sql immutable as $$
  select jsonb_build_object('ok', false, 'reason', p_reason)
$$;

-- One line of text: trimmed, runs of white space made one space.
create function sbs_line(p jsonb, k text, n int) returns text language sql immutable as $$
  select left(btrim(regexp_replace(coalesce(p ->> k, ''), '[[:space:]]+', ' ', 'g')), n)
$$;

create function sbs_txt(p jsonb, k text, n int) returns text language sql immutable as $$
  select left(btrim(coalesce(p ->> k, '')), n)
$$;

create function sbs_int(p jsonb, k text) returns int language sql immutable as $$
  select case when p ->> k ~ '^-?[0-9]{1,6}$' then (p ->> k)::int end
$$;

create function sbs_bool(p jsonb, k text) returns boolean language sql immutable as $$
  select coalesce(p ->> k, '') = 'true'
$$;

-- An id as it arrived, when it has the shape of one. Anything else is null.
create function sbs_key(t text) returns text language sql immutable as $$
  select case when t ~ '^[a-z]{4}_[0-9A-Za-z]{16}$' then t end
$$;

create function sbs_date(t text) returns date language plpgsql immutable as $$
begin
  if t ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return t::date; end if;
  return null;
exception when others then
  return null;
end $$;

create function sbs_time(t text) returns time language plpgsql immutable as $$
begin
  if t ~ '^[0-9]{2}:[0-9]{2}$' then return t::time; end if;
  return null;
exception when others then
  return null;
end $$;

-- The values of an array in p that are on the list, and nothing else.
create function sbs_pick(p jsonb, k text, allowed text[]) returns text[] language sql immutable as $$
  select coalesce(array_agg(distinct x), '{}')
  from jsonb_array_elements_text(case when jsonb_typeof(p -> k) = 'array' then p -> k else '[]'::jsonb end) x
  where x = any (allowed)
$$;

-- The 5 digit ZIP codes in an array in p, at most twelve.
create function sbs_zips(p jsonb, k text) returns text[] language sql immutable as $$
  select coalesce(array_agg(z), '{}') from (
    select distinct x as z
    from jsonb_array_elements_text(case when jsonb_typeof(p -> k) = 'array' then p -> k else '[]'::jsonb end) x
    where x ~ '^[0-9]{5}$' order by 1 limit 12) t
$$;

create function sbs_num(p jsonb, k text) returns double precision language sql immutable as $$
  select case when p ->> k ~ '^-?[0-9]{1,3}(\.[0-9]{1,8})?$' then (p ->> k)::double precision end
$$;

-- An ordinary week of hours as it arrived, keeping only the days that hold a start and a later end.
create function sbs_hours(j jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(d::text, jsonb_build_array(j -> d::text ->> 0, j -> d::text ->> 1)), '{}'::jsonb)
  from generate_series(0, 6) d
  where jsonb_typeof(j -> d::text) = 'array' and sbs_time(j -> d::text ->> 0) is not null
    and sbs_time(j -> d::text ->> 1) > sbs_time(j -> d::text ->> 0)
$$;

-- Miles between two points.
create function sbs_miles(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision)
returns double precision language sql immutable as $$
  select 3958.8 * 2 * asin(least(1, sqrt(power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2))))
$$;

-- Counts by name, such as {"school": 2}, keeping the names allowed and whole numbers from 1 to 9.
create function sbs_counts(j jsonb, allowed text[]) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, (j ->> k)::int), '{}'::jsonb) from unnest(allowed) k
  where jsonb_typeof(j) = 'object' and j ->> k ~ '^[1-9]$'
$$;

create function sbs_email_ok(e text) returns boolean language sql immutable as $$
  select e is not null and length(e) <= 320 and e ~ '^[^@[:space:]\\]+@[^@[:space:]\\]+\.[^@[:space:]\\]+$'
$$;

-- ---------------------------------------------------------------------
-- Pieces the functions below share.
-- ---------------------------------------------------------------------

-- The year the school year that is running ends. It turns over on July 1.
create function sbs_school_year() returns int language sql stable as $$
  select extract(year from now() + interval '6 months')::int
$$;

create function sbs_active(p_me text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from accounts where id = p_me and status = 'active')
$$;

create function sbs_person(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', id, 'name', name, 'verified', verified_at is not null, 'by_link', by_link) from accounts where id = p_id
$$;

create function sbs_invited_by(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name) order by i.created_at), '[]'::jsonb)
  from invitations i join accounts a on a.id = i.inviter_id
  where i.account_id = p_id and a.status = 'active'
$$;

create function sbs_family_schools(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state,
    'district', s.district) order by s.name), '[]'::jsonb)
  from account_schools x join schools s on s.id = x.school_id
  where x.account_id = p_id
$$;

-- Whether p_me already knows p_other: from their contacts, or by an invitation either way.
create function sbs_knows(p_me text, p_other text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from connections where account_id = p_me and other_id = p_other)
    or exists (select 1 from invitations where inviter_id = p_me and account_id = p_other)
    or exists (select 1 from invitations where inviter_id = p_other and account_id = p_me)
$$;

-- Whether they joined from a link and nobody has confirmed or invited them since.
create function sbs_guest(p_me text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select by_link from accounts where id = p_me), true)
$$;

create function sbs_unread_talk(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::int from requests r
  where p_me in (r.from_id, r.to_id) and r.last_by is distinct from p_me
    and coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity') < r.last_at
$$;


-- The sitters this member was asked to write a referral for and has not answered.
create function sbs_asks(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('sitter_id', s.id, 'sitter', s.first_name, 'avatar', s.avatar, 'color', s.color,
    'parent_is', s.parent_is, 'parent', sbs_person(s.account_id)) order by r.created_at desc), '[]'::jsonb)
  from referral_asks r join sitters s on s.id = r.sitter_id
  where r.account_id = p_me and r.declined_at is null and not s.hidden and not s.paused and not s.draft and sbs_active(s.account_id)
    and not exists (select 1 from recommendations x where x.sitter_id = s.id and x.author_id = p_me)
$$;

-- Parents who joined from the link of one of this member's sitters and wait to be confirmed.
create function sbs_joined(p_me text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'sitters', x.sitters, 'avatar', x.face ->> 0, 'color', x.face ->> 1) order by x.at desc), '[]'::jsonb)
  from (select a.id, a.name, string_agg(s.first_name, ' and ' order by s.first_name) as sitters, max(v.created_at) as at,
      to_jsonb(string_to_array(min(s.avatar || ' ' || s.color), ' ')) as face
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = v.account_id
    where s.account_id = p_me and v.declined_at is null and a.by_link and a.status = 'active' and a.name <> '' group by a.id, a.name) x
$$;

-- The number on Messages: what is unread, what they were asked for, and who waits to be confirmed.
create function sbs_unread(p_me text) returns int language sql stable security definer set search_path = public, pg_temp as $$
  select sbs_unread_talk(p_me) + jsonb_array_length(sbs_asks(p_me)) + jsonb_array_length(sbs_joined(p_me))
$$;

create function sbs_me(p_id text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', a.id, 'email', a.email, 'name', a.name, 'phone', a.phone, 'address', a.address, 'located', a.lat is not null, 'notify', a.notify,
    'verified', a.verified_at is not null, 'welcomed', a.welcomed_at is not null,
    'schools', sbs_family_schools(a.id),
    'sitters', (select count(*) from sitters s where s.account_id = a.id),
    'by_link', a.by_link,
    -- What a new member came for: a referral they were asked for, or the sitter whose link they opened.
    'start', case when a.welcomed_at is null then coalesce(
      (select '/sitters/' || r.sitter_id || '/refer' from referral_asks r where r.account_id = a.id order by r.created_at desc limit 1),
      (select '/sitters/' || v.sitter_id from link_visits v where v.account_id = a.id and v.declined_at is null order by v.created_at desc limit 1)) end,
    'unread', sbs_unread(a.id))
  from accounts a where a.id = p_id
$$;

-- The hours a sitter is free on one date: that date's own row when there
-- is one, else the ordinary week. Null when they are not free.
create function sbs_window(s sitters, d date) returns time[] language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when x.sitter_id is not null then case when x.off then null else array[x.start_time, x.end_time] end
    when s.hours ? (extract(dow from d)::int)::text then array[
      (s.hours -> (extract(dow from d)::int)::text ->> 0)::time, (s.hours -> (extract(dow from d)::int)::text ->> 1)::time]
  end
  from (select 1) one left join sitter_days x on x.sitter_id = s.id and x.day = d
$$;

-- Whether a sit fits: inside that date's hours, no longer than the sitter
-- sits, and not across a request already accepted. With no times, whether
-- the date is free at all.
create function sbs_fits(s sitters, d date, st time, en time) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(x.w is not null
    and (st is null or en is null
      or (en > st and st >= x.w[1] and en <= x.w[2] and extract(epoch from (en - st)) <= s.max_hours * 3600))
    and not exists (select 1 from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day = d
      and (st is null or en is null or q.start_time is null or q.end_time is null
        or (q.start_time < en and q.end_time > st))), false)
  from (select sbs_window(s, d) as w) x
$$;

-- Whether a sitter comes to a point: within their distance of home, or in a ZIP code they named.
create function sbs_in_area(s sitters, p_lat double precision, p_lng double precision, p_zip text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select (p_zip is not null and p_zip = any (s.zips))
    or exists (select 1 from accounts a where a.id = s.account_id and a.lat is not null and p_lat is not null
      and sbs_miles(a.lat, a.lng, p_lat, p_lng) <= s.travel_miles)
$$;

-- Whether p_me may see this sitter: their own always, anyone else's while
-- it is up, the parent's account is in good standing, and p_me is among
-- those the parent chose in visible_to.
--
-- Knowing is read from the sitter's parent's side: someone they invited,
-- who invited them, or who is in their own connections. A member cannot
-- let themselves in by adding the parent to their own contacts. A parent
-- with a request that is waiting or was accepted, which takes in every
-- family that has hired the sitter, keeps seeing them.
create function sbs_sees(p_me text, s sitters) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select s.account_id = p_me
    or (not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year() and sbs_active(s.account_id)
      and ((s.visible_to = 'everyone' and not sbs_guest(p_me))
        or sbs_knows(s.account_id, p_me)
        or exists (select 1 from link_visits v where v.sitter_id = s.id and v.account_id = p_me and v.declined_at is null)
        or (s.visible_to = 'school' and not sbs_guest(p_me) and exists (
          select 1 from account_schools mine join account_schools theirs on theirs.school_id = mine.school_id
          where mine.account_id = p_me and theirs.account_id = s.account_id))
        or exists (select 1 from requests q where q.sitter_id = s.id and q.from_id = p_me and q.status in ('sent', 'accepted'))))
$$;

-- What any member may know of a sitter. How far they go and the hours of
-- their week are not here: a search answers only whether a time and a place fit.
-- Someone who joined from a link writes a referral only when asked, or for a sitter they hired.
create function sbs_may_refer(p_me text, p_sitter text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not sbs_guest(p_me) or exists (select 1 from referral_asks where sitter_id = p_sitter and account_id = p_me)
    or exists (select 1 from requests where sitter_id = p_sitter and from_id = p_me and status = 'accepted' and day <= current_date)
$$;

create function sbs_card(p_me text, s sitters) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'pronouns', s.pronouns, 'avatar', s.avatar, 'color', s.color,
    'grade', 12 - (s.class_year - sbs_school_year()), 'level', s.level, 'rate', s.rate, 'rate_extra', s.rate_extra,
    'ages', to_jsonb(s.ages), 'max_kids', s.max_kids, 'max_hours', s.max_hours, 'training', to_jsonb(s.training),
    'training_on', s.training_on, 'training_other', s.training_other,
    'helps', to_jsonb(s.helps), 'skills', s.skills, 'needs_ride', s.needs_ride, 'paused', s.paused, 'hidden', s.hidden,
    'mine', s.account_id = p_me, 'about', s.about, 'parent_is', s.parent_is, 'draft', s.draft,
    -- What another parent wrote, for the tile: from one who hired them if there is one, then the newest.
    'quote', (select jsonb_build_object('note', r.note, 'name', a.name, 'relation', r.relation)
              from recommendations r join accounts a on a.id = r.author_id
              where r.sitter_id = s.id and a.status = 'active' and r.note <> ''
              order by (r.relation = 'hired') desc, r.created_at desc limit 1),
    'parent', sbs_person(s.account_id), 'schools', sbs_family_schools(s.account_id),
    'recs', (select count(*) from recommendations r join accounts a on a.id = r.author_id
             where r.sitter_id = s.id and a.status = 'active'),
    -- A sit counts once its day has come: asked for here, accepted here, and not canceled.
    'sits', (select count(*) from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day <= current_date),
    'families', (select count(distinct q.from_id) from requests q
                 where q.sitter_id = s.id and q.status = 'accepted' and q.day <= current_date),
    'repeat', (select count(distinct q.from_id) from requests q where q.sitter_id = s.id and q.hire_again),
    'known', s.account_id <> p_me and sbs_knows(p_me, s.account_id),
    'saved', exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
$$;

-- ---------------------------------------------------------------------
-- Signing in.
-- ---------------------------------------------------------------------

create function sbs_invited(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from invitations i join accounts a on a.id = i.inviter_id where i.email = e and a.status = 'active')
$$;

-- Came by a sitter's link in the last week.
create function sbs_came(e text) returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id
    where v.email = e and v.declined_at is null and v.created_at > now() - interval '7 days' and sbs_active(s.account_id))
$$;

-- The sitter a shared link opens, while their page is up.
create function sbs_linked(p_token text) returns setof sitters language sql stable security definer set search_path = public, pg_temp as $$
  select s.* from sitter_links l join sitters s on s.id = l.sitter_id
  where l.token = p_token and not s.hidden and not s.paused and not s.draft and s.class_year >= sbs_school_year()
    and sbs_active(s.account_id) and not sbs_guest(s.account_id)
$$;

-- What someone signed out is told about a link: a first name and an avatar.
create function sbs_link_card(p_token text) returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('first_name', first_name, 'avatar', avatar, 'color', color) from sbs_linked(p_token)
$$;

-- Whether to send an address a sign-in email: an active member's, an
-- invited one, one that came by a sitter's link, or the platform admin's.
-- At most ten emails to an address in 15 minutes, and fifty new addresses a
-- day from one link.
create function sbs_start(p_email text, p_token text, p_admin boolean) returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v_sitter text;
  v_key text := md5(e);
begin
  if not sbs_email_ok(e) then return false; end if;
  if exists (select 1 from accounts where email = e and status <> 'active') then return false; end if;
  select id into v_sitter from sbs_linked(p_token);
  if v_sitter is not null and (select count(*) from link_visits where sitter_id = v_sitter and created_at > now() - interval '1 day') < 50 then
    insert into link_visits (sitter_id, email) values (v_sitter, e) on conflict do nothing;
  end if;
  if not coalesce(p_admin, false) and not exists (select 1 from accounts where email = e) and not sbs_invited(e) and not sbs_came(e) then return false; end if;
  if (select count(*) from audit_log where actor_id = v_key and action = 'sign_in' and created_at > now() - interval '15 minutes') >= 10 then
    return false;
  end if;
  insert into audit_log (actor_id, action) values (v_key, 'sign_in');
  return true;
end $$;

-- The account for a proved address, made on the first sign in when the
-- address was invited or came by a link. p_admin is true for the platform admin, who needs neither.
create function sbs_session(p_email text, p_admin boolean) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e text := lower(btrim(coalesce(p_email, '')));
  v accounts;
begin
  select * into v from accounts where email = e;
  if not found then
    if not coalesce(p_admin, false) and not sbs_invited(e) and not sbs_came(e) then return sbs_no('not_invited'); end if;
    insert into accounts (email, name, by_link)
    values (e, coalesce((select name from invitations where email = e and name <> '' order by created_at limit 1), ''),
      not coalesce(p_admin, false) and not sbs_invited(e))
    on conflict (email) do nothing;
    select * into v from accounts where email = e;
    update invitations set account_id = v.id, accepted_at = now() where email = e and account_id is null;
  end if;
  if v.status <> 'active' then return sbs_no('suspended'); end if;
  update link_visits set account_id = v.id where email = e and account_id is null;
  update referral_asks set account_id = v.id where email = e and account_id is null;
  update accounts set seen_at = now() where id = v.id and (seen_at is null or seen_at < now() - interval '10 minutes');
  return jsonb_build_object('ok', true, 'me', sbs_me(v.id));
end $$;

-- ---------------------------------------------------------------------
-- A member's own account, and schools.
-- ---------------------------------------------------------------------

-- lat, lng and zip come from the Pages Function, which looked the address up. A page cannot set them.
create function sbs_update_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 80);
  v_address text := sbs_line(p, 'address', 200);
  v_ids text[];
  v_new boolean := exists (select 1 from accounts where id = p_me and by_link and welcomed_at is null);
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' then return sbs_no('name'); end if;
  update accounts set name = v_name, phone = sbs_line(p, 'phone', 30), address = v_address,
    lat = case when v_address = '' then null else round(sbs_num(p, 'lat')::numeric, 3) end,
    lng = case when v_address = '' then null else round(sbs_num(p, 'lng')::numeric, 3) end,
    zip = case when v_address <> '' and p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end,
    notify = case when p ->> 'notify' in ('true', 'false') then (p ->> 'notify')::boolean else notify end,
    welcomed_at = coalesce(welcomed_at, now())
  where id = p_me;
  if jsonb_typeof(p -> 'school_ids') = 'array' then
    select coalesce(array_agg(sbs_key(x)), '{}') into v_ids from jsonb_array_elements_text(p -> 'school_ids') x;
    delete from account_schools where account_id = p_me;
    insert into account_schools (account_id, school_id)
    select p_me, s.id from schools s where s.id = any (v_ids) limit 10;
  end if;
  -- The parent of the sitter whose link they came by is told there is someone to confirm.
  if v_new then
    select jsonb_build_object('kind', 'joined', 'to', a.email, 'from', v_name, 'sitter', s.first_name) into v_mail
    from link_visits v join sitters s on s.id = v.sitter_id join accounts a on a.id = s.account_id
    where v.account_id = p_me and v.declined_at is null and a.notify order by v.created_at desc limit 1;
  end if;
  return jsonb_build_object('ok', true, 'me', sbs_me(p_me), '_mail', v_mail);
end $$;

create function sbs_schools(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'city', city, 'state', state,
      'district', district) order by name), '[]'::jsonb) from schools),
    'pending', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'school', school, 'city', city, 'state', state)
      order by created_at), '[]'::jsonb) from school_requests where account_id = p_me and status = 'pending'));
end $$;

-- Asking for a school to be added. p_me is null from the signed out page,
-- and the request then carries a name and an email for the admin to invite.
create function sbs_school_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_school text := sbs_line(p, 'school', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
begin
  if p_me is not null then
    select email, name into v_email, v_name from accounts where id = p_me and status = 'active';
    if not found then return sbs_no('signed_out'); end if;
  elsif not sbs_email_ok(v_email) or v_name = '' then
    return sbs_no('fields');
  end if;
  if v_school = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' then return sbs_no('fields'); end if;
  if (select count(*) from school_requests where created_at > now() - interval '1 day') >= 50 then
    return sbs_no('busy');
  end if;
  if exists (select 1 from school_requests where email = v_email and lower(school) = lower(v_school) and status = 'pending') then
    return jsonb_build_object('ok', true, 'new', false);
  end if;
  insert into school_requests (account_id, email, name, school, city, state, district, note)
  values (p_me, v_email, v_name, v_school, v_city, v_state, sbs_line(p, 'district', 120), sbs_txt(p, 'note', 500));
  return jsonb_build_object('ok', true, 'new', true,
    '_mail', jsonb_build_object('kind', 'school', 'admins', true, 'from', v_name, 'school', v_school));
end $$;

-- ---------------------------------------------------------------------
-- Sitters.
-- ---------------------------------------------------------------------

-- The search. Every part of it is optional: a ZIP code, a day, a start and
-- an end time, and how many kids. With none of them it lists every sitter.
--
-- A sitter is left out when they watch fewer kids at once, sit nowhere near
-- the ZIP code, are not usually free at that time of the week, or already
-- have an accepted request that overlaps. Near means the same first three
-- digits. Each one comes back with the hourly price for that many kids, and
-- the total when both times were given.
-- The search: where, when and who, each of them optional. With none it
-- lists every sitter.
--
-- saved: true keeps only the sitters the member has hearted.
-- Where is a point the Pages Function looked up from an address. A sitter
-- is kept when the point is within the distance they go, or in a ZIP code
-- they named. When is a date, with or without times. Who is how many kids
-- and which ages. Each sitter comes back with the hourly price for that
-- many kids, the total when both times were given, and the hours they are
-- free on the date searched, which their calendar shows too. Nothing in the
-- answer says how far a sitter goes or what their usual week is.
create function sbs_sitters(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lat double precision := sbs_num(p, 'lat');
  v_lng double precision := sbs_num(p, 'lng');
  v_zip text := case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_kids int := least(greatest(coalesce(sbs_int(p, 'kids'), 1), 1), 8);
  v_ages text[] := sbs_pick(p, 'ages', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_hours numeric;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_start is not null and v_end is not null and v_end > v_start then
    v_hours := round(extract(epoch from (v_end - v_start)) / 900) / 4;
  end if;
  return jsonb_build_object('ok', true, 'hours', v_hours, 'kids', v_kids, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, x) || jsonb_build_object(
        'price', x.rate + x.rate_extra * (v_kids - 1),
        'total', round((x.rate + x.rate_extra * (v_kids - 1)) * v_hours),
        -- Their hours on the date searched. Left out when part of that date is already taken.
        'free', case when v_day is not null and not exists (select 1 from requests q
            where q.sitter_id = x.id and q.status = 'accepted' and q.day = v_day)
          then (select jsonb_build_array(to_char(f.w[1], 'HH24:MI'), to_char(f.w[2], 'HH24:MI')) from (select sbs_window(x, v_day) as w) f) end) order by x.first_name), '[]'::jsonb)
    from (
      select s.* from sitters s
      where s.account_id <> p_me and sbs_sees(p_me, s) and s.max_kids >= v_kids
        and (cardinality(v_ages) = 0 or cardinality(s.ages) = 0 or v_ages <@ s.ages)
        and (not sbs_bool(p, 'saved') or exists (select 1 from saved v where v.account_id = p_me and v.sitter_id = s.id))
        and (v_lat is null or v_lng is null or sbs_in_area(s, v_lat, v_lng, v_zip))
        and (v_day is null or sbs_fits(s, v_day, v_start, v_end))
      limit 500) x));
end $$;

-- One sitter's page. calendar is the dates they are free over the next
-- three months, with that date's hours, leaving out any date that already
-- holds an accepted request. in_area answers for the point sent, when one was.
create function sbs_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_lat double precision := sbs_num(p, 'lat');
  v_lng double precision := sbs_num(p, 'lng');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'sitter', sbs_card(p_me, s) || jsonb_build_object(
    'since', (select created_at from accounts where id = s.account_id),
    -- How many times the viewer has hired them.
    'hired', (select count(*) from requests q where q.sitter_id = s.id and q.from_id = p_me
      and q.status = 'accepted' and q.day <= current_date),
    'in_area', case when v_lat is not null and v_lng is not null
      then sbs_in_area(s, v_lat, v_lng, case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' end) end,
    'calendar', (
      select coalesce(jsonb_agg(jsonb_build_object('day', g.d::date, 'start', to_char(x.w[1], 'HH24:MI'),
        'end', to_char(x.w[2], 'HH24:MI')) order by g.d), '[]'::jsonb)
      from generate_series(current_date::timestamp, current_date + 92, interval '1 day') g (d),
        lateral (select sbs_window(s, g.d::date) as w) x
      where x.w is not null and not exists (
        select 1 from requests q where q.sitter_id = s.id and q.status = 'accepted' and q.day = g.d::date)),
    'recommendations', (
      select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'author', sbs_person(r.author_id), 'relation', r.relation,
        'note', r.note, 'at', r.created_at, 'mine', r.author_id = p_me) order by r.created_at desc), '[]'::jsonb)
      from recommendations r join accounts a on a.id = r.author_id
      where r.sitter_id = s.id and a.status = 'active'),
    'may_refer', sbs_may_refer(p_me, s.id),
    -- A request of theirs that is still ahead: waiting for an answer, or accepted and not yet past.
    'my_request', (select q.id from requests q where q.sitter_id = s.id and q.from_id = p_me
      and (q.status = 'sent' or (q.status = 'accepted' and (q.day is null or q.day >= current_date)))
      order by q.created_at desc limit 1)));
end $$;

-- The member's own sitters, with everything they can edit.
-- The member's own sitters, with everything they can edit, including what other parents never see.
create function sbs_family(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sitters', (
    select coalesce(jsonb_agg(sbs_card(p_me, s) || jsonb_build_object('travel_miles', s.travel_miles,
      'zips', to_jsonb(s.zips), 'hours', s.hours, 'visible_to', s.visible_to, 'steps', to_jsonb(s.steps),
      'days', (select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'off', x.off,
          'start', to_char(x.start_time, 'HH24:MI'), 'end', to_char(x.end_time, 'HH24:MI')) order by x.day), '[]'::jsonb)
        from sitter_days x where x.sitter_id = s.id and x.day >= current_date),
      'booked', (select coalesce(jsonb_agg(q.day order by q.day), '[]'::jsonb) from requests q
        where q.sitter_id = s.id and q.status = 'accepted' and q.day >= current_date)) order by s.created_at), '[]'::jsonb)
    from sitters s where s.account_id = p_me));
end $$;

-- Adds a sitter or changes one. For one that exists, whatever p leaves out
-- stays as it is, so the form can save one step at a time.
create function sbs_save_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
  old sitters;
  v_first text;
  v_grade int;
  v_rate int;
  v_extra int;
  v_kids int;
  v_miles numeric;
  v_draft boolean;
  v_level text;
  v_parent text;
  v_avatar text;
  v_color text;
  v_pronouns text;
  v_visible text;
  v_zips text[];
  v_ages text[];
  v_training text[];
  v_helps text[];
  v_steps text[];
  v_on jsonb;
  v_other jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'id' is not null then
    select * into old from sitters where id = v_id and account_id = p_me;
    if not found then return sbs_no('not_found'); end if;
    p := jsonb_build_object('first_name', old.first_name, 'grade', 12 - (old.class_year - sbs_school_year()), 'rate', old.rate,
      'rate_extra', old.rate_extra, 'max_kids', old.max_kids, 'travel_miles', old.travel_miles, 'draft', old.draft, 'level', old.level,
      'parent_is', old.parent_is, 'avatar', old.avatar, 'color', old.color, 'pronouns', old.pronouns, 'visible_to', old.visible_to,
      'zips', to_jsonb(old.zips), 'ages', to_jsonb(old.ages), 'training', to_jsonb(old.training),
      'training_on', old.training_on, 'training_other', old.training_other, 'helps', to_jsonb(old.helps),
      'skills', old.skills, 'about', old.about, 'needs_ride', old.needs_ride, 'paused', old.paused) || p;
  else
    p := jsonb_build_object('travel_miles', 1) || p;
  end if;
  v_first := sbs_line(p, 'first_name', 40);
  v_grade := sbs_int(p, 'grade');
  v_rate := sbs_int(p, 'rate');
  v_extra := coalesce(sbs_int(p, 'rate_extra'), 0);
  v_kids := coalesce(sbs_int(p, 'max_kids'), 2);
  v_miles := sbs_num(p, 'travel_miles')::numeric;
  v_draft := sbs_bool(p, 'draft');
  v_level := case when p ->> 'level' in ('sitter', 'with_adult') then p ->> 'level' else 'helper' end;
  v_parent := case when p ->> 'parent_is' in ('mom', 'dad', 'guardian', 'grandmother', 'grandfather', 'aunt', 'uncle')
    then p ->> 'parent_is' else 'parent' end;
  v_avatar := case when p ->> 'avatar' in ('bear', 'cat', 'fox', 'owl', 'panda', 'rabbit', 'frog', 'penguin', 'koala', 'lion')
    then p ->> 'avatar' else 'bear' end;
  v_color := case when p ->> 'color' in ('sky', 'mint', 'butter', 'peach', 'pink', 'lilac', 'sand', 'aqua')
    then p ->> 'color' else 'sky' end;
  v_pronouns := case when p ->> 'pronouns' in ('she', 'he', 'they') then p ->> 'pronouns' else '' end;
  v_visible := case when p ->> 'visible_to' in ('school', 'known') then p ->> 'visible_to' else 'everyone' end;
  v_zips := sbs_zips(p, 'zips');
  v_ages := sbs_pick(p, 'ages', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_training := sbs_pick(p, 'training', array['course', 'cpr', 'first_aid', 'epinephrine']);
  -- A date that has not come yet is left off.
  select coalesce(jsonb_object_agg(k, p -> 'training_on' ->> k), '{}'::jsonb) into v_on
  from unnest(v_training) k where sbs_date(p -> 'training_on' ->> k) <= current_date + 1;
  select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'on', case when t.at <= current_date + 1 then t.at end) order by t.n), '[]'::jsonb) into v_other
  from (select sbs_line(x, 'name', 60) as name, sbs_date(x ->> 'on') as at, n
    from jsonb_array_elements(case when jsonb_typeof(p -> 'training_other') = 'array' then p -> 'training_other' else '[]'::jsonb end) with ordinality e (x, n)
    where jsonb_typeof(x) = 'object' and sbs_line(x, 'name', 60) <> '' order by n limit 5) t;
  v_helps := sbs_pick(p, 'helps', array['homework', 'bedtime', 'dinner']);
  v_steps := coalesce(old.steps, '{}');
  if p ->> 'step' in ('name', 'kind', 'kids', 'price', 'area', 'hours', 'training', 'about', 'seen') and not p ->> 'step' = any (v_steps) then
    v_steps := v_steps || (p ->> 'step');
  end if;
  if v_first = '' then return sbs_no('first_name'); end if;
  if v_grade is null or v_grade not between 6 and 12 then return sbs_no('grade'); end if;
  -- A page is not published before the parts that matter most were filled in.
  if old.draft and not v_draft and not v_steps @> array['name', 'kind', 'kids', 'price'] then return sbs_no('unfinished'); end if;
  -- Every member would see it, so its parent has to be here by invitation.
  if not v_draft and coalesce(old.draft, true) and sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if (v_rate is null and not v_draft) or v_rate not between 0 and 200 then return sbs_no('rate'); end if;
  if v_extra not between 0 and 50 then return sbs_no('rate_extra'); end if;
  if v_miles not between 0.25 and 25 or (v_miles is null and cardinality(v_zips) = 0) then return sbs_no('travel'); end if;
  if v_kids not between 1 and 6 then v_kids := 2; end if;
  if p ->> 'id' is null then
    if (select count(*) from sitters where account_id = p_me) >= 6 then return sbs_no('too_many'); end if;
    insert into sitters (account_id, first_name, class_year, level, rate, rate_extra, travel_miles, zips, avatar, color, pronouns,
      about, ages, max_kids, training, training_on, training_other, helps, skills, needs_ride, paused, visible_to, parent_is, draft, steps)
    values (p_me, v_first, sbs_school_year() + 12 - v_grade, v_level, v_rate, v_extra, v_miles, v_zips, v_avatar, v_color,
      v_pronouns, sbs_txt(p, 'about', 600), v_ages, v_kids, v_training, v_on, v_other, v_helps, sbs_line(p, 'skills', 200),
      sbs_bool(p, 'needs_ride'), sbs_bool(p, 'paused'), v_visible, v_parent, v_draft, v_steps)
    returning id into v_id;
  else
    update sitters set first_name = v_first, class_year = sbs_school_year() + 12 - v_grade, level = v_level, rate = v_rate,
      rate_extra = v_extra, travel_miles = v_miles, zips = v_zips, avatar = v_avatar, color = v_color, pronouns = v_pronouns,
      about = sbs_txt(p, 'about', 600), ages = v_ages, max_kids = v_kids, training = v_training, training_on = v_on, training_other = v_other, helps = v_helps,
      skills = sbs_line(p, 'skills', 200), needs_ride = sbs_bool(p, 'needs_ride'), paused = sbs_bool(p, 'paused'),
      visible_to = v_visible, parent_is = v_parent, draft = v_draft, steps = v_steps,
      updated_at = now()
    where id = v_id and account_id = p_me;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- Where a search is from: the member's home, or the last other address
-- they searched. Any other address has to be looked up first, which the
-- Pages Function does, and is counted here. Thirty a day, so that nobody
-- can find where a sitter lives by trying one address after another.
create function sbs_place(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_where text := lower(sbs_line(p, 'where', 200));
  a accounts;
begin
  select * into a from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_where = '' then return sbs_no('address'); end if;
  if v_where = lower(a.address) and a.lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.lat, 'lng', a.lng, 'zip', a.zip);
  end if;
  if v_where = lower(a.place) and a.place_lat is not null then
    return jsonb_build_object('ok', true, 'lat', a.place_lat, 'lng', a.place_lng, 'zip', a.place_zip);
  end if;
  if a.lookups_day = current_date and a.lookups >= 30 then return sbs_no('slow_down'); end if;
  update accounts set lookups = case when lookups_day = current_date then lookups + 1 else 1 end, lookups_day = current_date
  where id = p_me;
  -- Their home comes along so that an address with no state is taken as one nearby.
  return jsonb_build_object('ok', true, 'lookup', true, 'lat', round(a.lat::numeric, 2), 'lng', round(a.lng::numeric, 2));
end $$;

-- Whether typing may still ask for address suggestions today, and the home
-- to put the nearest ones first. The limit keeps one member from using up
-- the whole site's allowance with the suggestion service.
create function sbs_may_suggest(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
begin
  update accounts set suggests = case when suggests_day = current_date then suggests + 1 else 1 end, suggests_day = current_date
  where id = p_me and status = 'active' returning * into a;
  if not found then return sbs_no('signed_out'); end if;
  if a.suggests > 300 then return sbs_no('slow_down'); end if;
  return jsonb_build_object('ok', true, 'lat', round(a.lat::numeric, 2), 'lng', round(a.lng::numeric, 2));
end $$;

create function sbs_save_place(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if sbs_num(p, 'lat') is null or sbs_num(p, 'lng') is null then return sbs_no('address'); end if;
  update accounts set place = sbs_line(p, 'where', 200), place_lat = round(sbs_num(p, 'lat')::numeric, 3),
    place_lng = round(sbs_num(p, 'lng')::numeric, 3), place_zip = case when p ->> 'zip' ~ '^[0-9]{5}$' then p ->> 'zip' else '' end
  where id = p_me and status = 'active';
  return jsonb_build_object('ok', found);
end $$;

-- Hearts a sitter, or takes the heart away.
create function sbs_save(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  if sbs_bool(p, 'on') then
    if (select count(*) from saved where account_id = p_me) >= 200 then return sbs_no('too_many_saved'); end if;
    insert into saved (account_id, sitter_id) values (p_me, s.id) on conflict do nothing;
  else
    delete from saved where account_id = p_me and sitter_id = s.id;
  end if;
  return jsonb_build_object('ok', true, 'saved', sbs_bool(p, 'on'));
end $$;

-- The hours of a sitter's ordinary week, and the longest one sit may run.
create function sbs_set_hours(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_max int := coalesce(sbs_int(p, 'max_hours'), 4);
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_max not between 1 and 12 then return sbs_no('max_hours'); end if;
  update sitters set hours = sbs_hours(case when jsonb_typeof(p -> 'hours') = 'object' then p -> 'hours' else '{}'::jsonb end),
    steps = case when 'hours' = any (steps) then steps else steps || 'hours'::text end,
    max_hours = v_max, updated_at = now()
  where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- One date: off for not free, hours for its own start and end, week to go back to the ordinary week.
create function sbs_set_day(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_day is null or v_day < current_date or v_day > current_date + 366 then return sbs_no('day'); end if;
  if p ->> 'mode' = 'week' then
    delete from sitter_days where sitter_id = v_id and day = v_day;
  elsif p ->> 'mode' = 'off' then
    insert into sitter_days (sitter_id, day, off) values (v_id, v_day, true)
    on conflict (sitter_id, day) do update set off = true, start_time = null, end_time = null;
  elsif p ->> 'mode' = 'hours' and v_start is not null and v_end > v_start then
    insert into sitter_days (sitter_id, day, off, start_time, end_time) values (v_id, v_day, false, v_start, v_end)
    on conflict (sitter_id, day) do update set off = false, start_time = excluded.start_time, end_time = excluded.end_time;
  else
    return sbs_no('when');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- The same change to every date from one to another that falls on the days of the week named.
create function sbs_set_days(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
  v_from date := sbs_date(p ->> 'from');
  v_to date := sbs_date(p ->> 'to');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_days text[] := sbs_pick(p, 'days', array['0', '1', '2', '3', '4', '5', '6']);
  v_mode text := p ->> 'mode';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  if v_from is null or v_to is null or v_to < v_from or v_from < current_date or v_to > current_date + 366 then return sbs_no('range'); end if;
  if cardinality(v_days) = 0 then return sbs_no('days'); end if;
  if v_mode is null or v_mode not in ('week', 'off', 'hours') or (v_mode = 'hours' and (v_start is null or v_end is null or v_end <= v_start)) then return sbs_no('hours'); end if;
  delete from sitter_days where sitter_id = v_id and day between v_from and v_to and extract(dow from day)::int::text = any (v_days);
  if v_mode <> 'week' then
    insert into sitter_days (sitter_id, day, off, start_time, end_time)
    select v_id, g.d::date, v_mode = 'off', case when v_mode = 'hours' then v_start end, case when v_mode = 'hours' then v_end end
    from generate_series(v_from::timestamp, v_to, interval '1 day') g (d) where extract(dow from g.d)::int::text = any (v_days);
  end if;
  return jsonb_build_object('ok', true);
end $$;

create function sbs_remove_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true);
end $$;

create function sbs_recommend(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_rel text := p ->> 'relation';
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  if not sbs_may_refer(p_me, s.id) then return sbs_no('by_link'); end if;
  if v_rel is null or v_rel not in ('hired', 'friend', 'neighbor', 'coach', 'other') then return sbs_no('relation'); end if;
  insert into recommendations (sitter_id, author_id, relation, note)
  values (s.id, p_me, v_rel, sbs_txt(p, 'note', 300))
  on conflict (sitter_id, author_id) do update set relation = excluded.relation, note = excluded.note;
  return jsonb_build_object('ok', true);
end $$;

create function sbs_unrecommend(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  delete from recommendations where sitter_id = sbs_key(p ->> 'sitter_id') and author_id = p_me;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------
-- Requests and their messages. Only the two parents ever see one.
-- ---------------------------------------------------------------------

create function sbs_requests(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'asks', sbs_asks(p_me), 'joined', sbs_joined(p_me), 'requests', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter', r.sitter_name, 'asked', r.from_id = p_me,
      'sitter_id', r.sitter_id, 'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
      'other', sbs_person(case when r.from_id = p_me then r.to_id else r.from_id end),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'status', r.status, 'last_at', r.last_at,
      'preview', (select left(m.body, 90) from messages m where m.request_id = r.id order by m.created_at desc limit 1),
      'unread', r.last_by is distinct from p_me
        and coalesce(case when r.from_id = p_me then r.from_read_at else r.to_read_at end, '-infinity') < r.last_at)
      order by r.last_at desc), '[]'::jsonb)
    from (select * from requests where p_me in (from_id, to_id) order by last_at desc limit 300) r));
end $$;

-- Every sit the member has hired for or has coming up, newest first. open
-- is whether they can still see the sitter's page.
create function sbs_hired(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true, 'sits', (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'sitter_id', r.sitter_id, 'sitter', coalesce(s.first_name, r.sitter_name),
      'avatar', s.avatar, 'color', s.color, 'open', s.id is not null and sbs_sees(p_me, s),
      'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
      'kids', r.kids, 'rate', r.rate) order by r.day desc, r.start_time desc), '[]'::jsonb)
    from (select * from requests where from_id = p_me and status = 'accepted' and day is not null order by day desc limit 1000) r
    left join sitters s on s.id = r.sitter_id));
end $$;

create function sbs_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_other text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  v_other := case when r.from_id = p_me then r.to_id else r.from_id end;
  if r.from_id = p_me then
    update requests set from_read_at = now() where id = r.id;
  else
    update requests set to_read_at = now() where id = r.id;
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me), 'request', jsonb_build_object(
    'id', r.id, 'sitter', r.sitter_name, 'sitter_id', r.sitter_id, 'asked', r.from_id = p_me,
    'avatar', (select s.avatar from sitters s where s.id = r.sitter_id), 'color', (select s.color from sitters s where s.id = r.sitter_id),
    'other', sbs_person(v_other), 'parent_is', (select s.parent_is from sitters s where s.id = r.sitter_id and r.from_id = p_me),
    -- A phone number is shared once the request is accepted, and not before.
    'phone', case when r.status = 'accepted' then (select phone from accounts where id = v_other) else '' end,
    'day', r.day, 'start', to_char(r.start_time, 'HH24:MI'), 'end', to_char(r.end_time, 'HH24:MI'),
    'kids', r.kids, 'who', r.who, 'pets', r.pets, 'parent_home', r.parent_home, 'rate', r.rate, 'status', r.status, 'at', r.created_at,
    'hire_again', r.hire_again,
    'feedback_note', case when r.to_id = p_me or r.from_id = p_me then r.feedback_note else '' end,
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author_id = p_me, 'body', m.body,
      'at', m.created_at) order by m.created_at), '[]'::jsonb) from messages m where m.request_id = r.id)));
end $$;

create function sbs_send_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_id text;
  v_day date := sbs_date(p ->> 'day');
  v_start time := sbs_time(p ->> 'start');
  v_end time := sbs_time(p ->> 'end');
  v_who jsonb := sbs_counts(p -> 'who', array['infant', 'toddler', 'preschool', 'school', 'older']);
  v_kids int := coalesce((select sum(value::int) from jsonb_each_text(v_who)), sbs_int(p, 'kids'), 1);
  v_note text := sbs_txt(p, 'note', 1000);
  v_to accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
  if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
  if s.account_id = p_me then return sbs_no('own'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if v_kids not between 1 and 8 then return sbs_no('kids'); end if;
  if v_kids > s.max_kids then return sbs_no('too_many_kids'); end if;
  if cardinality(s.ages) > 0 and exists (select 1 from jsonb_object_keys(v_who) k where k <> all (s.ages)) then return sbs_no('ages'); end if;
  if v_day is null or v_start is null or v_end is null or v_end <= v_start then return sbs_no('when'); end if;
  if v_day < current_date or v_day > current_date + 366 then return sbs_no('day'); end if;
  if not sbs_fits(s, v_day, v_start, v_end) then return sbs_no('not_free'); end if;
  if (select count(*) from requests where from_id = p_me and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, pets, parent_home, rate, last_by)
  values (s.id, s.first_name, p_me, s.account_id, v_day, v_start, v_end, v_kids,
    v_who, case when jsonb_typeof(p -> 'pets') = 'object' then sbs_counts(p -> 'pets', array['small_dog', 'medium_dog', 'large_dog', 'cat', 'other']) end,
    s.level = 'helper' or sbs_bool(p, 'parent_home'), s.rate + s.rate_extra * (v_kids - 1), p_me)
  returning id into v_id;
  if v_note <> '' then
    insert into messages (request_id, author_id, body) values (v_id, p_me, v_note);
  end if;
  select * into v_to from accounts where id = s.account_id;
  return jsonb_build_object('ok', true, 'id', v_id, '_mail', case when v_to.notify then jsonb_build_object(
    'kind', 'request', 'to', v_to.email, 'from', (select name from accounts where id = p_me),
    'sitter', s.first_name, 'id', v_id) end);
end $$;

-- Whether a sit is over, wherever in the country it was: its end by the
-- clock in Hawaii. The page goes by the reader's own clock.
create function sbs_over(r requests) returns boolean language sql stable as $$
  select r.day is not null and (r.day + coalesce(r.end_time, '23:59'::time)) at time zone 'Pacific/Honolulu' < now()
$$;

create function sbs_decide_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_status text := case when sbs_bool(p, 'accept') then 'accepted' else 'declined' end;
  v_from accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_status = 'accepted' and exists (select 1 from requests q where q.id = sbs_key(p ->> 'id') and q.to_id = p_me and sbs_over(q)) then
    return sbs_no('past');
  end if;
  if v_status = 'accepted' and exists (select 1 from requests q where q.id = sbs_key(p ->> 'id') and q.to_id = p_me and sbs_guest(q.from_id)) then
    return sbs_no('unconfirmed');
  end if;
  update requests set status = v_status, decided_at = now(), last_at = now(), last_by = p_me, to_read_at = now()
  where id = sbs_key(p ->> 'id') and to_id = p_me and status = 'sent'
  returning * into r;
  if not found then return sbs_no('not_found'); end if;
  select * into v_from from accounts where id = r.from_id;
  return jsonb_build_object('ok', true, '_mail', case when v_from.notify then jsonb_build_object(
    'kind', v_status, 'to', v_from.email, 'from', (select name from accounts where id = p_me),
    'sitter', r.sitter_name, 'id', r.id) end);
end $$;

create function sbs_cancel_request(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_other accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  -- What happened stays on the record.
  if exists (select 1 from requests q where q.id = sbs_key(p ->> 'id') and p_me in (q.from_id, q.to_id) and sbs_over(q)) then
    return sbs_no('past');
  end if;
  update requests set status = 'canceled', last_at = now(), last_by = p_me
  where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id) and status in ('sent', 'accepted')
  returning * into r;
  if not found then return sbs_no('not_found'); end if;
  select * into v_other from accounts where id = case when r.from_id = p_me then r.to_id else r.from_id end;
  return jsonb_build_object('ok', true, '_mail', case when v_other.notify then jsonb_build_object(
    'kind', 'canceled', 'to', v_other.email, 'from', (select name from accounts where id = p_me),
    'sitter', r.sitter_name, 'id', r.id) end);
end $$;

create function sbs_send_message(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r requests;
  v_body text := sbs_txt(p, 'body', 2000);
  v_other accounts;
  v_seen timestamptz;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_body = '' then return sbs_no('body'); end if;
  select * into r from requests where id = sbs_key(p ->> 'id') and p_me in (from_id, to_id);
  if not found then return sbs_no('not_found'); end if;
  if r.status not in ('sent', 'accepted', 'chat') then return sbs_no('closed'); end if;
  if (select count(*) from messages where author_id = p_me and created_at > now() - interval '1 day') >= 200 then
    return sbs_no('slow_down');
  end if;
  insert into messages (request_id, author_id, body) values (r.id, p_me, v_body);
  select * into v_other from accounts where id = case when r.from_id = p_me then r.to_id else r.from_id end;
  v_seen := case when r.from_id = p_me then r.to_read_at else r.from_read_at end;
  update requests set last_at = now(), last_by = p_me,
    from_read_at = case when from_id = p_me then now() else from_read_at end,
    to_read_at = case when to_id = p_me then now() else to_read_at end
  where id = r.id;
  -- One email for a run of messages: none while an earlier one is still unread.
  return jsonb_build_object('ok', true, '_mail', case
    when v_other.notify and (r.last_by is distinct from p_me or coalesce(v_seen, '-infinity') >= r.last_at)
    then jsonb_build_object('kind', 'message', 'to', v_other.email, 'from', (select name from accounts where id = p_me),
      'sitter', r.sitter_name, 'id', r.id) end);
end $$;

-- Writing to another parent without asking for a date: about one of their
-- sitters, or to them alone. A second message goes into the same conversation.
create function sbs_message_parent(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_to text := sbs_key(p ->> 'account_id');
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if sbs_txt(p, 'body', 2000) = '' then return sbs_no('body'); end if;
  if p ->> 'sitter_id' is not null then
    select * into s from sitters where id = sbs_key(p ->> 'sitter_id');
    if not found or not sbs_sees(p_me, s) then return sbs_no('not_found'); end if;
    v_to := s.account_id;
  end if;
  if v_to = p_me then return sbs_no('self'); end if;
  if not sbs_active(v_to) then return sbs_no('not_found'); end if;
  if s.id is null and sbs_guest(p_me) and not sbs_knows(v_to, p_me)
    and not exists (select 1 from requests where p_me in (from_id, to_id) and v_to in (from_id, to_id)) then return sbs_no('by_link'); end if;
  select id into v_id from requests
  where status = 'chat' and sitter_id is not distinct from s.id
    and ((from_id = p_me and to_id = v_to) or (from_id = v_to and to_id = p_me))
  order by created_at desc limit 1;
  if v_id is null then
    if (select count(*) from requests where from_id = p_me and created_at > now() - interval '1 day') >= 10 then
      return sbs_no('slow_down');
    end if;
    insert into requests (sitter_id, sitter_name, from_id, to_id, status)
    values (s.id, coalesce(s.first_name, ''), p_me, v_to, 'chat') returning id into v_id;
  end if;
  return sbs_send_message(p_me, jsonb_build_object('id', v_id, 'body', p ->> 'body')) || jsonb_build_object('id', v_id);
end $$;

create function sbs_feedback(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'hire_again' is null or p ->> 'hire_again' not in ('true', 'false') then return sbs_no('fields'); end if;
  update requests set hire_again = (p ->> 'hire_again')::boolean, feedback_note = sbs_txt(p, 'note', 500), feedback_at = now()
  where id = sbs_key(p ->> 'id') and from_id = p_me and status = 'accepted' and (day is null or day <= current_date);
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------
-- People: invitations, contacts, and another parent's page.
-- ---------------------------------------------------------------------

create function sbs_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'invited_by', sbs_invited_by(p_me),
    -- How many more invitations they may send today.
    'left', greatest(0, 20 - (select count(*) from audit_log where actor_id = p_me and action = 'invite'
      and created_at > now() - interval '1 day'))::int,
    'invited', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email,
        'name', coalesce(nullif(a.name, ''), i.name), 'account_id', i.account_id, 'at', i.created_at)
        order by i.created_at desc), '[]'::jsonb)
      from invitations i left join accounts a on a.id = i.account_id where i.inviter_id = p_me),
    'known', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name,
        'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by a.name), '[]'::jsonb)
      from connections c join accounts a on a.id = c.other_id where c.account_id = p_me and a.status = 'active'));
end $$;

-- A member stands behind someone who joined from a link. Their name goes on
-- that person's page as the inviter, and the rest of the site opens to them.
create function sbs_bring_in(p_me text, p_other text) returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into invitations (inviter_id, email, name, account_id, accepted_at)
  select p_me, a.email, a.name, a.id, now() from accounts a where a.id = p_other
  on conflict (inviter_id, email) do update set account_id = excluded.account_id, accepted_at = now();
  update accounts set by_link = false where id = p_other;
end $$;

-- The sitter's parent confirms someone who came by their link, or turns
-- them away. Turned away, they lose the page for good and what they asked for is declined.
create function sbs_confirm(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if (select name from accounts where id = p_me) = '' then return sbs_no('name'); end if;
  if not sbs_active(v_id) or not (exists (select 1 from requests where to_id = p_me and from_id = v_id)
    or exists (select 1 from link_visits v join sitters s on s.id = v.sitter_id where s.account_id = p_me and v.account_id = v_id)) then
    return sbs_no('not_found');
  end if;
  if sbs_guest(v_id) and sbs_bool(p, 'yes') then
    perform sbs_bring_in(p_me, v_id);
  elsif sbs_guest(v_id) then
    update link_visits set declined_at = now() where account_id = v_id and sitter_id in (select id from sitters where account_id = p_me);
    update requests set status = 'declined', decided_at = now(), last_at = now(), last_by = p_me, to_read_at = now()
    where from_id = v_id and to_id = p_me and status in ('sent', 'chat');
  end if;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me));
end $$;

create function sbs_invite(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_email text := lower(sbs_line(p, 'email', 320));
  v_name text := sbs_line(p, 'name', 80);
  v_me accounts;
  v_there text;
begin
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  if v_me.by_link then return sbs_no('by_link'); end if;
  if not sbs_email_ok(v_email) then return sbs_no('email'); end if;
  if v_email = v_me.email then return sbs_no('self'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'invite' and created_at > now() - interval '1 day') >= 20 then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'invite');
  -- Someone already here is not invited again. They join the member's own list of people they know.
  select id into v_there from accounts where email = v_email and status = 'active';
  if found then
    insert into connections (account_id, other_id) values (p_me, v_there) on conflict do nothing;
    if sbs_guest(v_there) then perform sbs_bring_in(p_me, v_there); end if;
    return jsonb_build_object('ok', true, 'member', sbs_person(v_there));
  end if;
  if exists (select 1 from invitations where inviter_id = p_me and email = v_email) then
    return jsonb_build_object('ok', true, 'again', true);
  end if;
  insert into invitations (inviter_id, email, name) values (p_me, v_email, v_name);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'invite', 'to', v_email,
    'from', v_me.name, 'name', v_name));
end $$;

-- Which of these hashed addresses are members. The matches are remembered
-- as people this member knows. Nothing else that was sent is kept.
create function sbs_match_contacts(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_hashes text[];
  v_out jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  if jsonb_typeof(p -> 'hashes') <> 'array' or jsonb_array_length(p -> 'hashes') > 5000 then return sbs_no('fields'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'match_contacts' and created_at > now() - interval '1 day') >= 5 then
    return sbs_no('slow_down');
  end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'match_contacts', jsonb_build_object('count', jsonb_array_length(p -> 'hashes')));
  select coalesce(array_agg(x), '{}') into v_hashes from jsonb_array_elements_text(p -> 'hashes') x where x ~ '^[0-9a-f]{64}$';
  insert into connections (account_id, other_id)
  select p_me, a.id from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes)
  on conflict do nothing;
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'hash', a.email_hash,
    'sitters', (select count(*) from sitters s where s.account_id = a.id and sbs_sees(p_me, s))) order by a.name), '[]'::jsonb)
  into v_out from accounts a where a.status = 'active' and a.id <> p_me and a.email_hash = any (v_hashes);
  return jsonb_build_object('ok', true, 'matches', v_out);
end $$;

create function sbs_member(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a accounts;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into a from accounts where id = sbs_key(p ->> 'id') and status = 'active';
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'member', sbs_person(a.id) || jsonb_build_object(
    'since', a.created_at, 'me', a.id = p_me, 'known', a.id <> p_me and sbs_knows(p_me, a.id),
    'invited_by', sbs_invited_by(a.id), 'schools', sbs_family_schools(a.id),
    'sitters', (select coalesce(jsonb_agg(sbs_card(p_me, s) order by s.created_at), '[]'::jsonb)
      from sitters s where s.account_id = a.id and sbs_sees(p_me, s))));
end $$;

-- ---------------------------------------------------------------------
-- Referrals asked for, and a sitter's own link.
-- ---------------------------------------------------------------------

-- The members a parent may ask by name: people they know here, and parents who hired the sitter.
create function sbs_askable(p_me text, p_sitter text) returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select a.id from accounts a where a.id <> p_me and a.status = 'active' and a.name <> '' and (sbs_knows(p_me, a.id)
    or exists (select 1 from requests q where q.sitter_id = p_sitter and q.from_id = a.id and q.status = 'accepted' and q.day <= current_date))
$$;

create function sbs_referral_people(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select id into v_id from sitters where id = sbs_key(p ->> 'id') and account_id = p_me;
  if not found then return sbs_no('not_found'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name,
      'state', case when exists (select 1 from recommendations r where r.sitter_id = v_id and r.author_id = a.id) then 'done'
        when exists (select 1 from referral_asks r where r.sitter_id = v_id and r.email = a.email) then 'asked' else '' end)
      order by a.name), '[]'::jsonb) from accounts a where a.id in (select sbs_askable(p_me, v_id))));
end $$;

-- Asks one person, by account or by email. An address that is not a member's is invited too.
create function sbs_ask_referral(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_me accounts;
  v_to accounts;
  v_email text := lower(sbs_line(p, 'email', 320));
  v_again boolean;
  v_got jsonb;
begin
  select * into v_me from accounts where id = p_me and status = 'active';
  if not found then return sbs_no('signed_out'); end if;
  if v_me.name = '' then return sbs_no('name'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id') and account_id = p_me and not draft and not paused and not hidden;
  if not found then return sbs_no('not_found'); end if;
  if (select count(*) from audit_log where actor_id = p_me and action = 'ask_referral' and created_at > now() - interval '1 day') >= 20 then
    return sbs_no('slow_down');
  end if;
  if p ->> 'account_id' is not null then
    select * into v_to from accounts where id = sbs_key(p ->> 'account_id') and id in (select sbs_askable(p_me, s.id));
    if not found then return sbs_no('not_found'); end if;
    v_email := v_to.email;
  else
    v_got := sbs_invite(p_me, p);
    if not (v_got ->> 'ok')::boolean then return v_got; end if;
    select * into v_to from accounts where email = v_email and status = 'active';
  end if;
  insert into audit_log (actor_id, action) values (p_me, 'ask_referral');
  insert into referral_asks (sitter_id, email, account_id) values (s.id, v_email, v_to.id) on conflict do nothing;
  v_again := not found;
  return jsonb_build_object('ok', true, 'again', v_again, '_mail', case when not v_again and coalesce(v_to.notify, true) then
    jsonb_build_object('kind', 'referral', 'to', v_email, 'from', v_me.name, 'sitter', s.first_name, 'id', s.id, 'joins', v_to.id is null) end);
end $$;

create function sbs_decline_ask(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  update referral_asks set declined_at = now() where sitter_id = sbs_key(p ->> 'id') and account_id = p_me;
  return jsonb_build_object('ok', true, 'unread', sbs_unread(p_me));
end $$;

-- The link to one of a member's own sitters, made the first time it is
-- wanted. new ends the old link, off ends it with nothing in its place, and
-- both take the page away from anyone who came by it and never asked.
create function sbs_sitter_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
  v_token text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if sbs_guest(p_me) then return sbs_no('by_link'); end if;
  select * into s from sitters where id = sbs_key(p ->> 'id') and account_id = p_me and not draft;
  if not found then return sbs_no('not_found'); end if;
  if p ->> 'do' in ('new', 'off') then
    delete from sitter_links where sitter_id = s.id;
    delete from link_visits where sitter_id = s.id;
    if p ->> 'do' = 'off' then return jsonb_build_object('ok', true); end if;
  end if;
  insert into sitter_links (sitter_id, token) values (s.id, split_part(sbs_id('link'), '_', 2)) on conflict do nothing;
  select token into v_token from sitter_links where sitter_id = s.id;
  return jsonb_build_object('ok', true, 'token', v_token);
end $$;

-- A signed in member opens a link: the sitter it is for, whom they may see from now on.
create function sbs_open_link(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s sitters;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into s from sbs_linked(p ->> 'token');
  if not found or exists (select 1 from link_visits where sitter_id = s.id and account_id = p_me and declined_at is not null) then return sbs_no('link'); end if;
  if s.account_id <> p_me then
    insert into link_visits (sitter_id, email, account_id) select s.id, email, id from accounts where id = p_me
    on conflict (sitter_id, email) do update set account_id = excluded.account_id;
  end if;
  return jsonb_build_object('ok', true, 'id', s.id);
end $$;

create function sbs_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_reason text := sbs_txt(p, 'reason', 1000);
  v_request text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_reason = '' then return sbs_no('reason'); end if;
  if (select count(*) from reports where reporter_id = p_me and created_at > now() - interval '1 day') >= 10 then
    return sbs_no('slow_down');
  end if;
  -- A request can be named only by one of its two parents.
  select id into v_request from requests where id = sbs_key(p ->> 'request_id') and p_me in (from_id, to_id);
  insert into reports (reporter_id, account_id, sitter_id, request_id, reason)
  values (p_me, (select id from accounts where id = sbs_key(p ->> 'account_id')),
    (select id from sitters where id = sbs_key(p ->> 'sitter_id')), v_request, v_reason);
  return jsonb_build_object('ok', true, '_mail', jsonb_build_object('kind', 'report', 'admins', true,
    'from', (select name from accounts where id = p_me)));
end $$;

-- ---------------------------------------------------------------------
-- The platform admin. The Pages Functions run these only for an address
-- in SUPERADMIN_EMAILS. Each one that changes something leaves a line in audit_log.
-- ---------------------------------------------------------------------

create function sbs_admin_overview(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  return jsonb_build_object('ok', true,
    'school_requests', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'school', q.school, 'city', q.city,
        'state', q.state, 'district', q.district, 'name', q.name, 'email', q.email, 'note', q.note,
        'member', q.account_id is not null, 'at', q.created_at) order by q.created_at), '[]'::jsonb)
      from school_requests q where q.status = 'pending'),
    'reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'reason', r.reason, 'at', r.created_at,
        'reporter', sbs_person(r.reporter_id), 'account', sbs_person(r.account_id), 'request_id', r.request_id,
        'sitter', (select jsonb_build_object('id', s.id, 'first_name', s.first_name, 'hidden', s.hidden,
          'parent', sbs_person(s.account_id)) from sitters s where s.id = r.sitter_id)) order by r.created_at), '[]'::jsonb)
      from reports r where r.status = 'open'),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'email', a.email,
        'status', a.status, 'verified', a.verified_at is not null, 'at', a.created_at, 'seen_at', a.seen_at,
        'sitters', (select count(*) from sitters s where s.account_id = a.id),
        'invited_by', sbs_invited_by(a.id)) order by a.created_at desc), '[]'::jsonb)
      from (select * from accounts order by created_at desc limit 1000) a),
    'schools', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'city', s.city, 'state', s.state,
        'district', s.district, 'families', (select count(*) from account_schools x where x.school_id = s.id))
        order by s.name), '[]'::jsonb) from schools s));
end $$;

create function sbs_admin_add_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := sbs_line(p, 'name', 120);
  v_city text := sbs_line(p, 'city', 80);
  v_state text := upper(sbs_line(p, 'state', 2));
  v_id text;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if v_name = '' or v_city = '' or v_state !~ '^[A-Z]{2}$' then return sbs_no('fields'); end if;
  select id into v_id from schools where lower(name) = lower(v_name) and lower(city) = lower(v_city) and state = v_state;
  if not found then
    insert into schools (name, city, state, district) values (v_name, v_city, v_state, sbs_line(p, 'district', 120))
    returning id into v_id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_add_school', jsonb_build_object('school', v_id));
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- Approving adds the school, and either ties it to the member who asked or
-- invites the person who asked from the signed out page.
create function sbs_admin_decide_school(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  q school_requests;
  v_school text;
  v_account text;
  v_mail jsonb;
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  select * into q from school_requests where id = sbs_key(p ->> 'id') and status = 'pending';
  if not found then return sbs_no('not_found'); end if;
  if not sbs_bool(p, 'approve') then
    update school_requests set status = 'declined', decided_at = now() where id = q.id;
    insert into audit_log (actor_id, action, detail) values (p_me, 'admin_decline_school', jsonb_build_object('request', q.id));
    return jsonb_build_object('ok', true);
  end if;
  select id into v_school from schools where lower(name) = lower(q.school) and lower(city) = lower(q.city) and state = q.state;
  if not found then
    insert into schools (name, city, state, district) values (q.school, q.city, q.state, q.district) returning id into v_school;
  end if;
  update school_requests set status = 'approved', decided_at = now(), school_id = v_school where id = q.id;
  select id into v_account from accounts where email = q.email;
  if found then
    insert into account_schools (account_id, school_id) values (v_account, v_school) on conflict do nothing;
  elsif sbs_email_ok(q.email) then
    insert into invitations (inviter_id, email, name) values (p_me, q.email, q.name) on conflict do nothing;
    v_mail := jsonb_build_object('kind', 'invite', 'to', q.email, 'from', (select name from accounts where id = p_me),
      'name', q.name, 'school', q.school);
  end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'admin_approve_school', jsonb_build_object('request', q.id, 'school', v_school));
  return jsonb_build_object('ok', true, 'school_id', v_school, '_mail', v_mail);
end $$;

create function sbs_admin_set_account(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  if p ->> 'status' = 'suspended' and v_id = p_me then return sbs_no('self'); end if;
  update accounts set
    status = case when p ->> 'status' in ('active', 'suspended') then p ->> 'status' else status end,
    verified_at = case when p ->> 'verified' = 'true' then coalesce(verified_at, now())
                       when p ->> 'verified' = 'false' then null else verified_at end
  where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'admin_set_account', jsonb_build_object('account', v_id, 'status', p ->> 'status', 'verified', p ->> 'verified'));
  return jsonb_build_object('ok', true);
end $$;

create function sbs_admin_set_sitter(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  update sitters set hidden = sbs_bool(p, 'hidden') where id = v_id;
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail)
  values (p_me, 'admin_set_sitter', jsonb_build_object('sitter', v_id, 'hidden', sbs_bool(p, 'hidden')));
  return jsonb_build_object('ok', true);
end $$;

create function sbs_admin_close_report(p_me text, p jsonb) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id text := sbs_key(p ->> 'id');
begin
  if not sbs_active(p_me) then return sbs_no('signed_out'); end if;
  update reports set status = 'closed', closed_at = now(), admin_note = sbs_txt(p, 'note', 1000)
  where id = v_id and status = 'open';
  if not found then return sbs_no('not_found'); end if;
  insert into audit_log (actor_id, action, detail) values (p_me, 'admin_close_report', jsonb_build_object('report', v_id));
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

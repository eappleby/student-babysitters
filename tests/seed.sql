-- Sample people for `npm run dev` and the tests. All of them are made up.
do $$
declare
  evan text; dana text; priya text; marcus text; hannah text; tomas text; leah text;
  maple text; lincoln text; roosevelt text; harbor text;
  maya text; leo text; zoe text; eli text; nora text;
  r1 text; r2 text; r3 text;
  sy int := sbs_school_year();
begin
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('evan@example.com', 'Evan Appleby', '', now(), now() - interval '90 days') returning id into evan;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('dana@example.com', 'Dana Rivera', '718 555 0142', now(), now() - interval '80 days') returning id into dana;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('priya@example.com', 'Priya Shah', '347 555 0117', now(), now() - interval '60 days') returning id into priya;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('marcus@example.com', 'Marcus Chen', '917 555 0188', now(), now() - interval '75 days') returning id into marcus;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('hannah@example.com', 'Hannah Goldberg', '', now(), now() - interval '40 days') returning id into hannah;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('tomas@example.com', 'Tomas Okafor', '646 555 0103', now(), now() - interval '30 days') returning id into tomas;
  insert into accounts (email, name, phone, welcomed_at, created_at) values
    ('leah@example.com', 'Leah Kim', '', now(), now() - interval '20 days') returning id into leah;
  -- Homes. The points are rounded the way the site rounds them.
  update accounts set address = '412 7th St, Brooklyn, NY 11215', zip = '11215', lat = 40.667, lng = -73.981 where id = evan;
  update accounts set address = '520 3rd St, Brooklyn, NY 11215', zip = '11215', lat = 40.671, lng = -73.978 where id = dana;
  update accounts set address = '288 12th St, Brooklyn, NY 11215', zip = '11215', lat = 40.666, lng = -73.987 where id = priya;
  update accounts set address = '95 Union St, Brooklyn, NY 11231', zip = '11231', lat = 40.684, lng = -74.001 where id = marcus;
  update accounts set address = '601 8th Ave, Brooklyn, NY 11215', zip = '11215', lat = 40.666, lng = -73.977 where id = hannah;
  update accounts set address = '140 Henry St, Brooklyn, NY 11201', zip = '11201', lat = 40.698, lng = -73.993 where id = tomas;
  update accounts set address = '300 Sterling Pl, Brooklyn, NY 11238', zip = '11238', lat = 40.676, lng = -73.967 where id = leah;
  update accounts set home = jsonb_build_object('street', split_part(address, ',', 1), 'apt', '', 'city', 'Brooklyn', 'state', 'NY', 'zip', zip) where address <> '';

  insert into invitations (inviter_id, email, name, account_id, accepted_at, created_at) values
    (evan, 'dana@example.com', 'Dana Rivera', dana, now() - interval '80 days', now() - interval '81 days'),
    (evan, 'marcus@example.com', 'Marcus Chen', marcus, now() - interval '75 days', now() - interval '76 days'),
    (dana, 'priya@example.com', 'Priya Shah', priya, now() - interval '60 days', now() - interval '61 days'),
    (dana, 'hannah@example.com', 'Hannah Goldberg', hannah, now() - interval '40 days', now() - interval '41 days'),
    (marcus, 'tomas@example.com', 'Tomas Okafor', tomas, now() - interval '30 days', now() - interval '31 days'),
    (priya, 'leah@example.com', 'Leah Kim', leah, now() - interval '20 days', now() - interval '22 days'),
    (hannah, 'leah@example.com', 'Leah Kim', leah, now() - interval '20 days', now() - interval '21 days');
  insert into invitations (inviter_id, email, name, created_at) values
    (dana, 'sam.patel@example.com', 'Sam Patel', now() - interval '3 days');
  insert into connections (account_id, other_id) values (priya, marcus);

  insert into schools (name, city, state, zip, lat, lng) values ('Maple Street School', 'Brooklyn', 'NY', '11215', 40.663, -73.983) returning id into maple;
  insert into schools (name, city, state, zip, lat, lng) values ('Lincoln Middle School', 'Brooklyn', 'NY', '11215', 40.663, -73.983) returning id into lincoln;
  insert into schools (name, city, state, zip, lat, lng) values ('Roosevelt High School', 'Brooklyn', 'NY', '11217', 40.682, -73.979) returning id into roosevelt;
  insert into schools (name, city, state, zip, lat, lng) values ('Harbor Hill School', 'Brooklyn', 'NY', '11201', 40.694, -73.99) returning id into harbor;
  insert into account_schools (account_id, school_id) values
    (dana, maple), (dana, lincoln), (priya, maple), (marcus, lincoln), (marcus, roosevelt),
    (hannah, maple), (tomas, harbor), (leah, roosevelt), (evan, maple), (evan, lincoln);

  insert into sitters (account_id, first_name, pronouns, avatar, color, class_year, level, rate, rate_extra, travel_miles, zips, hours, max_hours, about, ages, max_kids, training, needs_ride, helps, skills) values
    (dana, 'Maya', 'she', 'fox', 'peach', sy + 5, 'helper', 10, 2, 0.5, '{}',
      '{"1": ["15:30", "18:00"], "2": ["15:30", "18:00"], "3": ["15:30", "18:00"], "4": ["15:30", "18:00"], "5": ["15:30", "18:00"], "6": ["10:00", "16:00"]}', 3,
      'Maya helps at the Maple Street after-school art club and has two younger cousins she looks after at family dinners. She likes board games and drawing.',
      array['preschool', 'school'], 2, array['course'], true, array['homework'], 'Drawing and crafts') returning id into maya;
  insert into sitters (account_id, first_name, pronouns, avatar, color, class_year, level, rate, rate_extra, travel_miles, zips, hours, max_hours, about, ages, max_kids, training, needs_ride, helps, skills) values
    (dana, 'Leo', 'he', 'bear', 'sky', sy + 2, 'sitter', 18, 3, 2, '{}',
      '{"0": ["10:00", "20:00"], "1": ["17:00", "22:00"], "2": ["17:00", "22:00"], "3": ["17:00", "22:00"], "4": ["17:00", "22:00"], "5": ["17:00", "23:00"], "6": ["10:00", "23:00"]}', 6,
      'Leo has sat for three families on our block for two years. He is a lifeguard at the Y in the summer.',
      array['toddler', 'preschool', 'school', 'older'], 3, array['course', 'cpr', 'first_aid'], false, array['homework', 'bedtime', 'dinner'], 'Lifeguard, swim team') returning id into leo;
  insert into sitters (account_id, first_name, pronouns, avatar, color, class_year, level, rate, rate_extra, travel_miles, zips, hours, max_hours, about, ages, max_kids, training, needs_ride, helps, skills) values
    (marcus, 'Zoe', 'she', 'owl', 'lilac', sy + 3, 'sitter', 16, 2, 2, '{}',
      '{"0": ["12:00", "20:00"], "1": ["17:30", "21:30"], "2": ["17:30", "21:30"], "3": ["17:30", "21:30"], "4": ["17:30", "21:30"], "5": ["17:30", "23:00"], "6": ["12:00", "23:00"]}', 5,
      'Zoe plays violin and is happy to help with homework and practice. She has watched her brother, who is six, since she was twelve.',
      array['preschool', 'school', 'older'], 2, array['course'], true, array['homework', 'bedtime'], 'Violin, speaks Mandarin') returning id into zoe;
  -- Eli goes only to the ZIP codes named.
  insert into sitters (account_id, first_name, pronouns, avatar, color, class_year, level, rate, rate_extra, travel_miles, zips, hours, max_hours, about, ages, max_kids, training, needs_ride, helps, skills) values
    (tomas, 'Eli', 'he', 'frog', 'mint', sy + 4, 'with_adult', 12, 2, null, array['11201', '11205'],
      '{"0": ["09:00", "17:00"], "1": ["15:30", "18:30"], "2": ["15:30", "18:30"], "3": ["15:30", "18:30"], "4": ["15:30", "18:30"], "5": ["15:30", "18:30"], "6": ["09:00", "17:00"]}', 4,
      'Eli is the oldest of four and is used to a busy house. Soccer, Lego, and reading aloud are his thing. For now I come along and stay in the next room.',
      array['toddler', 'preschool', 'school', 'older'], 2, array['cpr'], false, array['homework'], 'Soccer, Lego') returning id into eli;
  insert into sitters (account_id, first_name, pronouns, avatar, color, class_year, level, rate, rate_extra, travel_miles, zips, hours, max_hours, about, ages, max_kids, training, needs_ride, helps, skills) values
    (leah, 'Nora', '', 'rabbit', 'butter', sy + 1, 'sitter', 20, 4, 3, '{}',
      '{"0": ["12:00", "22:00"], "1": ["17:00", "22:00"], "2": ["17:00", "22:00"], "3": ["17:00", "22:00"], "4": ["17:00", "22:00"], "5": ["17:00", "23:30"], "6": ["12:00", "23:30"]}', 8,
      'Nora wants to be a pediatric nurse. She volunteers in the infant room at our congregation and drives.',
      array['infant', 'toddler', 'preschool', 'school', 'older'], 3, array['course', 'cpr', 'first_aid', 'epinephrine'], false, array['bedtime', 'dinner'], 'Drives, infant care') returning id into nora;
  update sitters set parent_is = 'mom' where id in (maya, leo, nora);
  update sitters set parent_is = 'dad' where id in (zoe, eli);
  update sitters set steps = array['name', 'kind', 'kids', 'price', 'area', 'hours', 'training', 'about', 'seen'];
  update sitters set training_on = '{"cpr": "2026-05-16", "course": "2025-06-28"}', training_other = '[{"name": "Water safety", "on": "2026-06-20"}]' where id = leo;
  insert into referral_asks (sitter_id, email, account_id) values (nora, 'priya@example.com', priya);
  update sitters set visible_to = 'everyone';
  -- Dana approves people from Maple Street. Rita joined from the homepage and waits.
  insert into school_leads (school_id, account_id) values (maple, dana);
  insert into accounts (email, name, role, zip, address, by_link, welcomed_at, created_at) values ('rita@example.com', 'Rita Gomez', 'family', '11215', '11215', true, now(), now() - interval '1 day');
  insert into account_schools (account_id, school_id) select id, maple from accounts where email = 'rita@example.com';
  -- Dates that differ from the ordinary week.
  insert into sitter_days (sitter_id, day, off) values (leo, current_date + 10, true), (leo, current_date + 11, true), (nora, current_date + 6, true);
  insert into sitter_days (sitter_id, day, off, start_time, end_time) values (maya, current_date + 8, false, '12:00', '15:00');

  insert into saved (account_id, sitter_id) values (priya, nora), (evan, leo);

  insert into recommendations (sitter_id, author_id, relation, note, created_at) values
    (maya, priya, 'hired', 'Maya kept both of mine busy with a craft project while I worked upstairs. They asked when she is coming back.', now() - interval '12 days'),
    (maya, hannah, 'neighbor', 'I have known Maya since she was in kindergarten. Careful and kind.', now() - interval '30 days'),
    (leo, priya, 'hired', 'On time, calm at bedtime, and left the kitchen cleaner than he found it.', now() - interval '25 days'),
    (zoe, dana, 'friend', '', now() - interval '50 days'),
    (nora, hannah, 'hired', 'Nora handled our baby''s bottle and nap without a single text to me.', now() - interval '8 days');

  insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, parent_home, status,
      rate, created_at, decided_at, last_at, state_by, from_read_at, to_read_at, hire_again, feedback_note, feedback_at)
    values (leo, 'Leo', priya, dana, current_date - 26, '18:00', '21:30', 2, '{"preschool": 1, "school": 1}', false, 'accepted', 21,
      now() - interval '30 days', now() - interval '29 days', now() - interval '29 days', dana, now() - interval '28 days', now() - interval '29 days',
      true, 'Leo was great. Thank you for the ride home.', now() - interval '25 days') returning id into r1;
  insert into messages (request_id, author_id, body, created_at) values
    (r1, priya, 'Hi Dana, we have a school event on the 28th. Could Leo watch the kids from 6?', now() - interval '30 days'),
    (r1, dana, 'He would love to. I will drop him off and pick him up.', now() - interval '29 days');

  insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, parent_home, status,
      rate, created_at, decided_at, last_at, state_by, from_read_at, to_read_at)
    values (maya, 'Maya', priya, dana, current_date + 5, '15:30', '17:30', 2, '{"preschool": 1, "school": 1}', true, 'accepted', 12,
      now() - interval '2 days', now() - interval '1 day', now() - interval '3 hours', dana, now() - interval '1 day', now() - interval '3 hours') returning id into r2;
  insert into messages (request_id, author_id, body, created_at) values
    (r2, priya, 'Would Maya like to come over after school next week? I will be home working, so it is a good first visit.', now() - interval '2 days'),
    (r2, dana, 'Yes. She is excited.', now() - interval '1 day'),
    (r2, dana, 'She can walk over from school with your two if that helps.', now() - interval '3 hours');

  insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, who, parent_home, status,
      rate, created_at, last_at, state_by, from_read_at)
    values (zoe, 'Zoe', hannah, marcus, current_date + 9, '18:30', '22:00', 1, '{"school": 1}', false, 'sent', 16,
      now() - interval '5 hours', now() - interval '5 hours', hannah, now() - interval '5 hours') returning id into r3;
  insert into messages (request_id, author_id, body, created_at) values
    (r3, hannah, 'Hi Marcus, Dana mentioned Zoe sits. We have a dinner on Saturday the week after next. Is she free?', now() - interval '5 hours');

  -- Earlier sits, so the counts on each sitter's page have something to count.
  insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, rate, status,
      created_at, decided_at, last_at, state_by, from_read_at, to_read_at, hire_again, feedback_at)
  select x.sitter, x.name, x.asker, x.parent, current_date - x.ago, '18:00', '21:00', x.kids, x.rate, 'accepted',
      now() - make_interval(days => x.ago + 4), now() - make_interval(days => x.ago + 3), now() - make_interval(days => x.ago + 3), x.parent,
      now() - make_interval(days => x.ago), now() - make_interval(days => x.ago), x.again, case when x.again then now() - make_interval(days => x.ago - 1) end
  from (values
    (leo, 'Leo', hannah, dana, 12, 1, 18, null::boolean), (leo, 'Leo', hannah, dana, 33, 1, 18, null), (leo, 'Leo', hannah, dana, 47, 1, 18, null),
    (leo, 'Leo', priya, dana, 54, 2, 21, null), (leo, 'Leo', marcus, dana, 19, 1, 18, null),
    (nora, 'Nora', hannah, leah, 8, 1, 20, true), (nora, 'Nora', hannah, leah, 15, 1, 20, true),
    (nora, 'Nora', priya, leah, 11, 2, 24, true), (nora, 'Nora', dana, leah, 5, 1, 20, null),
    (zoe, 'Zoe', dana, marcus, 21, 1, 16, true), (zoe, 'Zoe', dana, marcus, 40, 1, 16, true),
    (maya, 'Maya', hannah, dana, 9, 1, 10, null)
  ) as x (sitter, name, asker, parent, ago, kids, rate, again);

  -- One far away, and one Tomas added that nobody has looked at.
  insert into schools (name, city, state, zip, lat, lng) values ('Lakeside School', 'Buffalo', 'NY', '14203', 42.861, -78.869);
  insert into schools (name, city, state, zip, lat, lng, pending, added_by) values ('Parkside Elementary', 'Brooklyn', 'NY', '11225', 40.663, -73.955, true, tomas);
  insert into account_schools (account_id, school_id) select tomas, id from schools where name = 'Parkside Elementary';
  insert into reports (reporter_id, sitter_id, reason, created_at) values
    (hannah, eli, 'The page says CPR trained, but his dad told me the class is next month.', now() - interval '6 hours');
  update requests set state_at = last_at, from_seen_at = from_read_at, to_seen_at = to_read_at;
end $$;

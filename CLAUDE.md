# CLAUDE.md, working notes for this repo

## What this is

Student Babysitters (studentbabysitters.com): parents list their 6th to
12th grade students as babysitters, and other parents ask those parents
about them. Every account is an adult's. A student never signs in.

Static site with no build step and no framework in `public/`, a few
Cloudflare Pages Functions in `functions/`, and Supabase for the database
and the login (Supabase Auth). CloudMailin delivers the site's own emails.
Same shape as condoboard. Setup is in README.md. The decisions behind it
are in `docs/adr/`.

The live projects are `student-babysitters` on Cloudflare Pages and
`fbhfetzhcrgcjwfsxyrd` on Supabase, live since 2026-12-26 and sending from
Gmail. `npm run live check` says how things stand. Never read or print
`.env`.

## House style, set by Evan

These are not suggestions. Apply them to UI copy, sample data, docs,
emails, and replies in chat:

* **No emojis anywhere.** Words or plain SVG instead.
* **No dashes inside sentences.** No em dashes, no en dashes, no hyphen used
  as punctuation. Hyphenated words are fine. Use two sentences or a comma.
* **Do not be wordy.** A sentence earns its place only when the information
  is not obvious from the screen. No section descriptions, no hints for a
  visible control, no reassurance, no slogans. The one page that explains
  the site is the signed out homepage: the hero, one section and the
  questions in `homeMore()`. Evan cut it back to that on 2026-12-25.
  Nothing there may say what is not built.
* **Nothing that reads as written by AI.** No all caps labels, no dots
  between facts, no arrows on buttons, no gradients, no purple. The one
  exception is the line of facts on a sitter's tile and page, where Evan asked for
  dots, as Airbnb has, and between a date and its time.
* **Dates and times are short:** Dec 29 · 6-9 PM, from `fmtSpan()`, or `whenOf()`
  for HTML, with the date darker. The hyphen in a range of times is the one
  exception to the rule above. No year within half a year of today. The day of
  the week is only where a date is agreed to (`fmtDate()`) and in emails.
* **Every page fills the content pane.** Evan asked on 2026-12-24 for no
  page that sits in a narrow column with the rest empty, naming /family.
  Use `.split` for two columns that together span the pane. `.narrow` is on a few
  short forms, such as House info and Kids, and on nothing else.
* **American English.**
* **In HTML, do not hard wrap prose** in the middle of a sentence.
* **Propose before building** anything that touches the architecture, and
  record it as an ADR in `docs/adr/`.
* **Commits** are one plain subject line. Hand Evan one shell block with
  `cd`, `git add`, `git commit` and `git push`. Do not commit for him.
* **After code changes, update this file and README.md**, and prune notes
  that no longer apply.

The sentences that are in the interface on purpose, because each says
something a parent could not otherwise know: that someone they invite can
see who invited them, who sees a hire again answer, that parents you
pick on Parents you know can see your full name, and who answers messages about a sitter. Evan has cut the
others, on the profile, in the sitter form and when sharing a link, so do not bring them back.

## What Evan decided on 2026-12-24

* Cloudflare Pages and Supabase.
* Three kinds of account in his words: the platform admin (him), babysitter
  accounts managed by the student's parent, and parent accounts that
  contact those parents. Built as one kind of account, an adult's, which
  may keep sitter pages, plus `SUPERADMIN_EMAILS`.
* Anyone can invite others. Who invited a parent is
  shown to the admin alone (ADR 69).
* People can ask for a network for their school.
* No school accounts, no default rates or modifiers, nothing for a PTA or
  class parents, no school directory check, no renewing of membership.
* No identity or background checks. Never write verified, vetted or safe.
  See ADR 16 and ADR 55.
* The school is not a hard boundary. Anyone can contact anyone, with
  filters by school. He dropped the district on 2026-12-25.
* WCAG AA, the OWASP Top 10, Apple's and Google's mobile guidance.
* UrbanSitter and Students Who Sit as the general design to follow.

How a sitter is vouched for (ADR 4) was proposed while building and is
waiting on Evan.

Later the same day, after seeing the first version:

* A friendlier color scheme than yellow and black.
* A big free photograph from Unsplash on the homepage.
* The search is the main entry and the main use: date, time, number of
  kids and area in, tiles like Airbnb's out, each with the total price.
* A price per hour that depends on the number of kids.
* Tiles say how many sits a sitter has had through the site and other key
  numbers. They do not show the family's name or school.
* Three kinds: on their own, with an adult at home, or their parent comes.
* Something more visual than a first initial. Pronouns, optional.
* Skills, and whether they help with homework, bedtime and dinner.
* A way to message a parent without asking for a date.
* Nano ids with 4 letter prefixes in place of UUIDs.

See ADR 5 and ADR 6.

## What Evan asked for on 2026-12-25

* Fun avatars on a plain color in place of the drawings of interests,
  picked by the parent.
* A much simpler search, like Airbnb's: where, when, who.
* Where is an address. The sitter's parent sets a distance or ZIP codes.
  The other parent learns only whether the sitter comes to them.
* When is a date and times. Sitters have hours for particular dates and a
  longest sit, shown as a calendar on their page.
* A parent requests a sit and the sitter's parent approves.
* Filters after the first search, as on Airbnb.
* Minimal, after the Airbnb screenshots he attached.
* A homepage photo that looks like a student babysitting.
* Babysitting first. Skills and what a sitter helps with are not the focus.

See ADR 7, which was built without waiting for him and lists what is his
to confirm. "Limited to certain streets" is not built.

Later that day:

* His own avatar at the top, maybe from Gravatar, opening a menu with his
  profile, his family and sign out. A simple top. An icon for messages
  with the number unread.
* People need not be its own page. A list of invitations and how many are
  left.
* No box for pasting email addresses, and no asking for contacts.
* No Anywhere button in the search.
* Ages 5 to 7 and 8 and up in place of school age.
* A tile like Airbnb's: name and a number in bold, one line of key facts
  with dots between them, then the price.
* A heart to save a sitter.
* Wyndy's sitter page as a second reference.
* Letting a sitter's parent limit who sees the page: parents they know,
  parents at the school, and so on.
* Smaller avatars, with the room given to a parent's words, the hours free
  and the price.
* ZIP codes that work, addresses that fill in while typing, and home as
  the address to begin with.
* A record of the sitters he has hired, with a calendar for each and one
  for all.
* Adding a sitter in steps, with large picture buttons, and steps that can
  be skipped and come back to.
* The parent's relationship to the student wherever the parent is named:
  "Message Nora's mom", "Nora's mom, Leah, answers messages."
* No "Invited by" or "As told by" on a sitter's page. Dots, not commas, in
  "11th Grade · Mother's Helper".

* Sitting alone goes without saying. Only Mother's Helper and Student +
  Parent are named.
* Bookings and messages on pages of their own. What accepting does has to be
  plain, with every detail there (2026-12-26).
* Bookings in tabs, with the students' avatars, a filter by student and by
  hiring, and no parents' names in the list. Past sits cannot be canceled.
* Kids by age on a sitter's page, as in the search. A request that lays
  out the date, time and price first, then the message, whether an adult
  is home, and animals.

* Name, kind, kids and price cannot be skipped when adding a sitter. The
  area is a slider for distance or a list of ZIP codes, one or the other.
* Animals on a request is a yes or no with no default, then the kinds.
* Fewer hints: none on the profile, none about who sees the distance.
* Remove is a button under the steps when changing a sitter, and is not
  in the form while adding one.
* No "Has sat here before" filter.
* No New link or Turn off when sharing a sitter's link. Pausing the page
  stops it.
* A sitter with no sits says "New" in a pill at the top right of the
  page, with no tiles of numbers. The tiles come with the first sit.
* Referrals, and asking people for one.
* Ranges of dates a sitter is free.
* A link for each student to share. Someone new makes an account and goes
  straight to the page.
* Other training, and dates for training. Epinephrine is one of the four
  named kinds, after Code Ana's course. A new kind goes in `TRAINING` and
  the training step in `app.js`, the check on `sitters.training` and the
  list in `sbs_save_sitter()`.
* CloudMailin for all email, the sign-in email included, and Gmail until
  that is set up.
* Managing the live site from the command line, with one file to edit, and
  a push to GitHub that deploys it.
* Prices read $18/hr + $3 per additional kid. Ages in a row are one range,
  such as 1 and up (`agesSay()`). Cut words wherever they are not needed.
* No period after the homepage's line or "Leo's mom, Dana, answers messages".

* Never word it as if a parent can come along only the first time. They can
  come along any time.
* The homepage has no questions and no search for them. Help has both (2026-12-30).
* The student's parent is asked whether they know each parent who joins from a link.
* Safe but also useful (ADR 56): families one degree away see the whole page,
  and any other may ask, with the student's parent along at least the first time
  unless that parent chose otherwise.
* People have to be able to recognize the parents they know, so those are listed
  by full name, never by living near. No name on a short page.
* Say you know a parent, never that you pick one.
* Email only for what a parent has to act on or asked for. Saying one knows a
  parent, or saying so back, shows on the site alone (ADR 58).
* Bookings, Messages and Notifications are `panes()` (ADR 60), as on Airbnb: a
  list at the left, `paneRow()`, and what the open line is about at the right,
  each with its own address. On a phone they are two pages, with an arrow back. With
  none open a wide screen opens the first message or notification. A line is one link with no buttons in it, gray when
  open, with a teal dot and a faint teal behind it when not read, never darker.
* Bookings of a member's own student and of sitters they hire have to look
  different in one list. The first is the hiring parent's initial with the
  student in the corner (`bookingFace()`), and her name. A booking of one's own
  student has that double icon wherever it is shown, calendar days too. The second is the sitter.
  How it stands is one word after the name (`wordOf()`), Waiting or Accepted, and
  nothing once it is done. No pills and no headings in the list: what waits comes
  first, then what is ahead, then what is over.
* The magnifying glass beside Bookings and Messages opens a box over the title,
  and the list follows what is typed (`bindFind()`). The x or Escape closes it.
* What is open has the same bar on top everywhere, `.pane-top`: a picture, a name
  and a line under it. No sentence as a title.
* The details of a booking go in the order Evan set: sitter, parent, phone, date,
  time, price, kids, location, getting home, parent at home, animals. The price
  is the total alone, and kids are a count with ages, 1 (5-7 years old), until it is accepted, then names
  and ages on one line, Sam (6), Ila (4), when the saved kids are exactly those asked
  for (`sbs_kids_say()`), and otherwise still the count. They are
  in one box, with house info in another under it. What can be done is a row of
  buttons with a picture and a word over both. Would you hire again is a thumb,
  and private: it never opens a referral, which is public. Under it How did it go? sends a message
  to the other parent, for a month. An email asks both after the first booking.
* The box that asks can Maya babysit is the question, the message that came with it, and
  Accept and Decline. Who asks is in Details: the connection and past bookings.
  Whether the parent goes along is asked after Accept, in a dialog whose buttons are the two answers.
* A question with two answers has them as its buttons, never radios over a second Accept.
* A parent who hired writes and changes their referral on the booking, never on the
  student's page (ADR 68).
* Bookings completed are a percentage on a student's page, and what a family
  canceled is said to the parent answering them, from 5 bookings on (ADR 67).
* A filter that is a button over the results is not in the Filters dialog too, as
  Families I know. Grades are numbers. Nothing on the site or in an email says middle or high school, but for the name of a school.
* Beside the list of bookings is their calendar. A booking takes its place, with
  an arrow in its bar that leads back. On a phone the list comes
  first, and the calendar opens from an icon beside the search.
* The way back is an arrow before the title on every page (`backTo()`), never the
  name of the page it leads to. A screen reader hears where it goes.
* A page about one of the member's students opens with `studentHead()`: the arrow,
  and the name, which opens their page, with no picture: Maya Availability, Maya Edit.
* A parent's page lists the activity with them (`sbs_activity()`, ADR 63), in the
  rows a booking has. A notification about a parent is that page and nothing over it.
* Parents are panes too (`parentsPage()`, ADR 70): You may know, which starts with
  who says they know the member, and You know. A line is a name and the closest
  thing in common, with a check to say one knows them. No description over it.
  Inviting is an envelope beside the search, which is of both lists and, for a
  first and last name, of every parent. That is asked once typing stops, since
  `sbs_find_parent()` has a daily limit.
* Inviting someone is a page of its own, `/parents/invitations`, and a part of the last step of signing up.
* Why two parents may know each other is said by `whyLines()` wherever a parent
  is listed, an invitation first, with an envelope.
* A booking has no form for its address, which is given with the request (ADR 62).
* A booking in a conversation is a small box among the messages when it was asked
  for and when it was answered: a word, the student and the date. The one to
  answer is last, with an Answer button. Boxes are white with a line around them,
  never filled. The name, in bold, and the time are over each message. The date
  comes before the first of each day, with a line on each side of it.
* A family is one conversation, whichever student it is about.
* What is new and is not a booking or a message goes on Notifications (ADR 59),
  as a kind in `sbs_notices()` and in `noticesPage()`. No bars about news on Find
  a sitter or My students.
* An email says what the site is, who it is from and why it came, in words a
  person would use. It never opens with Do you know them?
* Which parents they know is a step of signing up, the last of the parent's own. Whoever they add or invite moves to a list under it (`drawMine()`), and a few more are shown at a time. It has no search by name, which is on Parents.
  The last step of all says Finish.
* The kids step has one set of fields and no box around them. Add another kid, beside Continue, keeps what is in them and clears them, and so does Continue. A kid being changed has no Save or Cancel: Continue, Add another kid and Edit on another all save it.
* Joining is by invitation for now (ADR 76). Someone new signs in when a member invited them,
  when they come by a student's link (`/s/<token>`) or a school's (`/join/<token>`), or once an admin
  lets them in from the waitlist. Whether they can is settled before anything but a name, an
  email, a ZIP code and what they want is asked for (ADR 78). Never let someone fill in a profile and then tell them to
  get an invitation, and never tell them to go and find one.
* Join the waitlist in the hero opens `/join`, which puts them on the list (`sbs_join()`, `join_requests`). The page after it says the
  same to everyone, since saying who is a member or invited would give them away. Someone who may
  sign in already is sent the sign-in email instead of being listed.
* A spot is saved for 14 days. `sbs_daily()` then puts whoever did not sign in at the end of the waitlist, where they
  can be let in again. Waitlist is one word, on the site and in emails.
* **Help and contact** (ADR 77). `/help` has a search over sample questions, and `/contact` looks for an answer to
  a question before it is sent. The questions are in `public/help.js`, and `find()` there matches them in the
  browser, once the question is sent and never while it is typed. `/help` shows the two sides alone, with a photo each. The other questions
  are found by searching. Each has a page, `/help/<id>`, with its words as the id, and `functions/_help.js` writes the title and
  answer into it for search engines. Never change an id. An answer is for a parent who does not use the site yet, in Evan's voice: answered in the
  first sentence, then how the site works around it, contractions and all. The steps under it name each button as the site does, which `tests/help.test.mjs` checks. Spell it out: "the ages of the children
  they're comfortable watching", never the site's shorthand ("the ages they watch"). This is the one place that is not kept to few words. Links go in the steps
  under it, to the demo for a guest and the real page for a member. Back, Next and Contact us end every page. The path at the top leads to Help. `/sitemap.xml` lists them all. When something on the site changes, change its answer in the same commit. Add how parents ask to
  `tests/help.test.mjs`. A safety concern is never answered with a list of questions first.
* `sbs_ask()` counts a question and keeps nothing of it. The email to the admins has what was written, the one
  email that does, with `Reply-To` set to whoever asked.
* What a family sees of another still goes by who says they know whom (ADR 55), and being let in
  vouches for nobody. Schools have no leads (ADR 44). A Log in button is at the top right.

* Turnstile on Join, Log in and Contact us, the forms that send an email
  without anyone signed in.
* After joining, one list of steps with Back on each: About you, Kids (each
  needs a babysitter, babysits, or neither), Schools and groups, such as a
  church or a soccer league, then each babysitter by name with the steps of
  their page under it. All their pages are published together by Finish, which
  goes to what they came for or the search (`doneJoining()`), never
  back to a step of signing up. The first time the search opens after that,
  `tour()` points at each of `TOUR` in turn, and Skip ends it. Help has Take the
  tour, which goes through the demo for anyone not signed in. Something new in the top bar or the menu may need a stop there. One form style
  throughout, and no pop-ups to add a kid (ADR 53). A school or group that is
  not listed can be added, and counts at once. He corrects, merges or removes it after.

* A privacy policy and terms, with On The Vine Media, LLC as the company,
  clear that the site is for parents and other adults 18 and over
  (2026-12-26).
* A demo linked from the homepage, to get a feel for the site before
  joining (2026-12-26).
* All ten things found missing: blocking a parent, details for the sit,
  reminders, deleting an account, sits past midnight, dates partly taken,
  changing a request, repeat sits, a calendar file, and a second parent
  (2026-12-26).
* Very secure, since there is information about minors, after an
  adversarial review (2026-12-26).

See ADR 8 to ADR 82.

## Architecture

* `public/index.html`, `style.css`, `app.js` and `help.js` are the whole front end.
  Vanilla JS, DataTables for the admin alone, one typeface served from `public/fonts/`, and a few photographs,
  `home.jpg` with `home-small.jpg` for phones, and one for each side of Help. Only `public/` is
  published, so the migrations and tests are not on the internet. The Pages
  project's build output directory must be `public`.
* The page talks only to its own site: `/auth/...` and `POST /api/<action>`.
  It holds no Supabase key and never sends an account id to act as.
* `functions/_middleware.js` runs for every request. It redirects the
  pages.dev address to `CANONICAL_URL` and sets the security headers,
  including the Content Security Policy. The policy allows no inline script
  or style, so never add a `style=` attribute or an inline `<script>`.
  Set a style from JS through a class.
* `functions/_auth.js` is the login plumbing, taken from condoboard:
  `identify()` reads the `sbs_at` and `sbs_rt` HttpOnly cookies and asks
  Supabase Auth, `whoIs()` turns the proved email into an account through
  `sbs_session()`, kept for 30 seconds.
* `functions/auth/[[route]].js`: `start`, `join`, `ask` (the contact page), `verify`, `logout`, `me`, `link` (the first name and avatar behind
  a student's link), `school` (the name of the school behind a school's),
  `avatar` (the member's own Gravatar, fetched here so the browser never
  calls Gravatar). `/auth/me` answers
  200 with `me: null` when signed out, so a visitor's console stays clean.
* `functions/api/[[route]].js` maps an action to one database function,
  `ACTIONS` for everyone and `ADMIN` for `SUPERADMIN_EMAILS` only, and calls
  it as `fn(p_me, p)`. `SAY` turns a function's `reason` into the sentence
  on the page.
* `functions/_geo.js` turns an address into a point: a ZIP code alone from
  the table in `_zips.js`, a street address from the Census geocoder, and
  what that cannot place from the suggestion service. It also answers
  `suggest`, addresses to offer while one is typed, from Geoapify when
  `GEOAPIFY_KEY` is set and Photon when not. The API deletes any `lat`,
  `lng` or `zip` a page sent and suggestions carry no point, so a point
  only ever comes from an address. `sbs_place()` knows a member's home and
  the last address they searched, and counts new lookups. See ADR 11.
* A home is `accounts.home`: street, apt, city, state and zip.
  `accounts.address` is the same on one line, written with it by
  `sbs_update_account()` and nowhere else. `homeOf()` checks it and finds the
  point without the apartment. A street the maps do not know goes in the
  middle of its ZIP code. `partsOf()` in `app.js` splits a line. Schools are
  not offered until a home is whole. See ADR 34.
* When a map service fails, `ask()` writes its name and status to the Pages
  log and never what was typed. The demo makes up its own list.
* A start and an end chosen together are `start` and `end` in one form, or
  `s1` and `e1` in a `.dayrow`: one listener keeps the ends after the start.
* Filters lists the member's own schools and groups, and leaves the question out for
  one with none. Babysitter or Mother's Helper is a button over the results alone.
* The buttons over the results are filters and only ever narrow them. Babysitter
  keeps `with_adult`, since the parents can go out. A
  Mother's Helper is listed with the rest, and `#b-home` on their page has to
  be ticked before a request. See ADR 42.
* Repeat sits are off in the pages and still whole in the database: a
  `repeat` in `send_request`, `requests.series`. See ADR 38.
* Every form with a Save button calls `watch()` at the end of its bind. Links,
  back, forward and signing out go through `mayLeave()`. `go()` itself does
  not ask, so a new button that leaves such a page has to. See ADR 36.
* `typeahead()` in `app.js` is a list under a field, for schools through
  `schoolField()` (ADR 52) and for addresses. `suggestAddresses()` puts the latter under a field, for the
  search and the profile. A search with no address is from home.
* `functions/_turnstile.js` checks Turnstile's token for `/auth/start` and
  `/auth/join`, once both keys are set. `botCheck()` in `app.js` draws it.
  A new form for people signed out goes through both. `/auth/verify` does
  not: it takes a code that only the email holds.
* `functions/_google.js` is Continue with Google, once both its keys are set. `/auth/google` leaves for Google and
  `/auth/google/back` returns with a proved email, which goes through `sbs_session()` like any other. Supabase's
  own Google login is not used. An address Google cannot speak for is refused, so keep the check on `hd` (ADR 82).
* `functions/_mail.js` sends through CloudMailin, or through a Gmail
  account (`_gmail.js`, SMTP over `cloudflare:sockets`) until its three
  settings are filled in. A failure is in the Pages log, not on the page. The sign-in email is
  made with Supabase's `admin/generate_link` and sent from here too.
  Supabase sends none itself: a new free project cannot change its email. A database function asks
  for an email by returning `_mail`. The API sends it and strips it, so it
  never reaches the browser. An email never contains what a parent wrote.
  It says plainly who would like what and when, with no more than two or
  three short sentences, and its button names what to do. An email to
  someone who may not be a member links to `/login#email=`, which fills in
  the form and is taken out of the address bar.
* `supabase/migrations/` holds the tables and every `sbs_` function. See
  ADR 2 for why the functions are the only way in.
* Every id is `sbs_id('sitr')`: a 4 letter prefix, an underscore and 16
  random letters and digits. The prefixes are acct, invt, schl, sreq, sitr,
  recm, rqst, mesg and rprt. `sbs_key()` reads an id from a request and
  gives null for anything of another shape. The routes in `app.js` match
  the same shape with `ID`.

## Who sees what

All of it is enforced in the `sbs_` functions, and `tests/site.test.mjs`
has a case for each rule. Add a case with any new rule.

* A member's address, an invited one, one that came with a live sitter's
  or a school's link, or one an admin let in within 14 days (`sbs_applied()`) is sent a sign-in email (`sbs_start()`), and the answer is
  the same for every address. A suspended account is sent none.
* The first sign in of an invited address makes the account and ties every
  invitation sent to it. `sbs_invited_by()` lists those inviters whose own
  account is still active.
* `accounts.newcomer` means no family already known here has said they know
  this one. `sbs_newcomer()` reads it and `sbs_say_known()` ends it. It lowers daily limits, and opens or closes no page. `sbs_joined()` is the
  newcomers who came by a sitter's link, `/s/<token>`, whom its parent is asked
  about (`sbs_confirm()`, the same as saying one knows them). See ADR 55.
* A school has a ZIP code and its middle as a point, set in the API by
  `zipPoint()`, never by a page. `sbs_schools_near()` gives those within
  twenty miles, and `sbs_schools()` with `find` any by name.
  `sbs_school_key()` makes PS 107 and P.S. 107 the same name, for that and
  for `sbs_school_named()`, which adds one. It counts at once.
  `sbs_admin_edit_school()`, `sbs_admin_merge_school()` and
  `sbs_admin_remove_school()` tidy up after. See ADR 17 and ADR 55. `schools.kind` tells a school from a group, and
  `sbs_family_schools(p_me, id)` gives a group only to someone in it.
  `WELCOME` in `app.js` is the steps after joining, and `S.joining` is on
  at any address under `/welcome`. `signUpList()` is the whole list, with
  `/welcome/student` for the babysitter's part, which `sitterFormPage()` draws
  as it does under `/family`. `babysits` in `accounts.kids` is who babysits. See ADR 53.
* A member may send 100 invitations a day, a newcomer 10.
* Whether a name is whole is `sbs_full_name()`: to anyone, unless
  the other has `accounts.initial_only`, and always once the two have to do
  with each other (`sbs_open_to()`, which still decides schools). In tests the
  sample families hold theirs back (`makeWorld({ initials })`). `sbs_may_know()`
  is the list a new member is asked about, `sbs_common()` is who parents they
  know know, and `sbs_find_parent()` finds one by a whole name. See ADR 40 and ADR 57.
* A member is shown another as `sbs_person(p_me, id)`: Marcus C., until
  `sbs_open_to()` says the two have something to do with each other. The
  same goes for `sbs_named()` and `sbs_family_schools(p_me, id)`. The forms that take one id give everything,
  and are for admins and for a name given on purpose. See ADR 22.
* `referral_asks` is who was asked for a referral. `sbs_asks()` gives a
  member their own open ones. Those and the parents waiting to be
  confirmed count in the number on Bookings, all from `sbs_new()`.
* Inviting an address that is already a member makes no invitation. It adds
  that member to the inviter's private `connections`, so nobody can put
  their name on a stranger's page.
* `sbs_sees()` decides who gets a sitter's whole page: always to their own
  parent, to others only while not a draft, not paused, not hidden by the admin, not yet
  past 12th grade, the parent's account is active, and the sitter's
  parent knows the viewer. That is read from the parent's side alone
  (`sbs_trusts()`: invited by them, in their own `connections`, or a booking
  that happened), or through a parent they know who knows the viewer
  (`sbs_mutual()`, ADR 56), or it is the sitter's link, a referral asked for, or an open
  request, so nobody lets themselves in. `sbs_lists()` decides who else gets
  the limited one, `sbs_brief()`, by `visible_to`. `sbs_shown()` picks between
  them. Anything new about a sitter goes in `sbs_card()` and stays out of
  `sbs_brief()`. Every function that touches a
  sitter goes through it.
* Both pages have the same box to choose a date, times and kids, `bookBox()`. On the
  limited one every date is open, since whether the student is free is not told.
  The limited one says over it why the name and the rest are hidden.
* A family that gets only the limited page may still ask (ADR 56). The request
  has `stranger`. Before accepting it the sitter's parent says whether they go along
  or the student may go without them, kept in `with_adult` (ADR 71), and both parents
  see which. Kind of sitter, the FAQ and the email say it is asked. A family they know is asked about the first time it books that student (ADR 79). `said_along` is that they answered. There is no setting
  for it: who may ask is who sees the page (ADR 65). Until it is accepted the asker is
  told the student as `sbs_called()` has it, the 10th grader, in every
  answer and email, and never that a time is taken.
* **A parent's name and a student who babysits are kept apart** (ADR 57).
  `sbs_brief()` has no parent, id or tie, and may not differ by what the reader
  says about a parent they can name. `sbs_hidden()` is whether the parent in a
  request is still unnamed to the asker, which ends when they reply or accept.
  `sbs_other()` then gives no id, and a `key`, the sitter's id, that the
  conversation goes by. Anything new about a request goes through both.
  Only the parent is told the setting. See ADR 9.
* Nobody's email appears in anything a member receives. A phone number
  appears only to the other parent of a request, and only once accepted.
* A request and its messages are readable by its two parents alone. Only
  the sitter's parent accepts or declines. Either may cancel.
* A row in `requests` with status `chat` is a conversation with no date
  asked for, started by `sbs_message_parent()` about a sitter or to a
  parent alone. Writing again goes into the same one. It cannot be accepted
  or declined, shares no phone number, and is never counted as a sit.
* **Bookings and messages are apart.** `/bookings` is requests with a date,
  `/messages/<account>` is all that two families wrote, whichever request it
  was written on (`sbs_talk()`). `state_at` and the `seen` columns are the
  booking's, moved by `sbs_touch()`. The `read` columns are for messages
  alone. A booking counts at the top until it is seen, and until answered
  when it needs an answer. The message with a request is one written in
  the same moment as it. It counts on both, and seeing the booking reads
  it. See ADR 23 and ADR 25.
* `requests.area` is a sit's town and ZIP code, from `areaOf()`, which the
  sitter's parent sees before accepting. Nothing of the street is.
* The search, `sbs_sitters()`, takes where, when and who. It leaves a
  sitter out when they watch fewer kids or not those ages, when the
  address is outside their area (`sbs_in_area()`: within `travel_miles` of
  their parent's home, or in one of their `zips`), or when the time does
  not fit (`sbs_fits()`: inside that date's hours from `sbs_window()`, no
  longer than `max_hours`, and not across an accepted request). A request
  that is only sent holds nothing.
* `sbs_save_sitter()` changes only what it is sent. A draft has no price
  until one is given and cannot be published without it.
* `sbs_over()` says a sit is past. One that is cannot be canceled or
  accepted. A request's `who` and `pets` are counts by name, read by
  `sbs_counts()`, and `who` may hold only ages the sitter watches.
* `sbs_sits()` gives a member the accepted sits they are part of, hiring or as
  the sitter's parent, and nobody else's.
* A sitter's `travel_miles`, `zips` and `hours` go to their own parent
  only, through `sbs_family()`. `sbs_card()` holds none of them. Other
  members get `in_area`, true or false, and `calendar`, the free dates
  with their hours. A member's address and point go to nobody else.
* A request must name a date, a start and an end that fit, or it is
  refused with `when` or `not_free`.
* Thirty new address lookups a day for each account, counted in
  `sbs_place()`. See ADR 7 for why.
* A saved sitter, `saved`, is known to the member who saved them and
  nobody else. `sbs_card()` says `saved` for the viewer only. A member
  cannot save their own sitter or one they cannot see.
* `/auth/avatar` answers with the signed in member's own picture or a
  clear image, never anyone else's, and never an error.
* `sbs_people()` gives `left`, the invitations still allowed today.
* A sit is counted once its day has come: an accepted request that was not
  canceled. `sits` and `families` on a sitter count those.
* The price is `rate + rate_extra * (kids - 1)` an hour. A request keeps
  the rate it was sent at in `requests.rate`.
* A hire again answer can be given only by the parent who asked, only on
  an accepted request, and only once the day has come. Only the sitter's
  parent sees it, and it is never counted for others (ADR 64). The sitter's parent
  answers `sit_again`, which only the family sees (ADR 80).
* `family_referrals` are written by a sitter's parent about a family, on a past booking. `sbs_request()` gives them
  to a sitter's parent only while the family's request waits or its booking is ahead, and `sbs_member()` only to the
  family itself. Never on a family's page for others, in search or in an email (ADR 81). What looks like a kid's name in one is
  asked about before it is saved (`sbs_maybe_named()`), from the writing alone: compared with saved names, the answer
  would give those away.
* `known` on a sitter or member is true when they are in the viewer's
  `connections` or either invited the other.
* The pages behind the member's menu are grouped in `SECTIONS` in app.js. A
  new one goes in a section, not in the menu. See ADR 31. The menu is My students,
  My saved sitters, Parents and Settings. The first three have no other way in.
* An admin writes to a parent as Student Babysitters, in `site_messages`, never in
  `requests` and `messages`, which connect two parents (ADR 72). The parent has it in
  Messages as `/messages/support` and can answer. Any admin reads the answer under
  Messages in Admin. The pages never say who reported a concern.
* Daily limits: 100 invitations, 20 referral requests, 50 new addresses
  from one link, 10 new requests, 200 messages, 10 reports,
  30 address lookups and 300 address suggestions per account, and 5 new schools
  a day. An account has 8 schools and groups at most, and 3 new ones in 30 days.
* Admin actions leave a row in `audit_log`.

## The grade

`sitters.class_year` is the year the student finishes 12th grade. The grade
is worked out from it with `sbs_school_year()`, which turns over on July 1,
so nobody has to edit a grade each fall. A sitter drops off the list after
12th grade. Grades 6 to 12 only.

## Design

* The look follows Airbnb, as Evan asked: white, thin lines, a lot of
  room. The search bar has three parts, Where, When and Who, each opening
  a panel under it. Done, or leaving a panel with something changed, searches.
  Then a row of filter chips, then tiles.
* The top is the name, a calendar for Bookings, a speech bubble for Messages, a bell for Notifications
  with the number new, and the member's picture, which opens their menu.
  `drawNav()` builds it. While the menu is open `main` is inert. There is
  no bar along the bottom of a phone any more. See ADR 8.
* One teal, `--teal`, for the one button to press. Everything else is ink
  on white: links, outlined buttons, the open page in the menu. The only
  bright colors are the backgrounds behind the avatars. Amber and red
  only for a request's state, always with words.
* A sitter is shown by an avatar, an animal face from `AVATARS` in
  `app.js`, on one of the plain colors in `COLORS`. Their parent picks
  both. No photos of students and no initials. To add either, add it to
  the list in `app.js`, to the check on the column and the list in
  `sbs_save_sitter()`, and for a color a `.bg-` rule in `style.css`.
* A tile is a card: a 56px avatar, the first name and the sits in bold, a
  heart, one line of facts with dots between (grade, kind) and the price.
  Not the sitter's parent, another parent's words, the hours, the schools
  or the skills. See ADR 10. A search with a date lists a student who is held back
  whether they are free or not and says "Ask if free", so it tells nobody when they are.
* `boxOf()` says whether a request waits, is ahead or is past, which orders
  Bookings, and `stateOf()` names its state. `stepper()` is the one plus and
  minus, for kids and animals.
* A page that waits for something and then has another address to show gives back
  `moveTo(address)`, and `render()` goes there if the reader is still on it. It never
  calls `go()` after an `await` itself, and `repo.test.mjs` holds it to that.
* What pages keep for whoever is signed in is in `nothingKept()`, and starts over at
  each sign-in, so nothing of one family is shown to the next on that tab.
* Adding and changing a sitter is `sitterFormPage()`, one page for each
  entry in `STEPS`. A new step goes there, in the check on
  `sitters.steps` and in `sbs_save_sitter()`. `NEEDED` is the steps that
  cannot be skipped, which `sbs_save_sitter()` checks again on publishing. `choice()` is the large
  button with a picture from `PIC`, `picks()` the row of small ones.
* Admin is an area of its own, `/admin` and under (ADR 73 and 74). It is laid out as a
  parent's pages are: Bookings, Messages and Reports are pictures at the top with what
  waits, and Overview, Parents, Sitters and Schools are under the face. An
  admin has a bar over every page, `drawViewBar()`, with a switch between Admin and
  Parent, and no link to the other in either menu. An admin lands on `/admin`. `ADMIN_ROUTES` holds its pages, and `asAdmin()` asks for one
  and keeps `S.waiting` for the numbers.
* Reports, Messages, Parents, Sitters and Bookings in Admin are `panes()`, a list with
  the open one beside it. Schools is a table. `narrowed()` is the filter button on
  Parents and Sitters. It keeps what was chosen in the address, such as
  `/admin/parents?school=ID`, which is where Overview links.
* Each thing is done in one place. An account is suspended on the parent's page, and a
  student's page is hidden on its page in Admin. A report links to both. It has a tab
  for what it says and one for the site's conversation with each of its two parents,
  never two on one page. A booking lists what happened to it under Activity.
* Each admin page asks its own function, `sbs_admin_home()`, `sbs_admin_reports()`,
  `sbs_admin_person()` and so on. None of them may return what parents wrote to
  each other, house info, a kid's name, a phone number or a street address, and a test
  holds them to it. A booking's town is the most an admin sees of where it is.
* An admin can cancel a booking or move it (`sbs_admin_cancel_booking()`,
  `sbs_admin_move_booking()`). Both parents get an email that Student Babysitters did
  it, and it is news to both on Bookings.
* `requests.canceled_at` and `canceled_by` say when a booking was canceled and by which
  parent. Whatever cancels sets both, and `canceled_by` is empty when the site did it, a
  parent was suspended or a change lapsed. What was never accepted is called a request
  and not a booking, in emails too, and is not counted as canceled.
* Whom a parent turned away is in `turned_away`, and `sbs_turned_away()` is the only thing
  that reads it. Knowing them outweighs it for as long as it lasts. Do not mark it on
  `link_visits`, which says only who came by a student's link.
* When someone who came by a link is turned away or blocked, `sbs_end_links()` ends the
  family's links and Share makes new ones. See ADR 75.
* Whatever may be done only so often a day calls `sbs_in_turn()` before it counts and
  before any `for update`, and `repo.test.mjs` holds it to that. A name goes through
  `sbs_sites_name()`, so nobody passes for the site.
* An admin finds a parent to write to with `sbs_admin_find()`, by the start of any word
  of a name or email, the second parent's too. `adminList()` keeps a long list while its
  lines are opened, and any admin change clears it.
* Overview is for a range of dates, chosen in a row of buttons over it: 30, 60 and 90
  days and 12 months (`RANGES`, 90 days at first), and Select dates, which opens a
  start, an end and `calendar()` with Cancel and Apply. A phone has 30d, 90d and
  Select dates. The choice is kept in `S.range`. The browser sends its time zone, so a
  day is the admin's day and not the database's.
* Overview has four totals, each on one line with how many came within the range,
  `growthChart()` with a point a day, or a week past a month, and the schools and
  parents with the most. The chart is SVG lines with no words in it. `bindChart()`
  shows a date and its numbers over it for a pointer, a finger or the arrow keys.
* Schools is `adminTable()`, run by DataTables 3 from `public/vendor/`, unchanged and
  loaded on that page alone. Evan asked for it by name. It needs no jQuery, and its
  look is ours, at the end of `style.css`. A new version is a new file with its number
  in the name.
* `sitsCalendar()` draws the calendar on Bookings and on a sitter's `/hired/ID`.
  `calendar()` takes `from`, `faces` and `onMonth` for it. See ADR 32.
* What a member has ahead with a sitter is one line under the name (`aheadWith()`), however many there are. One opens
  itself, and more open `/bookings?with=<id>`, which shows that sitter alone.
* A sitter's page opens with a small avatar, the name, Save and one line under it
  with the sits and referrals, as Airbnb has. Then About, training as tags over a box
  of rows with icons, ages as colored tiles, More in a box, the calendar, and
  referrals last. No tiles of numbers. Referrals the parent removed are counted there. Beside it a card stays in
  view with the price, date, start, end, kids and Request. Do not bring
  back a large avatar: Evan found it gave nothing for the room it took.
* `calendar()` in `app.js` is the one month grid, used by the search, the
  sitter's page, its date dialog and the availability page. A day that is
  not free is struck through and, for other parents, cannot be picked.
* A student's availability page is for certain dates: the calendar at the left and
  its form, always shown, at the right. A date, or a first and a last, is picked on
  the one or typed in the other, with no dialog. The
  usual week and the longest booking are set in one place, the Hours step.
* On a phone the search bar is one line until tapped, tiles turn
  sideways, the account button is the picture alone, and the price and
  Request sit right under the sitter's name.
* The photograph on the signed out pages is from Unsplash, by Vitaly
  Gariev. See README.md, Photos, for what is wrong with it.
* `lost()` draws every dead end: an address with no page, and a student
  link not in use. A signed out visitor sees it only when no route matches.
  An address that is a page still asks them to log in. No children, toys or
  anything lost in its photo: Evan took out a teddy bear in the woods.
* `privacy.html` and `terms.html` are plain pages with no script, so they
  open without JavaScript and Google can read them. Their header and footer
  are copies of the ones in `index.html`. Change all three together.
  `/privacy` and `/terms` are not routes in `app.js`, and its click handler
  lets them load. Anything new that is collected, shown to other members or
  sent to another company goes in `privacy.html` in the same change. A fee
  changes Money in `terms.html`. See ADR 18.
* A time span is two clock times. Never compare them as text or subtract
  them: use `endOf()` and `hoursBetween()` on the page, `sbs_span_ok()`,
  `sbs_mins()` and `sbs_stretch()` in the database, since a sit may end the
  next morning. `sbs_free()` says what is open on a date.
* Sits asked for together share `requests.series`, the id of the first,
  which holds the conversation and who has read it. Use `sbs_touch()` to
  mark it new and `sbs_tell()` for the email.
* An account may have two parents. `p_me` is the account. Which parent it is
  arrives in `p ->> '_by'`, which only the API sets. Ask `sbs_owner()`
  before anything that could take the account away.
* `requests.address` and house info in
  `accounts.sit_info` are where a child is, their name and what they are
  allergic to. They go to the sitter's parent from accepting until the day
  after, never in an email. House info is read live, never copied to a
  booking. See ADR 24.
* What parents write to each other is a message. Never add a note field to a
  booking or to the answer after it. What came with a request is also shown on
  the booking while it waits for an answer. See ADR 61.
* **Kids** are in `accounts.kids`: name, birth month, school, the
  year their class finishes, what was chosen in place of a school
  (`no_school`: private or none), the school year they were last checked, and
  whether they usually need a sitter. A student who babysits is one of them,
  through `sitters.kid_id`, and `sbs_save_kids()` keeps the page's name and
  grade the same (ADR 50). `sbs_kids_out()` turns the class year
  into this year's grade. `usualKids()` counts them by age into `q.who` until
  the member changes it. A request holds counts only. Once accepted,
  `sbs_kids_say()` names the saved kids in those age groups. A birth month
  never goes to another member. `groupOf()` in app.js and demo.js must agree
  with `sbs_age_group()`.
* **How two families are connected is `sbs_tie(p_me, p_other)`**, always from
  the reader's side. `sbs_circle()` is everyone a family knows and is known
  by: both said so, an invitation, or a finished sit. Others are told only how
  many of them are at the reader's own school, `sbs_known_at()`, never who.
  Whoever says they know a member is shown to that member alone,
  `sbs_says()`. Grades are `account_schools.class_years`, which
  `sbs_kid_schools()` writes from the kids and nothing else does. A row with
  `by_kid` false is a school they used to go to, or the one given when
  joining. See ADR 33. Grades are read through
  `sbs_classes()`, and there is no hiding them (ADR 35). A tile
  says it with `connection()`, or how far away they are when there is
  nothing closer to say (ADR 39). A grade names the reader's own kid
  and the school (Sibling in Hazel's grade at PS 107), and `fitTies()` says
  Sibling at PS 107 where that does not fit. `sbs_hired_at()` counts
  parents at the reader's school who hired the sitter, and never says who. On a
  tile the name is the student's, so there parents know the family, not them
  (ADR 41). Every I know them button is
  `knowButton()`. See ADR 27 to ADR 30.
* **What moves a sit** calls `sbs_lock_sit()` before it reads the request,
  and is sent the date and time its page showed, so a parent never agrees
  to what they did not see. Sits are called off through `sbs_call_off()`,
  which tells the other parents even when they turned emails off. A change to
  an accepted one is agreed to by `sbs_answer_by()` or `sbs_lapse()` cancels
  it (ADR 45).
* **An email that can be turned off** has a key in `sbs_save_mail()` and a
  line in `MAILS`, `PARENT_MAILS` or `ADMIN_MAILS` in app.js (ADR 46). Every email gets its
  foot in `letter()`. One that goes out to people who unsubscribed is in
  `ALWAYS` in `_mail.js`, which is only for what changes a booking or an
  account they have, and one that promotes the site to people with no account
  is in `promotes()` (ADR 47). `page()` lays every
  email out from a title, lines and lists of facts, so nothing writes its own
  HTML (ADR 49). Emails and
  pages say booking, never sit, but for the count of past sits on a sitter's
  tile and page.
* **Whether a sit is over is `sbs_over()`**, by the clock where it is
  (`sbs_zone()`). Never compare `sbs_ends()` with a clock of your own.
* A date is compared with `sbs_today()`, never `current_date`, which is
  London's and a day ahead of an evening here.
* A sign-in is deleted from Supabase Auth through `login_drops`, which keeps
  it until `dropLogins()` has done it. `sbs_expected()` says who stays.
* `rpc()` gives `error` when the database fails. Say so with a 503. Never
  read it as an empty answer.
* Emails go through `deliverAll()`, which adds the second parent.
* A plpgsql function is not checked until it runs, so a dropped table shows
  only when it is called. Test every branch.
* **Read docs/security.md before touching who sees what.** Measure distance
  only through `sbs_in_area()`, `sbs_ride()`, `sbs_away()`, never from `lat` and `lng`. Who opens a page
  kept for parents someone knows is `sbs_trusts()`, not `sbs_knows()`. A new
  list or page of students calls `sbs_look()`. A new field on a student's
  page goes through `sbs_reach()`. A name in an email goes through
  `oneLine()`. Every new action goes in `tests/attack.test.mjs`.
* `/demo` is `app.js` with `BASE` set to `/demo` and `demo.js` answering
  `send()`. Read the address with `here()`, move with `go()`, and put `BASE`
  in front of anything given to `history` directly, or the demo breaks out.
  Call the site only through `api()` or `send()`. When an answer from a
  function gains or loses a field, change `demo.js` too:
  `tests/demo.test.mjs` fails until they match. Its people, schools and town
  are invented and its phone numbers start 555. Keep them so. What would
  reach a real person is refused there, not pretended. See ADR 19.
* `/join` has a box to check, for being 18 or older and the terms, before its button works, and the server refuses a request without it.
* `agree()` is the line over the button on Welcome that says the
  reader is 18 or older and accepts both. Every new account passes Welcome.
  Which version someone accepted is not recorded.
* The typeface's zero has a slash through it. That is the typeface, not a
  bug. Evan has not asked for it to change.
* Every control is at least 48px tall and `tests/a11y.mjs` fails otherwise.

## Testing

* `npm run check` is lint, set in `biome.json`. Run it with the tests after
  every change. `tests/repo.test.mjs` holds what lint cannot see: a
  database function, action or class nothing uses, and a refusal with no
  words. A review goes by `docs/review/README.md`.
* `npm test` runs `tests/site.test.mjs`: the real migrations in PGlite and
  the real functions, with `tests/world.mjs` standing in for Supabase Auth,
  Supabase's database API, Turnstile, CloudMailin, Gravatar and the Census geocoder,
  which here knows the addresses in `PLACES` and nothing else. Only the
  admin's address has a picture there, a single green dot. Run it after any change to a
  function or a migration.
* `npm run dev` serves the same world at http://localhost:8788,
  and starts again when a function, a migration or a test changes. `/dev`
  signs in as any sample person and lists every email sent. Sample people
  are in `tests/seed.sql` and are all made up.
* `npm run a11y`, with the dev server running and Playwright installed,
  walks every page on a phone and a desktop and fails on any axe WCAG A or
  AA finding, any console message, any control under 48px, and any
  sideways scroll. Run it after any change to `public/`. Last clean run
  2026-12-25.
* `npm run dev` asks the real geocoder and suggestion service, falling
  back on the samples. Run it as `OFFLINE=1 npm run dev` for `npm run a11y`.
* The functions cache who is who in module memory. A test that changes an
  account's standing calls `w.forget()` first.
* Not covered by any test: real Supabase, CloudMailin, Gmail, Gravatar and Census geocoder.

## Migrations

Never edit an applied migration. The first one counts as applied from
2026-12-25, when Evan was given the command to push it, so every change to
the database is a new timestamped file. One that adds functions repeats
the closing block that revokes them from `anon` and `authenticated`.

## Deploying

`npm run live` is `scripts/live.mjs`: check, db, auth, keys, deploy, and
link. It drives the `supabase` and `wrangler` packages in `node_modules`
with the tokens in `.env`, never this computer's logins. A push to `main`
on GitHub deploys the site, so `deploy` only builds `main` again after the
keys change. The repository moved from Bitbucket, which Pages cannot
connect to, on 2026-12-25. Migrations are not applied by a push. A new
setting for the site goes in `.env.example`, `SITE_NEEDS` or `SITE_MAY`,
and README.md. Evan runs it. Do not run it for him. See ADR 15.

## Not built yet

The yearly fee for families who hire (Stripe), changing an email, paging past 500 sitters, limiting a sitter to certain
streets, and notifications on a phone.

## Keep documentation current

After code changes, update README.md and this file, and prune notes that no
longer apply.

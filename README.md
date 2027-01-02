# Student Babysitters

Parents list their 6th to 12th grade students as babysitters. Other
parents find them through people they already know and ask the sitter's
parent. Every account belongs to an adult.

It is live at https://student-babysitters.pages.dev.

## Run it on your computer

```
npm install
npm run dev
```

Open http://localhost:8788/dev. That page signs you in as any of the
sample people, the platform admin included, and shows every email the site
sends. Nothing else needs to be installed. The data resets when it stops.

## What is in this repo

| Path | What it is |
| --- | --- |
| `public/` | The site: `index.html`, `style.css`, `app.js`, the font and icons. The only folder that is published. |
| `public/privacy.html`, `public/terms.html` | The Privacy Policy and Terms of Service, as plain pages. |
| `public/demo.js` | The demo at `/demo`, linked from the homepage. |
| `functions/` | Cloudflare Pages Functions: the login, the API, the emails, looking up an address, the security headers. |
| `supabase/migrations/` | The tables and the database functions that enforce who sees what. |
| `supabase/config.toml`, `wrangler.toml` | The live projects' settings that are not secret. |
| `scripts/live.mjs` | `npm run live`: everything about the live site. |
| `tests/` | The tests, the local dev server, and the sample people. |
| `docs/adr/` | The decisions and the reasons for them. |

## What it does

* **Help** answers questions at `/help`, with a search and a page for each question that search engines can read, and **Contact us** looks for an answer before it sends a question to the
  addresses in `SUPERADMIN_EMAILS`. Reply to that email to answer. The questions are in `public/help.js`.
* **Joining** is by invitation for now. A parent joins when a member invites
  them, by a student's link, by a link you share at a school, or by asking to
  join with a name, an email, a ZIP code and what they want and being let in from the waitlist. Then a
  page each for their name and home, their kids, the schools and groups
  families know them from, and the page of a kid who babysits, in one list.
* **Names.** Members see each other's names, or Marcus C. for whoever chose
  that in their profile, and only the schools they share, until one invites or
  asks the other, or a request is accepted. A student and their parent's name
  are kept apart until there is a connection.
* **Invitations.** 100 a day, or 10 until a family already known here says it
  knows the member.
* **Logging in** is a link or a code sent by email. There are no passwords,
  and the page says the same thing to every address.
* **Sitters.** A parent adds a page for each student of theirs who
  babysits: first name, grade, an avatar on a plain color, an hourly rate
  for one kid and what each additional kid adds, the ages they watch (babies, toddlers,
  preschoolers, 5 to 7, 8 and up) and training, with dates:
  a babysitting course, CPR, first aid, epinephrine, or any other by name. A sitter is on their own, with an adult at home, or comes with
  their parent. The parent can pause the page.
* **Who sees a sitter.** The whole page is for families the parent says they know, families
  those parents know, and whoever has the student's link. Others see a grade, kind, price and rough
  distance, with no name for the student or the parent. The parent chooses who those are: every family nearby, families at
  their schools or groups, or nobody.
* **Adding a sitter** goes a step at a time with picture buttons. After
  the name, kind, kids and price, steps can be skipped, and the page stays a draft until it is published.
* **Calendar.** Bookings has a calendar of every sit, hired for or by a student
  of theirs. A sitter's page leads to when that one was hired.
* **Where a sitter goes.** How far from home, in miles, or a list of ZIP
  codes. Other parents never see either. A search only tells
  them whether the sitter comes to their address.
* **When a sitter is free.** The hours of a usual week, the longest one
  sit, and any date or range of dates that differs. The sitter's page shows it as a calendar.
* **Finding one.** The first page is a search bar in three parts: where
  (a street address, home by default), when (a date, a start and an end)
  and who (kids by age). It answers with tiles of the sitters who fit,
  each with the total price and how often they have sat here. A sitter whose family
  you do not know is listed for any date, with "Ask if free". Filters
  narrow the tiles after that.
* **Asking with no connection.** A family that sees the short page can still ask
  for a date. The sitter's parent sees the family's name, town and
  shared schools before answering, and to accept has to say whether they will go along
  or the student may go without them. The same is asked the first time a family they know books. The parent's name is given once they reply, and the student's once accepted.
* **Asking.** On a sitter's page a parent picks a free date and hours and
  the kids by age, sees the total, and sends a request with a message,
  whether an adult will be home, and any animals. The sitter's parent
  accepts or declines. The two parents message each other, and see each
  other's phone number once accepted. A sit that is over stays on record.
* **Bookings**, Messages, Notifications and Parents are a list with the open one beside it,
  or on a page of its own on a phone. Bookings are every sit asked for,
  what waits for an answer first, with a filter for a member who hires or has several
  sitters. Bookings, Messages and Parents can be searched. Each
  has a page with the date, time, price, kids, address, how the sitter gets
  home, and a question to answer: can Maya babysit?
* **Messages** are one conversation with each family, with each booking
  asked for as a small box among them. A parent can write without asking for a date.
* **A link to share.** Each sitter has one. Someone new makes an account
  and lands on that sitter's page. The student's parent is asked
  whether they know each one. Pausing the sitter's page stops the link.
* **Referrals.** Parents write one under their own name, and a sitter's
  parent can ask people they know, or anyone by email. After the
  day, the parent who hired says privately whether they would hire again, and the
  sitter's parent whether the sitter would babysit for them again. Each sees the other's answer, and nobody else does. Both can also write how it went, which
  goes to their messages, and both get an email that asks. The sitter's parent can write a referral for the family,
  which only the family and the sitters' parents they ask can read.
  A sitter's parent who is asked sees how many bookings the family had, with how many sitters, and how many it canceled.
* **Saving.** A heart keeps a sitter on My saved sitters, in the account menu. Nobody
  else is told.
* **A parent's page** has the schools in common, their babysitter and the
  activity between the two: who said they know whom, invitations, referrals and bookings.
* **Invitations.** Invite by email, see who has joined and how many
  invitations are left today.
* **The top** is Bookings, Messages and Notifications with the number new, and the
  member's picture, from Gravatar when they have one, which opens their
  menu.
* **Schools** are offered as they are typed, the ones nearby first. One that is
  not listed can be added. It counts at once, and is offered to others.
* **Admin** is an area of its own for the people who run the site. A switch
  in a bar over every page goes between it and the parent view. Its overview is for the last 30, 60 or 90 days or 12
  months, or dates of your own, with the totals, a chart that shows any date's numbers
  and the schools and parents with the most. Reports, messages, parents, sitters and
  bookings are each a list with the open one beside it. The waitlist has everyone who
  asked to join, to let in one at a time or together, and Schools makes, replaces and turns off each school's link. Parents and sitters can be
  filtered, by school for one. A report has a tab for the conversation with each
  parent. An account is suspended on the parent's page and a student's page is hidden
  on its own. A booking says what happened to it and when, and can be canceled or moved
  for its parents, who are both told by email. Admin never shows messages between
  parents, house info or a street address.

## Setup

A push to `main` on GitHub deploys the site. Everything else about it is
one command and one file. It needs Node 22.19 or later.

### Connecting GitHub, once

1. Make an empty private repository named student-babysitters on GitHub and
   push this one to it.
2. A Pages project made by uploading a folder cannot be connected to Git
   later. In Cloudflare, Workers & Pages, delete that one under its
   Settings, which frees the name.
3. Create a new one: Pages, Connect to Git, this repository. Name
   student-babysitters, production branch `main`, no build command, build
   output directory `public`.

The functions in `functions/` are deployed with it.

### The rest, from the command line

```
npm install
cp .env.example .env      then fill it in
npm run live check        what is missing, and which accounts answer
npm run live              the database, its settings, the keys, then a deploy
```

`npm run live` runs four steps, each of which can be run alone. Supabase
shows what it is about to change and asks first.

| Command | What it does | When |
| --- | --- | --- |
| `npm run live db` | Applies new files in `supabase/migrations/` | After adding one |
| `npm run live auth` | Sends `supabase/config.toml` | After changing it |
| `npm run live keys` | Sends the settings in `.env` to Cloudflare | After changing `.env`, then deploy |
| `npm run live deploy` | Deploys `main` again | After sending keys. A push does it too. |

### What goes in `.env`

| Line | Where it comes from |
| --- | --- |
| `SUPABASE_ACCESS_TOKEN` | https://supabase.com/dashboard/account/tokens, in the account that owns the project. It wins over `supabase login`, so nothing needs to be logged out. |
| `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` | https://dash.cloudflare.com/profile/api-tokens, a custom token with Account, Cloudflare Pages, Edit. The account id is on the Workers & Pages page. |
| `SUPERADMIN_EMAILS` | Your email. Needs no invitation and opens Admin. |
| `MAIL_ADDRESS` | The postal address at the foot of every email, which the CAN-SPAM Act asks for. Invitations do not go out without it. |
| `GMAIL_USER`, `GMAIL_APP_PASSWORD` | A Gmail account to send from until CloudMailin is ready, and an app password from https://myaccount.google.com/apppasswords. The account needs 2-Step Verification on. Everyone sees that address. Gmail allows about 500 emails a day. |
| `CLOUDMAILIN_USERNAME`, `CLOUDMAILIN_API_KEY`, `FROM_EMAIL` | CloudMailin, Outbound. `FROM_EMAIL` has to be on a domain verified there. Once all three are filled in they are used and Gmail is not. With neither, nobody can sign in from the page. |
| `TURNSTILE_SITE_KEY`, `TURNSTILE_SECRET_KEY` | The bot check on Join and Log in. In Cloudflare, Turnstile, Add widget, Managed, with `student-babysitters.pages.dev` as the hostname, and studentbabysitters.com when it is connected. Free. Without both there is no check. |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Optional. Continue with Google on Log in. See below. Without both there is no button. |
| `GEOAPIFY_KEY` | Optional. Address suggestions while typing. Without it they come from a free server that promises nothing. Get a free key at geoapify.com before launch. |
| `CANONICAL_URL` | Optional. `https://studentbabysitters.com`, once that domain opens the site. The pages.dev address then redirects. Change `site_url` in `supabase/config.toml` with it. |

The Supabase secret key is read from the project and passed to Cloudflare,
so it is never copied by hand. The two access tokens stay on this computer.
`npm run dev` reads `GEOAPIFY_KEY` from `.env` too.

### Signing in the first time

Sign in with the address in `SUPERADMIN_EMAILS`. Under Admin, Schools, add your
school and make its link. Share that link with its families, invite people you know under
Parents, and approve the others in the waitlist. Before any email is
set up, `npm run live link you@example.com` prints a link that signs you in.

### Continue with Google

1. At https://console.cloud.google.com, make a project named Student Babysitters.
2. Open Google Auth Platform, Get started. The app name is Student Babysitters, the audience is External.
3. Under Clients, Create client, Web application. Under Authorized redirect URIs add
   `https://student-babysitters.pages.dev/auth/google/back`, and the same path on studentbabysitters.com when it is connected.
4. Put the client ID and secret in `.env`, then `npm run live keys` and `npm run live deploy`.
5. Under Audience, Publish app.
6. To have Google show the site's name and logo on its screen, add them with the links to /privacy and /terms under
   Branding, and send it for verification. Google asks for proof of the domain, so do this once studentbabysitters.com is connected.

Only the email address is asked for. `npm run dev` has a page that stands in for Google. See ADR 82.

### Connecting the domain

In Cloudflare, open the Pages project, Custom domains, and add
studentbabysitters.com. Then set `CANONICAL_URL` and `site_url` and run
`npm run live`.

### Where addresses come from

Street addresses are looked up with the Census Bureau's geocoder, which
needs no account and no key, and ZIP codes in a table in the site. Both
cover the United States only. See ADR 7 and ADR 11.

## Photos

`public/home.jpg` is by Vitaly Gariev on Unsplash,
https://images.unsplash.com/photo-1713942590283-59867d5e3f8d, used under
the Unsplash License, which allows commercial use without credit.

Two things to know about it. The sitter in it is a young adult, not a
teenager: Unsplash has no free photo of a student that age
babysitting that was found. And the Unsplash License covers the picture,
not the two people in it, whose faces show. No model release comes with
it. For a site about kids, a photo taken for the site, or a licensed
stock photo with a release, would be safer before launch.

The two on Help are from Pexels, whose license allows commercial use without credit and does not allow a photo to suggest that
the people in it endorse the site. `public/help-student.jpg` is by Olia Danilevich, https://www.pexels.com/photo/5088186/, and
`public/help-parent.jpg` by Ketut Subiyanto, https://www.pexels.com/photo/4474035/. `public/join.jpg`, on the waitlist's page, is by Antonius Ferret,
https://www.pexels.com/photo/5275313/. All three show children's faces, as the homepage does.

`public/lost.jpg`, on the not found page, is by Avi Werde on Unsplash,
https://images.unsplash.com/photo-1566393996807-86e0a7b13315, under the
same license. It is a front porch with nobody in it.

## Privacy Policy and Terms

On The Vine Media, LLC is the company in both. They were written on
2026-12-26 from what the code does, and no lawyer has read them yet.

* **Read the inbox the site sends from**, `FROM_EMAIL` or `GMAIL_USER`. The email that a spot is ready asks people
  to reply to it.
* **privacy@studentbabysitters.com has to work.** It is the only way
  anyone can reach the company, and it is in both pages. Cloudflare's Email
  Routing forwards it to any inbox for free, once the domain is there.
* The policy promises an answer within 30 days to anyone who asks for their
  information, or to have it corrected or deleted. Members delete their own
  account in Profile. Someone who asked to join is removed in
  the waitlist. Someone who was invited or let in and never signed in
  has no account: delete their address from `invitations`, `join_requests`,
  `referral_asks` and `link_visits`, and from Users under Authentication.
* Change the date at the top of a page when you change it, and tell members
  when it matters.

## Going live

A database change goes first, then the push, one right after the other. Not between 10 AM and 2 PM New York time, when reminders go out: for that minute the old site cannot send them.

## Security

[docs/security.md](docs/security.md) has what the site protects, what was found
and fixed, what code cannot fix, and what to do when something goes wrong.
Run `npm run live prune` after a push that fixes something, and
`npm run live check` to see that Supabase's public key opens nothing.

## Sits

* **Times.** An end by 4 in the morning that is not after its start is the
  next day's. A date with a sit on it stays open for the rest of its hours.
* **Changes.** Free until a request is accepted. After that the other parent
  has to agree.
* **Kids and schools.** First name, birth month and year, school and grade,
  saved once, with whether they need a babysitter, babysit, or neither. The list of schools
  begins with homeschool or prefer not to say, and not in school, which has no grade. Either is there again on Edit. The
  ones who need a sitter are counted by age in every
  search and request. Grades go up every summer, and a parent is asked to
  check them. A school a kid leaves is kept under Other schools and groups, where a
  place of worship, a sports league or another group goes too. Other parents see a
  group only if they are in it. The list has
  the schools within 20 miles of home. Any other on the site is found by name,
  with PS 107 and P.S. 107 taken as the same,
  and one that is not there can be added.
* **Mother's Helpers** are listed with the rest. The Babysitter button
  leaves them out and keeps Student + Parent. Before asking for one, a parent
  says on their page that they will be home the whole time.
* **A ride home.** For a sitter who needs one, their page and the booking say
  about how many miles it is, never the address.
* **Not saved yet.** A form with a Save button says Unsaved changes beside it,
  and leaving asks whether to save.
* **Home.** A whole address, in its parts, filled in from what is typed.
* **How you know them.** Sitters are listed closest first: families you know,
  sitters parents at your school hired, families they know, a sibling in your kid's grade, then
  the nearest. Each tile says which, or about how many miles away they are. A
  request tells the sitter's parent the same. Parents lists those in
  your kids' grades.
* **Saying you know a parent** sends no email. The other parent sees it under
  Notifications.
* **Notifications**, the bell at the top, is what is new that is not a booking or
  a message: who says they know you and who knows you too, who joined from your
  invitation or your student's link, referrals asked for and written, parents
  who joined with kids in your kids' grades, and a new school year. The number
  is how many are new since the page was last opened. Which emails to get is
  Emails, under Settings.
* **The tour.** Signing up ends at the search, where six short notes point out the
  search, Bookings, Messages, My students, Parents and Settings. Skip ends it, and
  Help can start it again, in the demo for anyone not signed in.
* **Parents you may know.** The last of the parent's own steps in signing up asks which
  parents at their schools or known to parents they know they know, by full
  name. Any other can be found by a whole name, or invited by email. A parent can show a last initial instead, and is then not found. Afterwards it is
  the first list under Parents, with whoever says they know the member at the top,
  beside You know, a search and invitations.
* **Parent to parent, nearby** is what the site says of itself. A school is a
  way to recognize a family, not what a sitter has to share with you.
* **House info.** Emergency contacts, wifi, allergies, bedtime
  and anything else, written once and shown with every booking. The
  sitter's parent can share it with the student.
* **For the sit.** The address. The sitter's parent sees the town and ZIP code
  before answering, and the rest from accepting until the day after. Anything
  else for one date goes in a message.
* **Reminders.** `npm run live db` has Supabase's scheduler call
  `/tasks/daily` every 10 minutes from 15:00 to 18:59 UTC. Both parents hear
  the day before a sit, and the one who hired is asked how it went after
  the first time that student babysits for them.
  Each goes out once. In Supabase, Integrations, Cron shows whether it ran.
  Run `npm run live db` again after setting `CANONICAL_URL`.
* **Changing a booking.** The other parent accepts the new date or time by
  the time the email gives, or the booking is canceled. The scheduler calls
  `/tasks/lapse` every 10 minutes, all day, for the ones nobody answered.
* **Emails.** Each member chooses theirs under Settings. The
  admin also chooses daily, weekly and monthly summaries, and which single
  emails to get. Summaries go out with the reminders.
* **Unsubscribing.** Every email has a link that stops them, with no sign-in.
  Sign-in codes, date changes, cancellations and messages from the site still go out.
* **Two parents.** The second signs in with an email of their own to the same
  account, and has a name, a phone number and notifications of their own. The primary
  parent, whose name other families see first, can hand that to the other.
  Only the primary parent can remove the other or delete the account.
* **Blocking.** Works both ways. Only the one who did it is told. If the parent blocked
  or declined came by a student's link, the family's links stop, and Share makes new ones.

## The demo

`/demo` is the real site on made up families, with nobody signed in. It
runs in the visitor's browser. Nothing is sent or kept, and a reload starts
it over. The visitor is Alex, who hires sitters and has one of her own. A
request is accepted after five seconds, since nobody is there to answer it.
Inviting, sharing and reporting are refused. The
families are at the top of `public/demo.js`.

## Testing

```
npm run check     what lint can catch, in the pages, the functions and the tests
npm test          the rules about who may sign in and who sees what
npm run a11y      every page on a phone and a desktop, with the dev server running
```

`npm run a11y` needs Playwright: `npm install --no-save playwright`, then
`npx playwright install chromium`.

## Accessibility

Built to WCAG 2.1 AA, and checked on every page by `npm run a11y`:

* Text is 16px, and nothing is under 14px. The typeface is Atkinson
  Hyperlegible Next, drawn so similar letters are easy to tell apart.
* Every text and background pairing meets AA contrast, and the borders of
  fields and buttons meet the 3 to 1 for controls.
* Every button, field and menu item is at least 48px tall.
* State is always in words. Color only repeats it.
* A skip link, a visible focus ring on everything, a label on every field,
  errors announced and focused, focus moved to the page after each
  navigation, and Escape closes any dialog.
* The layout follows the system's settings for more contrast and reduced
  motion, and works from 320px wide without scrolling sideways.

## Phones

* The top holds four things on a phone: Bookings, Messages, Notifications and the member's
  picture, which opens the menu. The search bar is one line until tapped.
* Fields ask for the right keyboard and offer autofill: email, phone,
  one time code, name.
* Fields are 16px so iOS does not zoom in on focus.
* It can be added to the home screen, with its own icon and color.

## Security

By the OWASP Top 10:

* **Broken access control.** The browser reaches no table. Each action is
  one database function that checks the signed in account itself. The
  account comes from the session, never from the request. Tested case by
  case in `tests/site.test.mjs`.
* **Cryptographic failures.** HTTPS only, with HSTS. Session tokens are in
  HttpOnly, Secure, SameSite cookies. No passwords are stored, because
  there are none.
* **Injection.** Every database call is a function with typed arguments,
  and no SQL is built from text. An id that is not shaped like one is
  treated as missing. Everything shown on a page or in an email
  is escaped. The Content Security Policy allows no inline script.
* **Insecure design.** Students have no accounts and are never messaged.
  No student photos or last names. A family with no connection sees a short
  page with no name, school or schedule. Email addresses are never shown, and a
  phone number only after a request is accepted. A home address is seen
  by its owner alone, the address of a sit by the sitter's parent once they
  accept, and how far a sitter goes by their parent alone.
  A link opens one sitter, never the rest. Daily limits on invitations, requests, messages, reports, pages
  opened and address lookups.
* **Security misconfiguration.** Only `public/` is published. Row level
  security is on for every table with no policy, and the public keys hold
  no rights. The site refuses everything when its settings are missing.
* **Vulnerable components.** Nothing from a CDN. The one library, DataTables
  3.1.8 (MIT), is in `public/vendor/` and loads only on Admin. The packages in `package.json` are for testing and
  deploying only.
* **Authentication failures.** Supabase Auth, with one time links and
  codes, at most five in 15 minutes and 30 a day to one address, behind a Turnstile check, the answer never says which
  addresses exist, and the link needs a press so mail scanners cannot use
  it up or sign anyone in.
* **Integrity failures.** No third party script except Turnstile's on Join
  and Log in. A change must come from the site's own
  origin as JSON.
* **Logging.** Admin actions are written to
  `audit_log`.
* **Server side request forgery.** The functions call only Supabase,
  CloudMailin or Gmail, Turnstile, Gravatar, the Census geocoder, Geoapify and Photon, at
  fixed addresses. An address a
  member types goes into a query string and is never fetched.
* **Errors.** A failure answers with a plain sentence and no detail from
  the database.

## Not built yet

* The yearly fee for families who hire
* Changing an email address
* Limiting a sitter to certain streets. Distance and ZIP codes are built.
* Notifications on a phone. Email and the numbers at the top are what there is

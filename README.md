# Student Babysitters

Parents list their middle and high school students as babysitters. Other
parents find them through people they already know and ask the sitter's
parent. Every account belongs to an adult.

Not deployed yet. It runs locally, and has not been tried against a live
Supabase project, Google, or CloudMailin.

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
| `functions/` | Cloudflare Pages Functions: the login, the API, the emails, looking up an address, the security headers. |
| `supabase/migrations/` | The tables and the database functions that enforce who sees what. |
| `supabase/templates/` | The sign-in email to paste into Supabase. |
| `tests/` | The tests, the local dev server, and the sample people. |
| `docs/adr/` | The decisions and the reasons for them. |

## What it does

* **Joining** takes an invitation from a member. Everyone who invited a
  person is named on that person's page. Signing in is a link or a code
  sent by email. There are no passwords.
* **Sitters.** A parent adds a page for each student of theirs who
  babysits: first name, grade, an avatar on a plain color, an hourly rate
  for one kid and what each additional kid adds, the ages they watch (babies, toddlers,
  preschoolers, 5 to 7, 8 and up) and training. A sitter is on their own, with an adult at home, or comes with
  their parent. The parent can pause the page.
* **Who sees a sitter.** The parent chooses: every member, parents at
  their schools and parents they know, or only parents they know.
* **Adding a sitter** goes a step at a time with picture buttons. After
  the name, kind, kids and price, steps can be skipped, and the page stays a draft until it is published.
* **Sitters hired.** Everyone a member has hired, with a calendar of every
  sit or of one sitter's.
* **Where a sitter goes.** How far from home, in miles, or a list of ZIP
  codes. Other parents never see either. A search only tells
  them whether the sitter comes to their address.
* **When a sitter is free.** The hours of a usual week, the longest one
  sit, and any date that differs. The sitter's page shows it as a calendar.
* **Finding one.** The first page is a search bar in three parts: where
  (a street address, home by default), when (a date, a start and an end)
  and who (kids by age). It answers with tiles of the sitters who fit,
  each with the total price, how often they have sat here, what another
  parent wrote and the hours they are free that day. Filters
  narrow the tiles after that.
* **Asking.** On a sitter's page a parent picks a free date and hours and
  the kids by age, sees the total, and sends a request with a message,
  whether an adult will be home, and any animals. The sitter's parent
  accepts or declines. The two parents message each other, and see each
  other's phone number once accepted. A sit that is over stays on record.
* **Messages** come in tabs: waiting, upcoming, chats and past, with a
  filter for a member who hires or has several sitters.
* **Messages.** A parent can also write to another parent without asking
  for a date.
* **Vouching.** Parents recommend a sitter under their own name. After the
  day, the parent who hired says privately whether they would hire again.
* **Saving.** A heart keeps a sitter on the member's Saved page. Nobody
  else is told.
* **Invitations.** Invite by email, see who has joined and how many
  invitations are left today, and find who is already here from Google
  contacts, a phone's contacts or a contacts file.
* **The top** is a heart for Saved, Messages with the number new, and the
  member's picture, from Gravatar when they have one, which opens their
  menu.
* **Schools** are labels to filter by. Anyone can ask for one to be added.
* **Admin.** Approve schools, read reports, hide a sitter, suspend an
  account, mark an ID as checked.

## Setup

### 1. Supabase

1. Create a project.
2. `supabase link`, then `supabase db push` to apply `supabase/migrations/`.
3. Authentication, Sign In / Providers: turn off "Allow new users to sign
   up". Email stays on.
4. Authentication, Emails, Templates, Magic Link: paste
   `supabase/templates/sign-in-email.html`, subject "Sign in to Student
   Babysitters". Set the email code to 8 digits and 10 minutes.
5. Authentication, URL Configuration: set the Site URL to the site's address.
6. Authentication, Emails, SMTP: use your own sender. Supabase's built in
   one sends only a few emails an hour.

The functions send the service key as both `apikey` and the bearer token.
That is how condoboard works with the legacy `service_role` key. A project
with only the newer secret keys has not been tried.

### 2. Cloudflare Pages

Connect the repository. No build command. **Build output directory:
`public`**. Then set these on the project, the keys as secrets:

| Variable | What it is |
| --- | --- |
| `SUPABASE_URL` | The project's address |
| `SUPABASE_SERVICE_ROLE_KEY` | Its service key |
| `SUPERADMIN_EMAILS` | Your email. Needs no invitation and opens Admin. |
| `CANONICAL_URL` | `https://studentbabysitters.com`, so the pages.dev address redirects |
| `CLOUDMAILIN_USERNAME`, `CLOUDMAILIN_API_KEY`, `FROM_EMAIL` | For invitations and notices. Without them nothing is sent and the rest works. |
| `GEOAPIFY_KEY` | Address suggestions while typing. Without it they come from a free server that promises nothing. Get a free key at geoapify.com before launch. |
| `GOOGLE_CLIENT_ID` | Optional. Shows "Connect Google contacts" on Invitations. `npm run dev` reads it, and `GEOAPIFY_KEY`, from `.dev.vars` too. |

Sign in with the address in `SUPERADMIN_EMAILS`, add a school under Admin,
and invite the first families under People.

Street addresses are looked up with the Census Bureau's geocoder, which
needs no account and no key, and ZIP codes in a table in the site. Both
cover the United States only. See ADR 7 and ADR 11.

### 3. Google contacts, optional

In Google Cloud, turn on the People API, then create an OAuth client of
type Web application with the site's address, and http://localhost:8788
for trying it, as authorized JavaScript origins, and put its client id in
`GOOGLE_CLIENT_ID`. The consent screen needs the scopes `contacts.readonly`
and `contacts.other.readonly`. Google treats both as sensitive, so the app
must pass Google's verification before anyone outside your test users can
use it, and that asks for a published privacy policy. The contacts are
read in the browser. Only hashes of the addresses are sent to the site.

## Photo

`public/home.jpg` is by Vitaly Gariev on Unsplash,
https://images.unsplash.com/photo-1713942590283-59867d5e3f8d, used under
the Unsplash License, which allows commercial use without credit.

Two things to know about it. The sitter in it is a young adult, not a
teenager: Unsplash has no free photo of a middle or high school student
babysitting that was found. And the Unsplash License covers the picture,
not the two people in it, whose faces show. No model release comes with
it. For a site about kids, a photo taken for the site, or a licensed
stock photo with a release, would be safer before launch.

## Testing

```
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

* The top holds two things on a phone: Messages and the member's picture,
  which opens the menu. The search bar is one line until tapped.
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
  No student photos or last names. Email addresses are never shown, and a
  phone number only after a request is accepted. A home address is seen
  by its owner alone, and how far a sitter goes by their parent alone.
  Daily limits on invitations, requests, messages, reports, contact
  checks and address lookups.
* **Security misconfiguration.** Only `public/` is published. Row level
  security is on for every table with no policy, and the public keys hold
  no rights. The site refuses everything when its settings are missing.
* **Vulnerable components.** Nothing from a CDN and no runtime
  dependencies. The two packages in `package.json` are for tests only.
* **Authentication failures.** Supabase Auth, with one time links and
  codes. Only invited addresses are sent one, the answer never says which
  addresses exist, and the link needs a press so mail scanners cannot use
  it up or sign anyone in.
* **Integrity failures.** No third party script except Google's sign-in
  script when contacts are checked. A change must come from the site's own
  origin as JSON.
* **Logging.** Admin actions and contact checks are written to
  `audit_log`.
* **Server side request forgery.** The functions call only Supabase,
  CloudMailin, Gravatar, the Census geocoder, Geoapify and Photon, at
  fixed addresses. An address a
  member types goes into a query string and is never fetched.
* **Errors.** A failure answers with a plain sentence and no detail from
  the database.

Still open: no bot check on the sign-in and school request forms yet, and
no terms or privacy page.

## Not built yet

* The yearly fee for families who hire
* Identity checks through Stripe Identity. Today the admin sets the mark.
* Terms and a privacy page, to be written with a lawyer
* A bot check on the two public forms
* Changing an email address, and deleting one's own account
* Limiting a sitter to certain streets. Distance and ZIP codes are built.
* Notifications beyond the number on Messages
* Requesting the free part of a date that is partly taken. The search finds
  the sitter, but their calendar strikes out the whole date.
* Sits that run past midnight

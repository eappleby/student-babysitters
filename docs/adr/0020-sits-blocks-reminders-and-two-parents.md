# 20. Sits, blocks, reminders and two parents

Date: 2026-12-26

Status: accepted

## Context

Evan asked what an app like this was missing, and then for all of it:
blocking, details for the sit, reminders, deleting an account, sits past
midnight, dates partly taken, changing a request, repeat sits, a calendar
file, and two parents on one family.

## Decision

* **Midnight.** Spans stay two clock times. An end at or before 04:00 that
  is not after its start is the next day's. No new columns, and what was
  saved before means what it did.
* **Partly taken dates.** `sbs_free()` takes accepted sits out of a date's
  hours and leaves stretches of half an hour or more. A sitter cannot be
  accepted for two sits at once, which was possible before.
* **Repeats** are ordinary rows that share `series`. Search, calendars,
  counts and reminders needed no change. The conversation is on the first.
* **Changes** wait in `requests.change` for the other parent. The sitter's
  own parent may go past the hours on the page.
* **A second parent** is another email for the same account, not another
  account. Nothing about who owns a sitter or a request changed.
* **Blocks** are read in both directions by `sbs_sees()`. The other parent
  hears that a sit is off, not why.
* **Reminders** need a clock, which Cloudflare Pages does not have.
  Supabase's pg_cron calls the site through pg_net. `/tasks/daily` takes no
  key: it hands out each email once, when due, so calling it does no harm.
  15:00 UTC is morning and the same date in every state.
* **The calendar file** has clock times with no time zone, so it reads right
  for the two parents, who are in the same place as the sit.
* **Deleting** removes everything tied to the account and its sign-in. A
  report about someone who left keeps who it was about.

## Consequences

* `npm run live db` sets the schedule through Supabase's query endpoint,
  which they call experimental. If it fails the database is still updated,
  and the command says what to do.
* The address of a sit is not checked against how far the sitter goes. The
  sitter's parent sees it on accepting.
* A child's allergies are kept on each request until a week after the sit,
  and the last version on the account.

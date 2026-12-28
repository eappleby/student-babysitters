# 14. A sitter's own link, asking for referrals, and ranges of dates

Date: 2026-12-25. Decided by Evan, who asked that the student's parent
confirm whoever joins from a link.

## Decision

* **A link for each sitter**, `/s/` and 16 random characters, which the
  family shares. Someone signed out sees the sitter's first name and
  avatar and signs in with their email. A new address makes an account,
  fills in a profile and lands on that sitter's page.
* **A link opens one sitter.** An account made from one is `by_link`. It
  sees the sitters whose links it opened, whatever `visible_to` says, and
  no others. It cannot invite, check contacts, publish a sitter, write to
  a parent it has no tie to, or write a referral nobody asked it for. It
  can write to the sitter's parent and send a request.
* **The sitter's parent confirms them.** They are emailed, and the person
  waits at the top of Messages. No request from them can be accepted
  first. Confirming makes that parent the inviter on record and the
  account like any other. Declining takes the page away for good and
  declines what was asked. An email invitation from any other member also
  counts, as it does for everyone else.
* **A new link ends the old one**, and takes the page from everyone who
  came by it and has no request. Turning it off does the same. Evan took
  both buttons out on 2026-12-25. `sbs_sitter_link()` can still do either,
  and pausing the page stops the link.
* **Referrals** is the one word for what a parent writes about a sitter.
  The table is still `recommendations`. The sitter's parent asks people
  they know here, parents who hired, or anyone by email, who is then
  invited too. The one asked sees it over their messages and may say no.
* **A range of dates** (picked on the calendar since 2026-12-28, not in a dialog) is a first and last date, the days of the week, and
  free, not free or usual. It is kept as single dates in `sitter_days`,
  and the page puts them back together to show them.
* **Training** is a babysitting course, CPR, first aid or epinephrine, each
  with a date, and up to five others by name.
* **The sign-in email** goes through CloudMailin too. The site asks
  Supabase Auth for the link and code and sends them itself. Supabase
  sends none. See ADR 15.

## Why

A link can be forwarded or posted anywhere. If it opened the whole site,
one student's flyer would show every student to any stranger, and "anyone
who was invited to the site" would stop being true.

## What follows

A link that is posted in public lets anyone ask that one parent. They
answer or decline as with anyone else, and can end the link. Fifty new
addresses a day may join from one link, and one address is sent at most
ten sign-in emails in 15 minutes.

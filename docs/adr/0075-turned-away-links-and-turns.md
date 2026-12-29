# 75. Turned away for good, links that end, and one at a time

Date: 2026-12-29

Status: made in the review of 2026-12-29 while Evan was away. For him to confirm

## Context

The review found that turning someone away was a mark on their visits to a
student's link, which each thing that read it took another way, that a link
could not be taken back, that a search told when a student who is held back is
free, and that daily limits could be passed by many tries at one moment.

## Decision

* Whom a parent turned away is in `turned_away`, read by `sbs_turned_away()` alone. It
  closes the student's page, the link and writing to the parent. Saying they know
  the person outweighs it for as long as they say so.
* When someone who came by a link is turned away or blocked, or a second parent is
  removed, the family's links end, and Share makes new ones. The page says so.
* A search with a date lists a student with no connection whether or not they are
  free, and says "Ask if free".
* Whatever may be done only so often a day calls `sbs_in_turn()` first.
* No account may be called what the site is, or Admin or Support (`sbs_sites_name()`).
* A second parent is told whose family it is, and nothing else, until they agree.

## Consequences

* Families that were sent a link and had not opened it need the new one after a
  parent blocks someone who came by it.
* Evan decided on 2026-12-29 that blocking still hides the student from whoever
  blocked, that unpausing brings the old link back, and that a block goes with the
  account it is on. What each leaves open is in
  `docs/review/2026-12-29/07-security-review.md`.

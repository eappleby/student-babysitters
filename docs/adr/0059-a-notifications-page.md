# 59. A page for what is not a booking or a message

Date: 2026-12-28

Status: accepted by Evan. How it is laid out, and what a line opens, are changed by ADR 60. Changes where ADR 58 shows who knows a member.

## Context

Bars on Find a sitter and My students about who knows you, new parents and the
school year made both pages busy. Bookings also listed people who had joined
from a link and referrals asked for, and counted them.

## Decision

* A bell at the top, after Bookings and Messages, opens Notifications. Its
  number is what is new since the page was last opened
  (`accounts.notices_seen_at`).
* `sbs_notices()` works the list out from what is there. No table holds it. The
  kinds are `says`, `too`, `here`, `joined`, `ask`, `referral`, `grades` and
  `year`. What waits for an answer stays until it has one, and the rest for 30
  days.
* A line leads to where it is dealt with and has no buttons. Who joined from a
  link is confirmed or declined on their own page (`sbs_member()` gives
  `joined`), and a referral is written or refused where it opens.
* Nothing about a booking or a message is on it. Who joined from a link and
  referrals asked for are there and no longer on Bookings.
* Find a sitter and My students have no bars.
* Saved sitters are My saved sitters in the account menu, under My students, with
  no heart at the top.
* The page of which emails to get is Emails, at `/emails`.

## Consequences

* An email settings link in an email sent before this opens Notifications, which
  has a link to Emails.

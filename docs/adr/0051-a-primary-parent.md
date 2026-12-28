# 51. A primary parent

Date: 2026-12-27

Status: accepted by Evan

## Context

What the second parent did went out in the first one's name, and the first
one was whoever made the account.

## Decision

* What a parent does carries their own name: emails, through
  `sbs_sign_mail()`, and a booking, which keeps who asked and who answered in
  `requests.from_by` and `to_by`. Those are emails, so that a new name shows
  and a change of primary parent changes nothing. They are never sent to a page.
* The primary parent is the one whose name other families see first, on a
  student's page, a member's page and in Messages. The other is named beside them.
* The primary parent can hand that to the other, who can hand it back. Only the
  primary one can also remove the other or delete the account.
* `sbs_make_primary()` has the two change places between `accounts` and
  `partners`, so nothing else has to know. The account keeps its id.
* Both get emails, each by their own choices.
* Each parent says what they are to a student: `sitters.parent_is` for the
  primary one and `partner_is` for the other.

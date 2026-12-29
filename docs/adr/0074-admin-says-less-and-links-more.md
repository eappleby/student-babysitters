# 74. Admin says less and links more

Date: 2026-12-29

Status: accepted by Evan

## Context

After using the Admin of ADR 73, Evan found pages he does not need, things that
could be done in more than one place, and names that led nowhere.

## Decision

* The lists of invitations and of what the admins did are gone, from the pages and the
  database functions. A parent's page still has whom they invited, and `audit_log` is
  still written.
* An admin has a bar over every page, like the demo's, with a switch between Admin and
  Parent. The Admin tag at the top, and the links between the two in the menus, are gone.
* A student has a page in Admin, and every student's name leads to it. Their page is
  hidden there and nowhere else, as an account is suspended only on the parent's.
* A report has a tab for each conversation in place of both on one page.
* A booking has an Activity list: asked, answered, moved and canceled, with who and
  when. `requests` now has `canceled_at` and `canceled_by`, since only the first date of
  a repeat knew, and later news wrote over it. The totals count cancellations by them.
* Parents and Sitters can be filtered, and Overview links a school to its parents.
* Overview has four totals, Parents, Students, Bookings and Cancellations. Pointing at
  the chart shows a date and its numbers.

## Consequences

* For a booking canceled before this, the date is that of its latest news, which is
  the cancellation unless something followed it.

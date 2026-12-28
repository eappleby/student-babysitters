# 60. A list and what is open beside it

Date: 2026-12-28

Status: accepted by Evan. Changes the layout in ADR 59.

## Context

Evan wants Bookings, Messages and Notifications closer to Airbnb: a list at the
left and a large pane at the right for the line that is open.

## Decision

* From 900px wide the page is two panes that scroll on their own (`panes()`).
  Under that the list is one page and what it opens is another.
* `/messages` and `/notifications` open the first line on a wide screen, which
  reads it. `/bookings` shows the calendar until a line is opened. `/notifications/KIND-ID` is one notification, and one
  that has been answered leads back to the list.
* Bookings is one list with no tabs or headings: what waits for an answer, then
  what is ahead, then what is over. Those the number at the top counts have a dot.
  Bookings are searched in the browser. Messages are searched by `sbs_talks()`
  with `q`, which looks only in conversations the member can see. On a phone the
  calendar is a page of its own, `/bookings/calendar`.
* A notification shows the parent's own page, or the referral, or the parents who
  joined, with its buttons.
* A conversation has every booking asked for in it (`sbs_talk()` gives `at`,
  `state_at` and `over`) as small boxes among the messages. Dates asked for
  together are one box.

## Consequences

* Opening a line asks for the list again, so its marks are right.
* A notification keeps its dot until it is opened or the site is loaded again,
  while the number at the top ends when the page is opened.

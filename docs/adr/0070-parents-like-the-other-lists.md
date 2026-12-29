# 70. Parents like the other lists

Date: 2026-12-28

Status: accepted by Evan's request

## Context

Know you repeated Notifications, and the page had more text than Bookings and
Messages.

## Decision

* Parents has two lists. You may know comes first and starts with whoever says
  they know the member, marked as waiting. You know is for looking over who can
  see the member's full name and students' pages, and taking it back.
* A line is a name and one thing in common. No description over the list.
* An envelope opens invitations and a magnifying glass searches both lists. A
  first and last name also finds a parent on neither list, as before, by whole
  name alone.
* A parent's page opens with the same bar and row of buttons as a booking.
* The old addresses, `/parents/know-you` and `/parents/may-know`, lead to
  `/parents`.

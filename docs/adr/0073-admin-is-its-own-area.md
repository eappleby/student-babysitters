# 73. Admin is its own area

Date: 2026-12-28

Status: accepted by Evan

## Context

Admin was one page of tables inside a parent's pages. Evan wants it apart, with
more sections, a way to see how the site grows, and the means to act for parents.

## Decision

* Admin has its own top and menu, laid out as a parent's are: Bookings, Messages and
  Reports as pictures with what waits, and the rest under the face. Parent view
  leads back, and an admin lands in Admin.
* Reports, Messages, Parents and Bookings are a list with the open one beside it.
  A report has its details, where it was sent from, and a conversation with each
  parent. An account is suspended on the parent's own page, never from a report.
* The overview is totals, a chart of how they grew, and the schools and parents
  with the most, for a range of dates: the last 90 days at first, 30 or 60 days or
  12 months, or two dates of one's own picked on a calendar. Days are the admin's days, by their time zone.
* An admin sees who a booking is between, when, its price and how it stands, and
  its town. Not the messages between the two parents, house info, kids' names,
  phone numbers or a street address. The privacy policy says so.
* An admin can cancel a booking or change its date or time. Both parents are told
  by email that Student Babysitters did it, and it is kept in the activity log.

## Consequences

* What an admin does not see is still in the database. Evan decided on
  2026-12-29 not to encrypt those columns. Supabase encrypts the whole database at rest.
* The old addresses under `/admin` lead to the new ones.

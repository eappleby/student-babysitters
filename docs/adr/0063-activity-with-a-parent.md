# 63. Activity with a parent

Date: 2026-12-28

Status: accepted by Evan's request

## Decision

* A parent's page lists what there has been between them and the member, the newest
  first: who said they know whom, invitations, joining by a link, referrals and
  bookings. Five are shown, and a button shows the rest, up to 50.
* A notification about a parent opens that page, with no sentence over it.

## Consequences

* A request to a family the member cannot name yet is left out (`sbs_hidden()`).
  The parent's page would otherwise say whose student they asked for.
* A blocked parent's page shows none of it.

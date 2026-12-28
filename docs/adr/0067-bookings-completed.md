# 67. Bookings completed

Date: 2026-12-28

Status: accepted by Evan's request

## Decision

* Either parent may cancel an accepted booking before it starts, as before.
* A student's page says what share of their accepted bookings happened, and how many
  their parent canceled (`sbs_called_off()`).
* A parent answering a family they do not know is told how many bookings that family
  canceled.
* Neither is said under 5 bookings, where one sick day would look like a habit.

## Consequences

* A cancellation by the other parent, a change nobody answered in time, and a booking
  that ended with a block are not counted.
* The reason is not asked for or shown.

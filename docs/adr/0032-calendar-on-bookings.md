# 32. The calendar is on Bookings

Date: 2026-12-27

Status: accepted by Evan

## Decision

* Sitters hired is no longer a page of its own. Bookings has a Calendar tab
  beside Waiting, Upcoming and Past, with every accepted sit: the ones the
  member hired for and their own students'. The buttons above the tabs narrow
  it too.
* The heart leads to saved sitters and nothing else.
* `/hired/ID`, from a sitter's page, still shows when the member hired that one
  sitter. `/hired` leads to the calendar.
* `sbs_sits()` replaces `sbs_hired()` and says which side the member was on.

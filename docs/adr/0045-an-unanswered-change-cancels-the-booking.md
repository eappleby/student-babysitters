# 45. A change that is not agreed to cancels the booking

Date: 2026-12-27

Status: accepted by Evan

## Context

A change to an accepted booking waited for ever, and the other parent could
keep it as it was. But whoever asked can no longer make the first time, so
there was nothing to keep.

## Decision

* The other parent accepts the new date or time, or the booking is canceled.
  It is the same whichever parent asked.
* They have a day, or until two hours before the sit would start by either
  time. The email and the page say when. `sbs_answer_by()` works it out.
* Nobody answering by then cancels the booking, and both parents are told.
  Supabase's scheduler calls `/tasks/lapse` every ten minutes, and
  `sbs_lapse()` does what is due.
* Whoever asked can take it back until then, and the booking stays.
* These emails always go out, whatever a parent turned off.

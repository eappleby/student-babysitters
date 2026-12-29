# Code review, round 3

One separate reviewer, on the fixes of round 2 and a week of use on a phone
and a desktop. Four of its findings had one cause: turning someone away was a
mark on a visit to a student's link, which many never made, and each thing
that read those marks took them another way, so each fix moved the mistake.
Whom a parent turned away is now a table of its own, `turned_away`, read by
`sbs_turned_away()` alone, and the mark is gone.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| turned away, then known, then not: they keep the student's whole page | stale reader | real, from a review fix | fixed by the table, with a test |
| turning away someone the parent had written to first leaves the conversation open | silent default | real, from a review fix | fixed, with a test. They cannot begin another either |
| turning away does nothing once the newcomer's first parent has changed | stale reader | worth fixing, from a review fix | fixed by the table, with a test |
| Confirm and Decline say they worked, and did nothing, once another parent knows the newcomer | silent default | worth fixing | fixed, with a test |
| a student added later is open to someone turned away, by a link | silent default | minor | fixed by the table |
| deleting an account calls an unanswered request a booking | text | worth fixing, a review fix left half done | fixed, with a test |
| a referral refused by email still makes its writer someone the parent knows | silent default | worth fixing, from a review fix | fixed, with a test |
| Admin's search of Bookings does not know Waiting or Completed | second copy | worth fixing | fixed |
| a search of only a question mark finds everything, and oneil does not find O'Neil | silent default | minor, partly from a review fix | fixed |
| Admin asks to cancel a booking when it is a request | text | text | fixed |

This was the last round of this stage. What it led to is read by the security
review next, and is held by tests.

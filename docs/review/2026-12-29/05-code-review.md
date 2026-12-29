# Code review, round 2

One separate reviewer, on the fixes of round 1 first, then what round 1 had
not covered. Most of what it found was in or beside a fix. One check was
added to `repo.test.mjs`: a page that waits for something does not go
anywhere itself, which flagged the code as it was in one place.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| closing a report wipes what it says of who has left | lost data | real | fixed: a note is added to, with a test |
| a parent whose referral was removed is still asked by email | second copy | real, a review fix left half done | fixed: refused and said why, with a test |
| someone turned away and later known can never use the family's link | stale reader | real, partly from a review fix | fixed, with a test |
| New message refuses a whole name typed by hand when there is a second parent | silent default | real, from a review fix | fixed |
| turning someone away does nothing seen for a parent with no student page | silent default | worth fixing, a review fix left half done | fixed, with a test |
| after that, their page says they joined from a link | stale reader | worth fixing, from a review fix | fixed, with a test |
| a block, a removed page or the site calling off a request nobody answered is emailed as a booking | text | worth fixing, a review fix left half done | fixed, with a test |
| a second parent is not found by a whole name or email when others begin the same | silent default | worth fixing, from a review fix | fixed, with a test |
| opening a student's link pulls the reader back from where they went | race | worth fixing, a review fix left half done | fixed, held by a check |
| the admin's summary counts old bookings as accepted now | wrong measure | worth fixing | fixed, with a test |
| Admin's lists stop at 2,000 parents and do not say so | silent default | minor | fixed: the list says so |
| a last name after a hyphen is not found on Admin's Parents | second copy | minor | fixed: every search goes by words the same way |

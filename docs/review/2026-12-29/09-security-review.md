# Security review, round 3

The last round, by one separate reviewer, who also walked the whole site in
Chrome as several parents and the admin, on a phone and a desktop. Nothing
high or medium. No page failed to load, and no button said it did what it had
not. 209 real names of many origins were tried, and none was refused or cut.

| What could be done, or what broke | How bad | Ended |
| --- | --- | --- |
| a parent called Student Babysitter, without the s | Low, from a review fix | fixed, with a test |
| blocking someone ends every student's link, and the page speaks of one | Low, from a review fix | fixed: it says links |
| asking about a second student tells, in an answer no page shows, that one is blocked | Low, a review fix left half done | fixed: the answer is gone |

These three were fixed after it and are held by tests. The review is done.

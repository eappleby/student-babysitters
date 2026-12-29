# Code review, round 1

Two separate reviewers: one ran the site as every kind of member, in Chrome
too, with the evening in New York being tomorrow in UTC. The other read every
decision, the policy, the terms and every email against what happens. Neither
found anything shown to someone it should not be.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| a list that comes late takes the reader away from the page they went to next | race | real | fixed: a page says where to go and `render()` goes only if still there. In `a11y.mjs` |
| changing a booking at 11:30 PM opens at 6 AM, and saves it there | silent default | real | fixed |
| Decline on someone new who did not come by a link does nothing, and says it did | silent default | real | fixed, with a test. It is not offered once a booking of theirs was accepted |
| the bar of Admin stays over the homepage after signing out | stale reader | real | fixed, in `a11y.mjs` |
| a parent whose referral was removed is asked for another they cannot write | second copy | real, a review fix left half done | fixed, with a test |
| a report loses who it was about when the student's page is removed | stale reader | real | fixed, with a test |
| the hiring parent is told that a student comes without a parent when nobody was asked | silent default | real | fixed, with a test |
| the policy offers a setting that is gone, and leaves someone out of who sees a full name | text | real | fixed |
| Activity in Admin leaves out changes the parents agreed to | record missing | worth fixing | fixed, with a test |
| Cancellations counts requests that were never bookings | wrong measure | worth fixing | fixed, with a test |
| a parent suspended and restored is not told what was called off | stale reader | worth fixing | fixed, with a test |
| a report's note blames whoever reported when they leave | wrong measure | worth fixing | fixed, with a test |
| the policy leaves out cancellations, much of what Admin shows, and the page a report came from | text | worth fixing | fixed. For a lawyer to read |
| the invite form says a name stays on a page where it no longer is | text | worth fixing | fixed: They can see that you invited them |
| four pages are in a narrow column and a rule says none are | text | worth fixing | answered: the pages stay as Evan has seen them, and the rule is corrected |
| a second parent cannot be found in Admin, and stays signed in after leaving | silent default | minor | fixed, with a test |
| the demo keeps an address after a booking, leaves bookings of a removed student on, and tells a stranger who is free | second copy | minor | fixed |
| from the parent view the site's name leads an admin back to Admin | other | minor | fixed |
| how a student gets home is shown before an answer | other | minor | fixed, with a test |
| a request taken back is emailed as a canceled booking | text | minor | fixed, with a test |
| lines in `README.md`, `security.md` and the policy that are no longer true | text | text | fixed in the text pass |

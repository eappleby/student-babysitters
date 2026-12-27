# Code review, round 2

One separate reviewer, on the fixes of round 1 first. It ran them, in Chrome
at 9 PM New York time and on a real Postgres. Most of what it found was in
or beside a fix.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| after accepting several dates of which the first was taken, the page says Declined | stale reader | real, from a review fix | fixed, with a test |
| Join itself deleted old rows, so their sign-ins were never deleted, and one that failed was not tried again | silent default | real | fixed: they wait in `login_drops` until done, with a test |
| with the database down the page still said a link is not in use, or no schools near you | silent default | real | fixed |
| Supabase's trouble read as a wrong code | silent default | real | fixed, with a test |
| a time already gone could be asked for from a search, or when moving a sit | wrong measure | real | fixed |
| blocking a parent an hour after a sit undid it | wrong measure | real | fixed, with a test |
| tomorrow's sit counted as done from 7 PM | wrong measure | real | fixed, and the check now sees `<=` |
| asking your own second parent for a referral | untested | real, from a review fix | fixed, with a test |
| reminders fail while the database is new and the site is old | stale reader | real | answered: not put live between 10 AM and 2 PM New York time |
| someone on the waitlist who logs in from the link: still no email | stale reader | worth fixing | fixed, with a test |
| what was written for a booking cut to 600 characters | lost data | worth fixing | fixed |
| a change asked for as a block lands stays on the canceled sit | race | worth fixing | fixed |
| a sixth school could be added, and then no profile change saved | silent default | worth fixing | fixed, with a test |
| wrong counts of the other dates, in the list and an email, and one family asked twice | wrong measure | minor | fixed |
| a place that could not be looked up, and a name after 12th grade, refused with no reason | silent default | minor | fixed |
| joining again does not start the week over | stale reader | minor | fixed |
| the privacy policy said every email about sits can be turned off | text | text | fixed |

# Code review, round 1: what was decided and promised

One separate reviewer, who read every decision, the privacy policy, the
terms and every email, and walked each flow signed in and out.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| an address given on Join or a link stays in Supabase's sign-ins for good, though the policy says a week | stale reader | real | fixed, with a test |
| an address given on a link is never deleted, and a week later that link sends that person no more emails | stale reader | real | fixed, with a test |
| a parent who turned emails off is not told a sit is off when the other deletes their account | silent default | real | fixed, with a test. Cancellations too |
| a repeating request cannot be answered once its first date has passed or been taken | silent default | real | fixed, with a test |
| asking for a referral can send someone to a page they cannot open | stale reader | real | fixed, with a test |
| a blocked parent can still send a referral request | untested | worth fixing | fixed, with a test |
| confirming someone from a link puts their email address in the answer | untested | worth fixing | fixed, with a test |
| turning someone away tells them nothing, and lists their messages as a booking | silent default | worth fixing | fixed |
| opening a link shows a member's full name and schools to that family | stale reader | worth fixing | fixed, with a test |
| a parent on the waitlist who opens a link: the family is not emailed | stale reader | worth fixing | fixed, with a test |
| a change asked for on a later date cannot be found from Bookings | silent default | worth fixing | fixed, with a test |
| the Bookings list names parents, which Evan had decided against | text | worth fixing | fixed |
| the homepage says a parent approves whoever joins | stale reader | worth fixing | fixed |
| buttons that always fail: sharing a paused page, writing to someone who blocked you, moving a sit whose sitter is gone | silent default | minor | fixed |
| after 12th grade a page cannot be paused or changed, and nothing says why | silent default | minor | fixed, with a test |
| a refused profile loses the email that someone is waiting | untested | minor | fixed, with a test |
| inviting someone's second parent sends an invitation that never counts, and the 14 days are told to nobody | silent default | minor | fixed |
| the email for a whole request canceled says to check the other dates | silent default | text | fixed |
| six more lines in the docs that were no longer true | text | text | fixed |

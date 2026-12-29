# Security review, round 2

One separate reviewer, trying to get around each fix of round 1. Nothing
high.

| What could be done, or what broke | How bad | Ended |
| --- | --- | --- |
| "This is not my family" answers with the family's address, phone and schools | Medium | fixed, a fix left half done, with a test |
| an account named as the site by an invitation, or with letters that look like others | Medium | fixed for accents, digits and the common look-alikes, with a test. No list of these is ever whole |
| saving a school and saving kids at one moment can each wait for the other | Real, from a review fix | fixed, held by a check, run on a real Postgres |
| turning someone away again ends a link they never had | Real, from a review fix | fixed, `sbs_end_links()`, with a test |
| adding a second parent tells, without limit, whether an address is a member's | Low | fixed: counted first, with a test |
| asking for a referral tells someone that they are blocked | Low | fixed |
| someone blocked comes back by the link of a brother or sister | Low | fixed: every link of the family ends |
| an address nobody can place leaves out the town of a request | Low | fixed: the sitter's parent is told that the town is not known. Refused, it would stop addresses the map does not have |
| removing a second parent ends the students' links and says nothing | Low, from a review fix | fixed |
| address lookups and joining give way to many at one moment | Low | fixed |
| the number of bookings of a student held back goes up on the morning of one | Low | fixed: once it is over |
| a first parent who hands over the account and is removed keeps in for half a minute | Low | fixed |
| a name such as Mary St.James is cut short in emails | Minor, older | fixed: a dot gets a space after it |
| a test fails between 4 and 5 in the morning | Test | fixed |

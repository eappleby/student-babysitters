# Security review, round 1

One separate reviewer, on the code as it would ship, trying it as a member
who should not be one, a parent turned away or blocked, a second parent and a
stranger. Nothing high. Two checks were added: in `repo.test.mjs`, whatever
may be done only so often does it one at a time, and in `attack.test.mjs`
each attack below.

| What could be done | How bad | Ended |
| --- | --- | --- |
| someone added as a second parent by a wrong address is sent the family's address, kids and schools before agreeing | Medium | fixed: they get whose family it is and nothing else |
| many blocks at one moment go past 5 a day, and then tell whose student a held back page is. The same for invitations, searches and messages | Medium | fixed, `sbs_in_turn()`, run with 60 sessions on a real Postgres |
| 98 searches tell the hours of a student who is held back, and when they are out on a booking | Medium | fixed: a search says "Ask if free" for them, whether they are or not |
| a link put back together in the subject of an email the site sends | Medium | fixed |
| a member called Student Babysitters writes to parents as if they were the site | Medium | fixed: such a name is refused |
| a parent turned away or blocked deletes their account and comes back by the student's link. A second parent who was removed the same | Medium | fixed: the link goes with them, and Share makes a new one. Two parts are left, below |
| typing a school's name goes around the limit on schools | Low | fixed |
| someone blocked learns that an address is a member's by inviting it | Low | fixed |
| a request can leave out its town | Low | fixed |
| a second parent who was removed can act for half a minute | Low | fixed: they are asked after each time |
| signing out after an hour may leave the session alive at Supabase | Low, not shown | fixed: a working token is got first |
| an old deployment might answer at an address spelled oddly | Low, not shown | fixed |

Evan was asked about these on 2026-12-29 and keeps each as it is:

* A new account can still block 5 parents a day, and blocking a parent takes
  their student off the list, which tells whose student it was. Leaving the
  student there would end it, and the pop-up says neither sees the other's.
* Unpausing a page brings its old link back. Making a new one would stop links
  already sent.
* A block goes when the one blocked deletes their account. Keeping it means
  keeping a scrambled form of their address, which the policy would have to say.

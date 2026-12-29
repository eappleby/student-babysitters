# Simplify, round 3

The last of this stage, by one separate reviewer, who also ran the site in
Chrome and read what the first two rounds had read least.

| Finding | Where | Kind | Verdict | Ended |
| --- | --- | --- | --- | --- |
| signed out, a link from an email asks for the address twice | `render()` | stale reader | real | fixed, and `a11y.mjs` signs in that way |
| the next to sign in on a tab has the last one's search, which can be their home address | `S.q`, `S.f` | stale reader | real, a review fix left half done | fixed: `nothingKept()` starts all of it over |
| a second parent who blocks someone sees the first parent's name and phone as theirs, and can save them | `sbs_block` | second copy | real | fixed, with a test |
| New message cannot find a parent by a whole email, or by a last name after a hyphen | `sbs_admin_find` | silent default | worth fixing, from a review fix | fixed, with a test |
| a parent whose referral was removed is offered to write it again, and refused | `sbs_may_refer` | second copy | worth fixing | fixed: one rule, with a test |
| the demo keeps a referral after a block | `demo.js` | second copy | minor | fixed |
| Puerto Rico can be a home and not be chosen as a state | `STATES` | second copy | minor | fixed |
| a branch that cannot run, and two notes about what is gone | `app.js`, `_geo.js` | no reader | minor | fixed |
| the demo can repeat a booking, which no page asks for | `demo.js` | no reader | minor | answered: so can the database, on purpose, and the demo follows it |
| three more notes no longer true | `CLAUDE.md` | text | text | fixed in the text pass |

What this round led to is read next by the code review.

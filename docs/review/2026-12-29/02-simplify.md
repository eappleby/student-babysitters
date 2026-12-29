# Simplify, round 2

Reviewed after round 1's fixes, by one separate reviewer. One check was added
to `repo.test.mjs`: a picture in `ICON` that no page shows.

| Finding | Where | Kind | Verdict | Ended |
| --- | --- | --- | --- | --- |
| suspending a parent emails the others that this parent canceled | `sbs_admin_set_account` | stale reader | real, a review fix left half done | fixed: it says Student Babysitters did, with a test |
| New message cannot find a parent whose short name is inside five others | `sbs_admin_find` | silent default | real, from a review fix | fixed: a word begins a name, and a whole name comes first, with a test |
| Parents costs two of the 200 looks each time it is opened, so a new member who says whom they know soon runs out and is reported | `sbs_classmates` | wasted work | worth fixing | fixed: it is part of `sbs_may_know`, and one look |
| the lists of whoever was signed in are shown to the next to sign in on that tab | `S.parents`, `S.kept` | stale reader | worth fixing | fixed in `loadMe()` |
| bookings the site called off before this are still put down to a parent | migration | wrong measure | minor | fixed in the same migration, run on older data |
| two answers, a picture and three copies in Admin left behind | several | no reader | minor | fixed |
| a list kept in Admin can say Waiting beside a booking that was just accepted | `adminList()` | stale reader | minor, from a review fix | fixed for a visit to the parent view. Answered for the rest: opening the list asks again |
| notes on tiles, tabs and `canceled_by` | `CLAUDE.md` | text | text | fixed in the text pass |

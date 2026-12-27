# Code review, round 3

One separate reviewer, on the fixes of round 2 and whole flows. Six of its
eleven findings had one cause: the database did not know which time zone a
sit is in, so each fix moved the mistake. Now `sbs_zone()` works it out from
the sitter's home and `sbs_over()` goes by it.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| a sit not begun is left on after a block or removal, west of New York | wrong measure | real, from a review fix | fixed, with a test |
| Cancel all undoes a sit that just happened | wrong measure | real | fixed, with a test |
| for five hours after the first date the later ones drop out of sight | wrong measure | real | fixed, with a test |
| deleting an account says a sit that happened is canceled | wrong measure | worth fixing | fixed |
| a change left waiting books a new sit after a block, removal or suspension | stale reader | real | fixed, with a test |
| a sit under way can no longer be extended | wrong measure | worth fixing, from a review fix | fixed |
| two families' links, and only one family told | silent default | worth fixing | fixed, with a test |
| sign-ins that cannot be deleted hold up the rest, and some are never queued | silent default | worth fixing | fixed, with a test |
| a success read as a failure in the log | silent default | text | fixed |
| pressing the declined first date opens the next one that is on | other | minor | answered: every date is listed there |

This was the last round. What it led to was checked by tests, by breaking
each fix to see a test fail, and on a real Postgres, not by another reviewer.

The tests had come to take three minutes. They share one prepared database
now, and take under one.

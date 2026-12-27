# Code review, round 1: is it correct

One separate reviewer, who ran the code, and a real Postgres with two
sessions at once. The last six rows were found by the reviewer of
[what was decided](03-code-review-spec.md) as well and are listed there.

| Finding | Kind | Verdict | Ended |
| --- | --- | --- | --- |
| two parents acting at one moment could double book, move an accepted sit, or be told a canceled sit is on | race | real | fixed: whatever moves a sit waits its turn. Seven pairs run against a real Postgres, and `repo.test.mjs` holds the order |
| a parent accepts a date or time that was changed after they opened the page | stale reader | real | fixed, with a test |
| "today" was London's, so from 7 PM in New York tonight was refused | wrong measure | real | fixed, with a test and a check |
| reminders are cut off when the scheduler hangs up before every email has left | silent default | real | fixed: answered first, sent after |
| two calls at one moment send every reminder twice | race | real | fixed, run against a real Postgres |
| the review's own database change lost what was written for one booking | lost data | real, from a review fix | fixed, run on older data |
| $2.50 for each additional kid was saved as nothing | silent default | real | fixed, with a test |
| suspending an account, or removing a sitter, left its sits standing | stale reader | real | fixed: they are called off and the other parents told, with a test |
| a database or sign-in failure read as "not in use", "check your email" or "too many tries", or signed everyone out | silent default | real | fixed and logged, with a test |
| a note "for this sit" was written on every date | wrong measure | worth fixing | fixed, with a test |
| a block did not mark the canceled sit as new | stale reader | worth fixing | fixed |
| seven rules no test held | untested | worth fixing | tests added |
| two parents saving house info undid each other | lost data | worth fixing | fixed, with a test |
| Sign out looked done when it had failed | silent default | worth fixing | fixed |
| hours after midnight offered and refused, a time already gone today, an address that was only a ZIP code, a suspended lead that could not be removed, a failed Remove | silent default | minor | fixed |
| no index for counting a parent's messages | wasted work | minor | fixed |

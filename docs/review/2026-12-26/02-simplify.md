# Simplify, round 2

Reviewed after round 1's fixes and House info, by one separate reviewer.

| Finding | Where | Kind | Verdict | Ended |
| --- | --- | --- | --- | --- |
| after logging out, logging in or joining fails the bot check until the page is loaded again | `functions/auth`, `app.js` `loadMe()` | stale reader | real | fixed, with a test |
| the linter is in `package.json` and not in the lock file, which stops a clean install | `package-lock.json` | stale reader | real, from a review fix | fixed |
| a canceled request shows the hiring parent their own house info | `app.js:1519` | silent default | worth fixing | fixed |
| the check for unused classes counted words in comments | `repo.test.mjs` | untested | worth fixing, from a review fix | fixed, with six rules it had passed |
| a second list of what the demo refuses, a leftover total, a helper used once, a comment on the wrong function, arguments nobody takes, options no test passes | several | no reader | minor | fixed |
| `npm run check` in no doc | `README.md`, `CLAUDE.md` | text | text | fixed |
| the test for a confirmed family is in two functions | `sbs_request`, `sbs_decide_request` | second copy | minor | answered: a helper when one is next replaced |

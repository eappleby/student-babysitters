# Simplify, round 1

Reviewed at `ce43310`, the whole code, by one separate reviewer and by lint
and the checks in `tests/repo.test.mjs`, which were written first and flagged
the code as it was: 24 places by lint, 6 classes with no page.

| Finding | Where | Kind | Verdict | Ended |
| --- | --- | --- | --- | --- |
| locals, parameters and classes nothing uses | `app.js`, `style.css`, `functions` | no reader | minor | fixed, held by `npm run check` and `repo.test.mjs` |
| a request sent with a count and no ages skips the ages a sitter watches | `sbs_send_request` | silent default | real | fixed, with a test |
| the demo refuses hours past midnight, which the site takes | `demo.js:343` | second copy | real | fixed, with a test |
| the demo's dog reads as no animals | `demo.js:111` | second copy | real | fixed, with a test |
| Admin loads the tables library again after every button | `app.js:2498` | wasted work | worth fixing | fixed |
| one date and a range of dates set by two functions, with different refusals | `sbs_set_day`, `sbs_set_days` | second copy | worth fixing | fixed, `sbs_set_day` is gone |
| a report from a booking does not say so in Admin | `app.js:2525` | no reader | worth fixing | fixed |
| `npm run live check` says a database that is behind is fine | `live.mjs:81` | silent default | real | fixed, it counts what is missing |
| start and end choices written five times | `app.js` | second copy | worth fixing | fixed |
| `requests.last_by` and `accounts.verified_at` have no reader | migrations | no reader | minor | fixed, both are dropped |
| a condition that is always true reads as a privacy rule | `sbs_request` | unclear name | minor | fixed |
| the tile works out a total the server already sent and tests | `app.js:316` | second copy | minor | fixed |
| filters, dates, errors, how a sitter gets home, and the project's keys each written twice | `app.js`, `live.mjs` | second copy | minor | fixed |
| `/request-school`, a count of emails sent, `--radius`, an undocumented key in `.env` | several | no reader | minor | fixed |
| dates of when a person acted have no reader | five columns | no reader | minor | answered: a record of what happened |
| a few answer keys no page reads | several functions | no reader | minor | answered: dropped when a function is next replaced |
| guards for a sit with no day | several functions | no reader | minor | answered: harmless |
| the whole profile is built to check a session, every 30 seconds | `sbs_session` | wasted work | minor | answered: small at this load |
| the school check is in three functions | `sbs_add_school` and two more | second copy | minor | answered: a helper when one is next replaced |
| the price and avatar code runs for every step of a sitter's form | `app.js:1970` | wasted work | minor | answered: not worth moving |

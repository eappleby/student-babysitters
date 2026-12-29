# Review

How a large change is checked before it goes live. It is Geodesix's
`geodesix:review`, cut to what fits one site with no build step. To run it,
ask Claude to review the changes by this page.

## The gate

`npm run check` and `npm test` pass, and `npm run a11y` finds no problem.

## Rounds

Three stages in order, since each changes what the next one reads:

1. **Simplify.** Dead code, second copies, work done twice, nothing's reader.
2. **Code review.** One reviewer for whether it is correct, one for whether
   it does what was decided and what the privacy policy promises.
3. **Security review.** Last, on the code as it will ship.

Each round has a reviewer who did not write the code and has a frozen copy
of all of it. A stage ends on a round with nothing real or worth fixing, or
after three, with what is left said plainly. When a round finds the last
round's fix in another place, look for the one cause under both.

* A finding names what goes wrong. Taste is not a finding.
* What a machine can catch gets its check first: lint, or a test in
  `tests/repo.test.mjs`. The check has to flag the code as it was.
* Anything else that is fixed gets a test that failed before the fix.
* A fix covers every place the mistake is in.
* A finding that is not fixed is answered with the reason, and later
  reviewers are told.
* A brief sets no limit, and "nothing found" is an answer.
* Every round leaves a file here, in a folder named for the day.
* Docs are fixed once at the end.

## Left out

Rules about TypeScript, React, Clerk, the monorepo, evaluations and
pipelines, a commit for every round, and comparing whole objects in every
test, which would mean writing the older tests again.

## Kinds seen

| Kind | What it looks like | Stopped by |
| --- | --- | --- |
| No reader | a column, class, id, picture, action or argument nothing uses | `npm run check`, `repo.test.mjs` |
| Second copy | the demo or a page keeps its own version of a rule | `demo.test.mjs` for the demo |
| Stale reader | something changes and what reads it does not | |
| Silent default | a miss or a failure that reads as an answer | |
| Race | two parents, or two pages, at one moment | `repo.test.mjs` for sits, for daily limits and for a page that goes elsewhere after waiting. A new kind is run on a real Postgres with many sessions |
| Wrong measure | today, a date or a count of something else | `repo.test.mjs` for today and for who canceled, `sbs_over()` for whether a sit is over |
| Untested | a promise with no test that fails without it | |
| Fix left half done | a review's own fix covers the place it was found in and not the others | Most of what later rounds find. Before fixing, list every place. When a fix moves the mistake, look for one thing that means two |

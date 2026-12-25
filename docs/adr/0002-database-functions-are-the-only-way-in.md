# 2. Database functions are the only way in

Date: 2026-12-24.

## Decision

The browser never reaches a table. Every table has row level security on
with no policy, and `anon` and `authenticated` hold no rights. Each thing a
parent can do is one `sbs_` function, run with the service key by a Pages
Function that has already worked out who is signed in and passes that
account as `p_me`. The function decides what `p_me` may see or change.

## Why

The rules here are per person and per pair of parents, not per building, so
condoboard's one policy per table does not fit. A short list of named
actions is easier to check than policies on eleven tables, and the same
functions run in the tests. For a site holding details about minors, the
smaller the surface the better.

## What follows

A new feature is a function, a line in `ACTIONS`, and a test. A table that
is added must turn row level security on and revoke from `anon` and
`authenticated`, and a function must be named `sbs_` something so the last
block of the migration locks it to the service key. A later migration has
to repeat that block for its own functions.

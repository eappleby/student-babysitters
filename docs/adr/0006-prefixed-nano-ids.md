# 6. Ids are a 4 letter prefix and a nano id

Date: 2026-12-24. Decided by Evan.

## Decision

Every id is a prefix, an underscore and 16 random letters and digits, such
as `sitr_4fK9mQ2xLb7TnY0c`. The prefixes: acct, invt, schl, sreq, sitr,
recm, rqst, mesg, rprt.

They are made in the database by `sbs_id()`, from the random bytes of two
UUIDs, so nothing outside Postgres is needed and no extension has to be on.
Sixteen characters from 62 is about 95 bits.

## Why

An id says what it names when it turns up in a log, an address or a
support email, and it is shorter than a UUID in an address.

## What follows

`sbs_key()` accepts only that shape, and the routes in `app.js` match it.
`audit_log` keeps a plain number, since nothing refers to its rows.

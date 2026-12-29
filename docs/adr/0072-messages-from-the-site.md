# 72. Messages from the site

Date: 2026-12-28

Status: accepted by Evan's request

## Context

The admin read reports and could hide a page or suspend an account, but had no way
to ask either parent about it.

## Decision

* An admin can write to whoever reported a concern, to the parent it is about, or to
  anyone in the People list. It comes from Student Babysitters, not from the admin,
  who is also a parent here.
* There is one conversation for each account, in its own table, `site_messages`. In
  `requests` and `messages` it would connect the admin's family with theirs, a block
  would stop it, and the other admins could not read it.
* The parent finds it in Messages and can answer. They cannot begin one.
* The email says only that there is a message, and goes out even to a parent who
  stopped emails. An answer is emailed to the admins.
* Hide page says what it does before it does it. Closed reports, and what was done
  about them, can be looked up again.

## Consequences

* A suspended parent cannot sign in, so they cannot be written to.

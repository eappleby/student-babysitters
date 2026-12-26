# 21. Hardening

Date: 2026-12-26

Status: accepted

## Context

Evan asked for a thorough security and adversarial review, since the site
holds information about minors. docs/security.md has what was found.

## Decision

* **Blur the home, not the answer.** Limits on questions only slow someone
  down. Each account has a second point, moved at random by up to 0.35
  miles, and distances are measured from it with 0.35 added. A sitter may
  now be offered up to 0.7 miles past the distance chosen. Their parent sees
  the address before the sit and can say no. The point changes only when
  the address does, so asking again teaches nothing.
* **Trust runs one way.** `sbs_knows()` still marks a family as known.
  `sbs_trusts()` decides who opens a page kept for parents they know.
* **Limits live in the database,** counted by account or by email address,
  so they hold whichever server answers.
* **Refuse contact details** in what is written about a student. It catches
  the ordinary ones, not someone determined to hide one.

## Consequences

* A parent who invited another no longer sees her page kept for parents she
  knows until she says she knows them, on their page.
* Rollback in Cloudflare is gone after `npm run live prune`. A revert and a
  push does the same.

# 58. No email for saying you know a parent

Date: 2026-12-28

Status: accepted by Evan. Changes ADR 55, which sent one. Where it shows is changed by ADR 59.

## Context

A new member may say they know many parents in a few minutes. Each of those
parents got an email, and so did the member for each one who said so back.

## Decision

* Neither sends an email. Nor does inviting an address that is already a
  member's, which is saying one knows them.
* `sbs_new()` counts them as `parents`: who says they know the member, and who
  said so back in the last 30 days (`sbs_knows_too()`), since
  `accounts.parents_seen_at`.
* The number is on the account button and beside Parents you know in its menu.
  Find a sitter and My students have a line. Opening Know you ends all of it.
* An email still goes to someone invited who is not a member, and to a parent
  when someone joins from their student's link.

## Consequences

* A parent who does not come back to the site does not learn of it, and the
  other waits longer to see their student.

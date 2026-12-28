# 66. Referrals removed

Date: 2026-12-28

Status: accepted by Evan's request

## Decision

* A student's page says how many referrals their parent removed, under the ones that
  are left. It does not say who wrote them or what they said.
* The count is of the `drop_referral` lines in `audit_log`, which are kept. One the
  author takes back is not counted.

## Consequences

* A parent is told this before removing one.
* Someone who writes an unkind referral leaves a mark even once it is removed.
  Nobody can write a second one after that.

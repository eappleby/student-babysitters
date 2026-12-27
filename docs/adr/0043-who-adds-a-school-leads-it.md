# 43. Whoever adds a school leads it

Date: 2026-12-27

Status: replaced by ADR 44

## Decision

* Under Admin, a pending school shows the parent who added it as its lead.
  Approving the school makes them its lead, and declining it does not.
* That does not approve the parent. On the waitlist they stay there, and are
  sent no email about it.
* The admin can remove them as lead, as before.

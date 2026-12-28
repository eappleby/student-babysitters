# 56. Who may ask

Date: 2026-12-28

Status: accepted by Evan. What the asker is told of the parent is changed by ADR 57. ADR 65 takes away the parent's choice of who may ask. Changes who sees a whole page and who may ask in ADR 55.

## Context

With ADR 55 only families a parent already knew could hire, which is fewer
than before. Evan wants it to be safe and also useful.

## Decision

* One degree away opens the whole page: a parent the student's own parent
  knows (`sbs_trusts()`) knows the viewer (`sbs_mutual()`). Both of those are
  said by someone other than the viewer. The viewer is told how many such
  parents there are, never who.
* A family with no connection sees the limited page and may still ask for a
  date. The parent chooses for each student (`sitters.strangers`): they come
  along at least the first time, which is the default, the student goes alone, or no
  requests from these families.
* Such a request is marked `stranger`. The parent answering sees the asker's
  full name, town, shared schools, when they joined and how often they have
  hired here.
* The asker is not told the student's name, or that a time is taken, until the
  request is accepted (`sbs_called()`).
* A family has one such request open with a student's parent at a time, and at
  most 3 in 30 days. A newcomer sends 5 a day. Nobody sends a repeating one.
* After a booking has happened the two families know each other, by ADR 55.
* Accepting no longer needs a newcomer confirmed. Accepting is the parent's
  own decision, and the page shows what they would confirm by.

## Consequences

* A parent who says they know someone carelessly opens their friends' students'
  pages to them. Only families we know closes a page to that.
* Being at the same school is shown, and is not a connection.
* The site does not say anyone is safe, and does not check that the parent came.

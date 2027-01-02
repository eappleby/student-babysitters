# 81. Referrals for families

Date: 2027-01-01

Status: accepted by Evan's request.

## Context

A student has referrals, and a family that asks had only numbers beside it. A few signed words say more than an answer
added up without names (ADR 80).

## Decision

* A sitter's parent can write one about a family once their student has babysat for them, on that booking, where a
  parent who hired writes theirs (ADR 68). Friends and neighbors cannot, and nobody can be asked for one.
* A sitter's parent reads them on a request while it waits for an answer and until the booking is over. They are not on
  the family's page for others or in search. The family reads their own on their own page, and is notified of a new one.
* The family can remove one. Requests then say how many were removed, not whose, and its writer cannot write another, as
  for a student (ADR 66).
* It is not in the email that asks how it went, which already asks for enough.
* Whoever reads one may know neither family, and kids' names are kept from them until they accept. So no name of the
  writer's student is put beside it, only that the writers are parents of students who babysat for the family. The form
  asks to leave names out, and asks again when a word looks like a name. It can be kept, since it may not be one.
  It was compared with the names both families had saved for a day, until the review of 2027-01-01 found that the
  answer let a sitter's parent guess at the other family's kids. A referral for a student may name the
  student, whom its readers can see, and its form asks the writer to leave out their own kids' names. That is not
  checked, since those are the writer's own to share.

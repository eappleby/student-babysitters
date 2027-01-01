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

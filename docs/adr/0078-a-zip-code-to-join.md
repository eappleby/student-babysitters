# 78. The waitlist asks for a ZIP code

Date: 2026-12-31

Status: accepted by Evan. Changes what is asked for in ADR 76.

## Context

The waitlist asked for a kids' school as free text. Some families have
no school yet, some have several, and one school was written several ways, so
the list could not be sorted by it. Evan also wanted to know why each came.

## Decision

* `/join` asks for a name, an email, a ZIP code and what they want: find a babysitter, help their student babysit, or both.
* The ZIP code has to be one in the table in `functions/_zips.js`. The admin searches the list by it, so a
  neighborhood can be let in together. The list can also be narrowed to one of the two sides.
* What they wrote is not asked again at sign-up. The ZIP code is filled in, and `accounts.role` is set. Both is
  kept as `sitter`, since a sitter's parent can hire too. Someone invited is asked the same question then.
* The button works once a box is checked that says they are 18 or older and agree to the privacy policy and terms. The server refuses a request without it, so
  everyone on the list has confirmed both. Sign-up says the same again, for whoever did not come by the list.
* Whoever asked before this keeps the school they wrote on the list, in the ZIP code's place.

## Consequences

* The list no longer says which school someone is from. A school is opened with its link instead.

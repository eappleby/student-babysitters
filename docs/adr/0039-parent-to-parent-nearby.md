# 39. Parent to parent, nearby

Date: 2026-12-27

Status: accepted by Evan

## Context

Parents who hire mostly have kids in elementary school or younger, and sitters
are in middle or high school. A sitter is almost never at the reader's school,
so saying "at your school" of sitters was confusing, and a school in common
says little more than living nearby does.

## Decision

* The site says two things of itself, true of every sitter: parents arrange it
  with parents, and the sitters are nearby. The homepage reads Book a
  babysitter, parent to parent.
* A school is how a parent recognizes families: how many parents at their own
  kid's school know a sitter's family, and a sibling in their kid's grade. Both
  stay. Family at a school is gone from tiles.
* Every tile with nothing closer to say gives about how many miles away the
  sitter is, in whole miles from the moved point of ADR 21, as ADR 37 does for
  a ride. This replaces ADR 37's rule that only a sitter who needs a ride shows
  a distance. Someone on the waitlist is not told.
* Sitters are listed by connection, and then nearest first.
* A new student's page is seen by every approved member unless its parent
  narrows it. Pages made before this keep what they had.
* Kids, grades, past schools and approving a school at a time are as they were.

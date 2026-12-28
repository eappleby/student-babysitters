# 50. Two parents, and kids kept once

Date: 2026-12-27

Status: accepted by Evan

## Context

Rachel signed in as the second parent and saw Evan's name, phone number and
picture. A student's page also asked for a name and grade that Kids and
schools already had, and changing one did not change the other.

## Decision

* The second parent has a name, a phone number and email choices of their own,
  in `partners`. `sbs_me_as()` gives the account as whoever is signed in sees
  it. The address, kids, schools, house info, students and bookings are the
  family's.
* Both parents' numbers are shown once a booking is accepted.
* Which emails go to whom is worked out when they are sent, through
  `sbs_also()`, since two parents may choose differently.
* The picture's address differs by who is signed in. A browser keeps a
  picture for a day, and one that two parents use showed the first one's.
* A request goes out under the name of the parent who sent it (ADR 51).
* A student who babysits is one of the kids: `sitters.kid_id`. The name and
  grade come from the kid and change with them. The school is shown to the
  family under My students, and to nobody else there.
* A kid with a page cannot be removed or put below 6th grade before the page is
  removed.
* Grades go up on July 1 for everyone. Nearly every school in the country has
  finished by then and none has begun, so no school's own dates are needed.

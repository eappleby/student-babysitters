# 5. The search comes first, and the price depends on the kids

Date: 2026-12-24. Decided by Evan. On 2026-12-25 ADR 7 replaced the Area,
Time and Drawings parts below, and the first two notes under What was left
simple.

## Decision

The first page a parent sees is a search, as on Airbnb: ZIP code, date,
from, to, and number of kids. The answer is a grid of tiles, one per sitter
who fits, each with the total price for that search.

* **Price.** A sitter has a rate for one kid and an amount each additional
  kid adds. The total is that hourly price times the hours. A request keeps
  the rate it was sent at.
* **Area.** A sitter lists the ZIP codes they sit in, their own by default.
  A search finds sitters who list that ZIP code, then those who list one
  with the same first three digits.
* **Time.** A sitter says when they are usually free: after school, weekday
  evenings, weekend days, weekend evenings, school breaks. A search on a
  date keeps the sitters free in that part of the week and drops any with
  an accepted request that overlaps.
* **Tiles** show a drawing, first name, grade, the kind, what they help
  with, sits and families, who would hire again, recommendations, and the
  price. Not the parent's name or the family's schools.
* **Kinds.** On their own, with an adult of the house at home, or the
  sitter's parent comes along.
* **Drawings, not photos.** The parent picks a drawing of what the student
  likes doing with kids. It is more to look at than an initial, it says
  something true, and no picture of a minor is stored.

## What was left simple

* Three matching digits is a rough idea of near. It is right for a city
  and too wide in the country. A table of ZIP code locations would fix it.
* Availability is by part of the week, not a calendar. The sitter's parent
  still answers every request.
* The search is not open to signed out visitors, because sitters are never
  shown to someone who has not been invited.

# 27. How two families are connected

Date: 2026-12-26

Status: accepted by Evan

## Decision

* Find a sitter is grouped by how the families are connected, closest first:
  families you know, friends of families you know, the same grade at the same
  school, the same school, others nearby. The heading says it, so a tile
  holds only a name, a grade, the parents and a price. No numbers such as
  1st or 2nd, which would read as a ranking of the students.
* A connection belongs to the parents, never the student. It means know, not
  recommend. Nobody is shown a count of who knows them.
* `sbs_tie()` starts from who the reader said they know, so nobody can put
  themselves in it. Only a connection both sides made counts for a friend of
  a friend (`sbs_circle()`).
* It works both ways. A request tells the sitter's parent how the two are
  connected, whether the one asking says they know them, or that there is no
  connection yet.
* Grades are kept as the year a class finishes, so they move up by
  themselves. They are what a parent typed. The page says "They say" on a
  request and never calls it verified.
* Hiding your grades hides everyone else's from you. New grades are limited to
  10 in 30 days, so nobody can go through a school grade by grade.
* Being let in by the admin is not knowing the admin
  (`invitations.by_admin`).

## Not done

* A list of families looking to hire. It would say who has young kids and
  needs help at home.

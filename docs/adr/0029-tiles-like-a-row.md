# 29. A tile with everything beside the avatar

Date: 2026-12-27

Status: accepted by Evan. Replaces the meter and the grade wording of ADR 27
and ADR 28.

## Decision

* The avatar is on the left. Beside it, in one column: the name, a check when
  the member knows the family, and the grade; the kind of sitter and the
  number of sits; the price; and one line on how the families are connected.
* That line fits on one line. A handshake and Priya and 4 others know them, or
  a school and Sibling in your kid's grade, or Family at Cedar Hill Middle. A
  tile is about the sitter, so it says sibling. Where a parent is named it
  says They also have a 7th grader at that school.
  With none of these it is left out. The order is still closest first.
* There is no search by a parent's name. Nobody looks up someone they do not
  know has an older kid. This takes back that part of ADR 26.
* The count is of friends in common only, never of everyone who knows someone.
* The price is per hour, or the total once the search has both times. The hours
  free, quotes and descriptions are on the sitter's page.
* A same grade is still only what the two parents typed.

# 26. Kids saved once, and parents found by name

Date: 2026-12-26

Status: accepted by Evan

## Decision

* Parents recognize parents, not other people's children. A sitter's tile
  names the parents and any school in common, and Find a sitter searches by
  a parent's name. The second parent on an account counts too, once they
  have agreed to join.
* A last name stays held back (ADR 22). `sbs_is_named()` matches a last name
  typed whole or as the initial already shown, never one half typed, and the
  answer still shows an initial. A name search finds only pages the member
  could see anyway, and counts toward the same daily limit.
* A family saves its kids with a first name and the month and year each was
  born, so ages never have to be typed again. The ones who usually need a
  sitter are chosen to begin with.
* A sitter's parent sees a count by age when asked, and the names and ages
  once they accept. Nobody is shown when a child was born.
* The admin approves the families waiting at a school together.

## Not done

* A countdown on the waitlist page, such as 6 of 10 families.

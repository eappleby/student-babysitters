# 33. Schools belong to kids

Date: 2026-12-27

Status: proposed, for Evan to look at

## Context

Schools and grades were on Profile and kids' names were on House info, so the
same family was described twice. A school that was removed could not be added
again without a ZIP code, and a kid who was held back had no clear place to say
so.

## Decision

* Settings has three tabs: Profile, Kids and schools, House info.
* A kid has a first name, birth month, school, grade and whether they usually
  need a sitter. The family's schools and grades come from its kids.
* The year a class finishes is stored, so grades go up every summer. Once a new
  school year begins, Find a sitter and the kids page ask whether they are
  still right. A kid who was held back is a changed grade.
* When a kid moves to another school, the old one stays under Other schools.
  Families there may still know them. Others can be added by hand.
* A member can have 8 schools, and add 3 new ones in a month after the first
  day. One removed by mistake can be put back.
* Schools given when joining, and all those from before this, are under Other
  schools until a kid is added there.

# 57. A parent's name and a student who babysits, kept apart

Date: 2026-12-28

Status: accepted by Evan. Changes what a short page says in ADR 55, how an
asker sees the parent in ADR 56, and who is listed in ADR 40.

## Context

A new member was asked which parents they know from a list of first names and
last initials, many with only Near you beside them. Nobody can be recognized
from that. Whole names were held back because a short page said Dana R.'s 10th
grader, and Dana Rivera on the list would have told anyone whose student it is.

## Decision

* A short page names no parent. It says 10th grader, and nothing on it depends
  on what the reader has said about a parent (`sbs_brief()`).
* A family with no connection can still ask and write from it. Until the parent
  replies or accepts, they are the 10th grader's parent everywhere, in a
  conversation of its own (`sbs_hidden()`, `sbs_other()`).
* Parents a member may know are listed by whole name, to new members too. They
  are at the member's schools or groups, or known to a parent the member knows
  (`sbs_common()`, where each of the three says so both ways). Living near is
  no longer a reason.
* A parent can be found by first and last name (`sbs_find_parent()`), with the
  connection if there is one. Part of a name finds nobody.
* Anyone else is invited by email, on the same page.
* A parent who shows only a last initial is listed with it, and is not found by
  a search.
* A page of a parent shows a student only to someone who sees the whole page of
  that student, and says nothing when there is none to see.
* A new account can have 5 schools and groups. The admin gets an email at the
  fourth. It can search 20 times a day. Anyone can block 5 parents a day with
  whom there is nothing between, and any number of others.

## Consequences

* Anyone who says they are at a school sees the names of the parents there, and
  not who has a student who babysits.
* Where few parents at a school have a kid in some grade, a short page and the
  list together may still suggest whose student it is.
* A family cannot tell from a short page whether they know the parent. It leads
  to the parents they may know.

# 31. No contacts, and a shorter menu

Date: 2026-12-27

Status: accepted by Evan. Replaces the contacts part of ADR 3 and wherever
else it is named.

## Decision

* Nobody is asked for their contacts, from Google, a phone or a file. I know
  them does that job, and asking for an address book is alarming on a site
  about kids. Google's scripts leave the Content Security Policy with it.
* The menu has My sitters, My students, Parents you know, Settings, and Admin
  for the admin. Each name says which people it is about. My sitters and
  Settings open to tabs, which are links, so every page keeps its address.
  They are listed in `SECTIONS`.
* Parents you know is one page at `/parents`: who says they know the member,
  everyone the member knows and who invited whom, parents in the same grades
  who may be known, and invitations. The old addresses lead there.
* I know them looks like Save: a button whose icon fills in and whose words
  stay. The check is green and the heart is red, so the two are not confused.

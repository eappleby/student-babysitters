# 31. No contacts, and a shorter menu

Date: 2026-12-27

Status: accepted by Evan. Replaces the contacts part of ADR 3 and wherever
else it is named.

## Decision

* Nobody is asked for their contacts, from Google, a phone or a file. I know
  them does that job, and asking for an address book is alarming on a site
  about kids. Google's scripts leave the Content Security Policy with it.
* The menu has My students, Parents you know, Settings, and Admin for the
  admin. On a phone it has Saved sitters too, which is the heart at the top
  elsewhere. Parents you know and Settings open to tabs, which are links, so
  every page keeps its address. They are listed in `SECTIONS`.
* Parents you know has three tabs: You know, with who says they know the
  member and who invited whom; Same grades, for parents who may be known; and
  Invitations. The old addresses lead there.
* The button for it looks like Save: its icon fills in, and Know them? becomes I
  know them the way Save becomes Saved. The check is green and the heart is red,
  so the two are not confused.

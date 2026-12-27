# 31. No contacts, and a shorter menu

Date: 2026-12-27

Status: accepted by Evan. Replaces the contacts part of ADR 3 and wherever
else it is named.

## Decision

* Nobody is asked for their contacts, from Google, a phone or a file. I know
  them does that job, and asking for an address book is alarming on a site
  about kids. Google's scripts leave the Content Security Policy with it.
* The menu has My family, Saved and hired, People, Settings, and Admin for the
  admin. Saved and hired, People and Settings each open to tabs, which are
  links, so every page keeps its address. They are listed in `SECTIONS`.
* Who you know lists everyone the member said they know, so any of them can be
  taken back.

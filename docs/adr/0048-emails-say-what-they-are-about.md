# 48. Emails say what they are about

Date: 2026-12-27

Status: accepted by Evan

## Context

Evan went through every email. Some told the reader too little to act on, and
one came after every booking.

## Decision

* How it went is asked once for each sitter a family hires, after the first
  booking. Yes and No in the email open the booking with that answer picked.
  Nothing is saved until the parent saves it, because mail scanners open
  links. Someone who says yes is then asked for a referral, which is what
  other parents read.
* A referral request says why it came, since it may reach someone who has
  never heard of the site.
* The emails to the admin about a new school and a report name and link who
  sent it and who it is about. A school has its town, ZIP code and a map
  search, because no street is asked for.
* A report about a booking says when it is, who hired whom and how it stands,
  in the email and under Admin. Never the address, and never what the parent
  wrote, which is read on the site. The admin cannot open the booking itself.

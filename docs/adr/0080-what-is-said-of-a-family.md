# 80. What a sitter's parent is told of a family that asks

Date: 2026-12-31

Status: accepted by Evan's request.

## Context

A parent answering a request saw how many bookings a family had, and only for a family they did not know. Evan wants
them to know more, and asked about ratings, also on several things. Families have few bookings and are neighbors, so a
score would say little, hurt the unlucky ones and invite payback. ADR 4 has no ratings of students either.

## Decision

* One line for every request: 5 bookings with 3 sitters, 0 canceled. Bookings beside sitters tells ten with one sitter
  from one with one sitter. A family with neither says New here.
* After a booking the sitter's parent is asked on the booking whether the student would babysit for them again.
  `requests.sit_again` keeps it. Only that family sees it, as only the sitter's parent sees
  whether they would hire again.
* For a month either parent can write how it went. It is a message to the other parent, so they can answer (ADR 61). One
  email after the first booking asks both, and says only the other family sees what they write.
* A line for other parents, that sitters would babysit for them again, was built and taken out the same day.
* Left out: stars, several factors, home on time and paid as agreed. Something serious is reported.

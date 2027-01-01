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
* After a booking the sitter's parent is asked whether the student would babysit for them again, on the booking and once
  by email, the first time. `requests.sit_again` keeps it. The family is never told.
* Others see Sitters would babysit for them again, once at least two sitters' parents say yes and more than say no. The
  last answer of each counts. It has no number, since 3 beside 5 bookings reads as 2 who would not.
* Left out: stars, several factors, home on time and paid as agreed. Something serious is reported.

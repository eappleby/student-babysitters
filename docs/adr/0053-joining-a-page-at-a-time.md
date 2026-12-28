# 53. Joining a page at a time, and groups beside schools

Date: 2026-12-27

Status: accepted by Evan

## Context

Join asked for a ZIP code and a school that the profile asked for again. The
profile said "Add your student" and asked about the parent. A kid was added in
a pop-up there and in another on the student's page, and it was not clear
whether either was about the babysitter.

## Decision

* Join asks what brings someone and their email, nothing else.
* Three steps follow, in the frame a student's page has: About you, Kids, and
  Schools and groups. Then a student's parent makes the babysitter's page, and
  anyone else sees the parents they may know.
* Kids is for all of the family's kids, whether or not they babysit. The
  babysitter is then chosen from among them.
* A kid is added in a form on the page, never a pop-up, and one at a time.
  Continue keeps the one still open.
* Someone who came by a student's link, or to write a referral, has only About
  you, and goes on to what they came for.
* A place of worship, a sports league or another group is a row in `schools`
  with a `kind`. It is approved by the admin and counts toward who may know
  whom, like a school. A kid's school can only be a school.
* A group is shown only to parents who are in it too, even when two families
  know each other. What someone's religion is should not be read off a page.

## Consequences

* `join_requests` holds an email and a role. `/auth/schools` is gone, so
  nobody signed out can ask for schools.
* "Parents at our schools or groups" takes in groups, so saying one is in a
  group can show a student's page, the same as saying one is at a school. The
  limits on adding them are the same.

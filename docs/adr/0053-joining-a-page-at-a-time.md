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
* The steps that follow are one list: About you, Kids, and Schools and groups,
  then those of the page of a kid who babysits. Each has a Back button, and
  nothing in them leads out of signing up. With no kid who babysits, the list
  ends at three, and a new member sees the parents they may know.
* Kids is for all of the family's kids. Each one needs a babysitter, babysits,
  or neither. Babysits is offered from 6th to 12th grade, and says so.
* Each kid who babysits is a step by name, with their page's steps under it, so
  a second one is seen coming. Their pages stay drafts, open to change, until
  the last is done, and one button publishes them all.
* What a parent is to one student is filled in for the next.
* Saying that a kid does not babysit after all, or removing them, takes away a
  page that was never published. A published one is removed under My students.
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

# 76. Invitation only, with a waitlist

Date: 2026-12-29

Status: accepted by Evan. ADR 78 asks for a ZIP code and what someone wants, in place of a school. Changes who may join in ADR 53 and 55. What a family sees of another stays as in ADR 55 to 57.

## Context

Anyone could join. Evan wants to start small and choose who comes in, without
people filling in a profile and only then hearing that they need an invitation.

## Decision

* Whether someone can join is settled on the first screen. Nobody is asked for
  an address or kids until they are in, and nobody is told to find an
  invitation.
* There are four ways in. A member invites them. They open a student's link.
  They open a school's link, `/join/<token>`. Or they ask to join, with a name, an
  email and a school, and an admin lets them in.
* A school or group has one link, made in Admin under Schools. Whoever joins by it has that
  school in their profile. A new one ends the old. It lets in 300 people a day at most.
* The waitlist is in Admin, with how many wait on its picture at the top. An
  admin approves one, or everyone the search leaves, so a whole school at once.
  Each gets an email, and has 14 days to sign in. After that they go to the
  end of the list and can be let in again.
* The page after asking is the same for everyone. Someone who may sign in
  already is sent a link to and is not listed. The first name and school written for an address stay,
  since anyone may type anyone's.
* The name they gave starts their profile, and the school they wrote is offered
  first when they add their kids.
* `join_requests` holds the waiting and the approved. The waiting are deleted
  after 180 days, and an address from a school's link after 14 if it does not sign in.
* Accounts made before this stay as they were, and so does anyone who joined that
  week and had not signed in.

## Consequences

* Being let in is no word on who someone is. They are new here until a family
  that is not says it knows them.
* The admin has to read the list. The daily summary says how many wait.
* The school is what they wrote, so one school may be spelled several ways.
* Opening the site to anyone again means `sbs_join()` setting `approved_at`.

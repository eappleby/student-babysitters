# 55. No waitlist

Date: 2026-12-27

Status: accepted by Evan. Who sees the whole page and who may ask are changed by ADR 56. Takes the place of approval in ADR 14, 16 and 54, and of pending schools in ADR 17.

## Context

A family did everything asked of it and then waited for someone to let it in.
The first families at a school had nobody to do that. A school someone added
waited for the admin too.

## Decision

* Everyone is in once they sign up. Nobody approves anyone.
* A student's whole page is for families their parent has said they know, has
  invited, or has had a booking with, and for whoever has the student's link,
  was asked for a referral or has a request open (`sbs_sees()`).
* Any other family the parent lets see it (`visible_to`) gets a limited tile
  and page (`sbs_lists()`, `sbs_brief()`): grade, kind of sitter, price, ages,
  training, number of bookings, about how far, and the parent as Dana R. Not
  the student's name, school or schedule, or what the parent wrote.
* Know them? asks. The other family gets one email. When they say it too, the
  page opens. Saying one knows a family opens one's own pages and nobody
  else's.
* Being invited is not knowing the inviter. An inviter is listed among those
  who say they know the member, to be answered like anyone.
* `accounts.newcomer` is on until a family that is not one says it knows them.
  A newcomer sees parents by first name and last initial, and can invite 10
  people a day, not 100. Two new accounts cannot vouch for each other.
* A newcomer who came by a student's link still has to be known before their
  request is accepted. Confirming them is saying one knows them.
* A school or group counts at once. The admin gets an email, and corrects,
  merges or removes it after.

## Consequences

* Anyone who signs up can learn that a parent, by first name and last initial,
  has a student in some grade about so many miles away. A parent who does not
  want that chooses Only families we know.
* Being at the same school opens nothing by itself, since anyone can say so.

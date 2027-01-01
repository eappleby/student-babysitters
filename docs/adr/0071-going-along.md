# 71. Going along

Date: 2026-12-28

Status: accepted by Evan's request. Changes ADR 65. ADR 79 asks about a family they know too.

## Context

A parent always came along to a family they did not know, and was not asked or
told until a request came. Evan wants them to confirm it for each booking.

## Decision

* Before accepting a request from a family they do not know, the sitter's parent
  chooses: they go along, or the student can go without them. Neither is chosen for
  them, and `sbs_decide_request()` refuses without an answer.
* It is asked after Accept, in a dialog whose two buttons are the answers, so that the request itself is one decision.
* It is one question with two answers, not one box to tick, so that the other parent
  can be told which. The booking and the email that it is accepted say it.
* It is not asked about a Student + Parent sitter, whose parent always comes, or once
  the sitter's parent has said they know the family.
* Before it is accepted, a student's page and the request say the parent may come
  along.

# 24. House info

Date: 2026-12-26

Status: accepted by Evan's request. A booking has no note since ADR 61.

## Decision

* One page, House info, holds what any sitter needs: kids' names, emergency
  contacts, wifi, allergies, bedtime and anything else. A booking adds its
  address and a note.
* It is kept once, on the account, and read from there with each booking.
  A copy with each booking went stale when the wifi changed, and left
  allergies on requests until they were cleaned up.
* The sitter's parent sees it from accepting until the day after the sit,
  and no email carries it. Share gives them the text to send the student,
  who has no account.

## Consequences

* What was shared or written down stays with whoever has it. A guest wifi
  network is the safer one to give.

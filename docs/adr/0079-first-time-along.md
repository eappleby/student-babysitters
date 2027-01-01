# 79. Asked about going along the first time, whoever it is

Date: 2026-12-31

Status: accepted by Evan's request. Changes ADR 71.

## Context

A sitter's parent was asked whether they go along only for a family they did not
know. Evan wants them asked the first time any family books, in words that fit.

## Decision

* The first booking of a student by a family is asked about, in the same dialog with the same two buttons. First means
  none was accepted before, so one that was canceled does not count.
* The words differ. For a family they do not know it is recommended. For one they know it is up to them.
* `requests.said_along` is whether they answered. The booking, the email and Admin say who comes only when they did.
* `sbs_decide_request()` still refuses without an answer only for a family they do not know. For one they know the
  page asks, and a yes without an answer is taken as one nobody was asked about.
* A family they do not know is asked about every time, as before. A Student + Parent sitter is never asked about.

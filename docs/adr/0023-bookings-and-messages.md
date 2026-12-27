# 23. Bookings and messages apart

Date: 2026-12-26

Status: accepted by Evan's request

## Context

A request and its conversation shared one page, opened from the Messages
icon, with Accept and Decline over the messages. Evan could not tell what
accepting did, and expected Messages to be only messages.

## Decision

* **Bookings** holds sits: waiting, upcoming and past. "Requests" does not
  fit one that is booked or over. Each page says in its heading what it is,
  such as "Hannah would like Maya to babysit", asks "Can Maya babysit?" and
  shows every detail without tabs.
* **Messages** is one conversation for each family, not for each request.
* Each has its own icon and number. A request waiting for an answer counts
  until it is answered.
* The address of a sit still shows only once it is accepted.
* `/requests` leads to the new pages, for emails and calendars already out.

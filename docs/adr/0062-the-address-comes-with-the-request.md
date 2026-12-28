# 62. The address comes with the request

Date: 2026-12-28

Status: accepted by Evan's request

## Decision

* A booking's address is asked for when it is requested. The booking shows it and
  has no form to change it. `sbs_set_sit()` and its action are gone.

## Consequences

* A parent whose address was wrong says so in a message, or cancels and asks again.
* The town shown before accepting is always that of the address accepted.

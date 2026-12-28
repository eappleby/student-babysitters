# 52. Schools as you type

Date: 2026-12-27

Status: accepted by Evan. Join no longer asks for a school (ADR 53).

## Decision

* A school is typed, with the ones nearby offered under the field as soon as it
  is entered. A member's typing also finds any school on the site by name. On
  Join, where nobody is signed in, only the ones near the ZIP code are offered.
* School not listed asks for the city, state and ZIP code there on the page,
  and the school is added when the form is saved. There is no second pop-up.
* Where no school is listed, those are asked for from the start, with no empty
  list.
* A name typed and not chosen is not guessed at, unless it is exactly one of
  the ones listed.
* `schoolField()` in app.js is every one of them. `typeahead()` is the list
  under it, and under an address.

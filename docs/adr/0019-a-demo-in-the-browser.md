# 19. A demo in the browser

Date: 2026-12-26

Status: accepted

## Context

Someone who joins waits to be approved and sees no sitters until then.
Evan wants people to get a feel for the site before they sign up.

## Decision

* `/demo` runs the real pages. `demo.js` answers in place of the server,
  with made up families in a made up town.
* Nothing reaches the site or the database, and nothing is kept.
* A bar over every page says it is a demo.
* A made up parent accepts a request after five seconds, so the visitor
  sees the phone number and the calendar change.
* Actions that would reach a real person say they are not in the demo.

## Instead of

* A shared demo account on the live site: strangers would see what others
  typed, and made up sitters would sit in the real database.
* Screenshots or a second copy of the pages: they go stale.

## Consequences

`demo.js` repeats some of the server's rules in short form. A test compares
the shape of its answers with the real ones, so a change to one that misses
the other fails.

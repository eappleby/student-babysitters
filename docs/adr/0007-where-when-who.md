# 7. Where, when and who: an address, a distance and a calendar

Date: 2026-12-25. Asked for by Evan. Built the same day, so the parts marked
"to confirm" are still his to change.

This replaces the Area, Time and Drawings parts of ADR 5. The price, the
tiles and the three kinds of sitter stand.

## Decision

The search is three things, as on Airbnb: where, when and who.

* **Where** is a street address. A sitter's parent says how far from home
  the sitter goes, in miles, and may name ZIP codes the sitter goes to
  whatever the distance. A sitter can also go only to named ZIP codes.
  A search keeps the sitters whose area holds the address. Nothing a
  member receives says how far a sitter goes, which ZIP codes they named,
  or where they live. A sitter's page answers one question, whether they
  come to the address searched.
* **When** is a date, a start and an end. A sitter's parent sets the hours
  of a usual week, the longest one sit may run, and any single date that
  differs: not free, or other hours. The sitter's page shows this as a
  calendar with the days they are not free struck through. A search or a
  request fits when it lies inside that date's hours, is no longer than
  the longest sit, and does not cross a request already accepted.
* **Who** is a count of kids by age: babies, toddlers, preschoolers and
  school age. A sitter is kept when they watch that many and those ages.
* **Asking.** A request names a date, a start and an end that fit. The
  sitter's parent approves or declines, as before. A message with no date
  is still there for everything else.
* **Filters** come after the search: kind, grade, price, training, what
  they help with, school, who has sat before, families you know.
* **Avatars.** A sitter is shown by an animal on a plain color, both
  picked by their parent. The drawings of interests are gone. What a
  sitter helps with and their skills moved to the bottom of their page,
  because this is a babysitting site first.

## How an address becomes a point

The Pages Function sends the address to the Census Bureau's geocoder. It is
free, needs no key and covers the United States. It wants a street
address: a ZIP code alone finds nothing. The browser never calls it, so the
Content Security Policy is unchanged. The browser sends an address and
never a point: the function drops any `lat`, `lng` or `zip` in a request.

A member's home is kept as typed, for them alone, and as a point rounded
to three decimal places, about a block. The last other address they
searched is kept the same way so running a search again costs nothing.

## The risk this adds, and what holds it down

Someone could find roughly where a sitter lives by searching from one
address after another and watching when the sitter drops out. Against
that: an account may have 30 new addresses looked up a day, only members
can search and every member was invited by name, the home point is rounded,
and a sitter who goes only to named ZIP codes gives away nothing but those.
A parent who is uneasy can use ZIP codes alone.

## To confirm

* The Census geocoder, against a paid one (Google, Mapbox) that also takes
  a ZIP code alone, a place name, and addresses outside the United States.
* "Limited to certain streets" was asked for and is not built. ZIP codes
  and distance are. Streets would need each street's shape.
* Distance is a straight line, not a walk or a drive.
* Thirty lookups a day.
* Times are in half hours, from 6 AM to 11:30 PM, and a sit cannot run
  past midnight.

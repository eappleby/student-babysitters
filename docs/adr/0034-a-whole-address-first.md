# 34. A whole address first, and schools far away

Date: 2026-12-27

Status: accepted by Evan

## Context

A profile took a ZIP code alone, so a home could be a whole ZIP code off. The
school list needs to know where home is. It has only the schools within twenty
miles, so a school farther away looked as if it were not on the site.

## Decision

* A home is a street, an apartment or suite, a city, a state and a ZIP code.
  Choosing a suggestion fills them in. All but the apartment are needed.
* Someone who came only to write a referral does not have to give one.
* A street the maps do not know, such as a new building, is accepted and put in
  the middle of its ZIP code. Nobody is kept out by a map.
* The apartment is not sent to the map services. It is part of the address a
  sitter's parent gets once they accept.
* Kids are added after the address, and so are schools.
* Under the list, Farther away or not listed searches every school on the site
  by name, nearest first. Only when none is right does it ask where the school
  is, and then it is added as before.
* Joining still asks for a ZIP code alone.

# 36. Changes that are not saved

Date: 2026-12-27

Status: accepted by Evan

## Context

An address typed on Profile was lost when the page was left without Save.

## Decision

* Forms with a Save button (Profile, House info, a booking's details, a
  student's page, their usual week) say Unsaved changes beside it. Putting back
  what was there takes the note away.
* Leaving asks: Save, Don't save or Keep editing. Closing the tab gets the
  browser's own question.
* Nothing saves as it is typed. An address half typed would be looked up and
  kept, and a phone number half typed would be shown to another parent.
* Kids, schools and hearts still save at once, because each is one choice.

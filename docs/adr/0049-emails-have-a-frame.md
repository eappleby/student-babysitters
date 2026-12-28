# 49. Emails have a frame

Date: 2026-12-27

Status: accepted by Evan

## Context

An email was a few lines in the middle of an empty window, with nothing to
say whose it was. Evan sent emails from adidas and PayPal as examples of
better structure.

## Decision

* Every email is a white card on gray: the site's name on a teal band, a
  title, the body and a button, with the foot under the card. `page()` in
  `_mail.js` builds it.
* The title says what the subject says, so the body does not say it again.
* Dates, times and who is who are rows with a name on the left, as on a
  booking's page.
* It is made of tables with the style on each part, which is what mail apps
  read. There are no pictures, because many mail apps hide them until asked,
  so the two circles in the band are drawn.
* The plain text version comes from the same HTML, through `plainOf()`.

# 10. Words over pictures on a sitter's tile

Date: 2026-12-25. Proposed after Evan said the avatars took a large part of
the search and sitter pages and gave nothing back. He chose this.

## Decision

* **The avatar is a small mark** beside the name, 56px on a tile and 72px
  on the sitter's page. It still adds color and helps tell sitters apart.
* **A tile** is a card with the name and sits in bold, one line of facts,
  what another parent wrote with that parent's name, the hours free on the
  date searched, and the price. The quote is from a parent who hired the
  sitter when there is one, then the newest. With none, the tile shows the
  start of what the sitter's own parent wrote, with no quotation marks.
* **The hours** show only when a date was searched, and not when part of
  that date is already taken.
* **A sitter's page** opens with the name, the four numbers and the
  calendar. The wide band with the avatar is gone, and on a wide screen
  the request card starts level with the name.

This replaces the tile in ADR 8. The number of families moved off the tile
to keep the facts on one line.

## Not chosen

* Photos of the sitters. They are minors, and every member may see them.
* Numbers as the main thing on a tile. It makes new sitters look empty.

## Known gap

When part of a date is taken, the search still finds the sitter for the
rest of it, but their calendar strikes the whole date out, so it cannot be
requested from their page.

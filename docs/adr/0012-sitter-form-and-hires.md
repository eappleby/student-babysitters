# 12. The sitter form in steps, and a record of sitters hired

Date: 2026-12-25. Asked for by Evan.

## Decision

* **Adding a sitter** is nine short pages at `/family/new` and
  `/family/<id>/edit/<step>`: name, kind, kids, price, area, hours,
  training and help, about, who sees it. Choices that carry meaning are
  large buttons with a picture, a name and a sentence.
* **Skipping.** The first step saves a draft. Every step after it saves
  alone. Kind, kids and price are needed before going on, and the rest
  may be skipped. `sitters.steps` keeps the ones saved, so My
  family can offer Continue at the first one missing. A draft is seen by
  its own parent only, and needs a price to be published.
* **Changing a sitter** uses the same pages, opened at any step.
  `sbs_save_sitter()` leaves alone whatever a request does not mention.
* **The area** is a distance from home, on a slider that stops at eight
  distances, or a list of ZIP codes. Choosing one clears the other. The
  search still allows both at once, for the day that is wanted.
* **The parent's relationship** to the student is `sitters.parent_is`:
  mom, dad, parent, guardian, grandmother, grandfather, aunt or uncle. It
  is said wherever the parent is named beside the sitter.
* **Mother's Helper** is the name for a sitter with an adult at home.
* **Sitters hired**, at `/hired`, lists the sitters a member has hired or
  has coming up beside a calendar of every sit, or of one sitter's. Each
  day shows who sat. It reads accepted requests and stores nothing new.
* **Off the sitter's page:** who invited the parent, which is on the
  parent's own page, and "as told by" beside training.

## To know

* With "as told by" gone, nothing on the page says that training is the
  parent's own word and has not been checked.
* The quote on a tile is chosen by rule (ADR 10). A parent cannot pick it.

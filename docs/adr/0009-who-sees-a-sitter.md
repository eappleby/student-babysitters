# 9. A parent chooses who sees their sitter

Date: 2026-12-25. Asked for by Evan.

## Decision

Each sitter has `visible_to`, set by their parent in the sitter form:

* **Every member.** As before, and the default.
* **Parents at our schools, and parents we know.** A member with a kid at
  any school the sitter's family lists.
* **Only parents we know.**

Each choice takes in the ones after it, so there is one list to pick from
and no combinations to reason about.

"Know" is read from the sitter's parent's side: someone they invited,
someone who invited them, someone found in their own contacts, or a
family that has asked for the sitter and is waiting or was accepted,
which takes in everyone who has hired them. A member cannot let
themselves in by adding the parent to their own contacts.

It is one rule in one place, `sbs_sees()`, which every function that
touches a sitter already goes through: the search, the sitter's page,
saving, asking, messaging about the sitter, recommending, the count on a
member's page. To anyone outside the choice the sitter does not exist.
Only the parent is told the setting.

## To confirm

* The default is every member. For a site that lists minors, starting
  each new sitter at schools and known parents is the more careful
  choice, at the cost of fewer sitters showing while the site is small.
* There is no school district choice. The schools table has the district,
  so it is one more value if wanted.
* Narrowing the choice does not close conversations already open.

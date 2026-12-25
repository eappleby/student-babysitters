# 8. One menu at the top, a picture from Gravatar, saved sitters

Date: 2026-12-25. Asked for by Evan.

## Decision

* **The top** holds the name, a heart that opens Saved, a speech bubble
  that opens Messages with the number that are new, and the member's own
  picture, which opens a menu: Profile, My family, Invitations, Admin for
  the admin, Sign out. The bar along the bottom of a phone is gone. On a
  phone the heart moves into the menu.
* **The picture** is the member's Gravatar when they have one, and their
  initial when they do not. `GET /auth/avatar` fetches it, so the browser
  never calls Gravatar, the page never holds a hash of an email, and the
  Content Security Policy still takes images from this site alone. The
  function sends Gravatar a SHA-256 of the signed in member's own email
  and nothing else. Nobody is shown anyone else's picture.
* **People is no longer a page.** Invitations took its place: the form,
  how many invitations are left today, everyone the member invited and
  whether they joined, who invited the member, and the members they know.
  A new member lands there right after their profile.
* **Contacts** come from Google when `GOOGLE_CLIENT_ID` is set, from the
  phone's own contact picker where the browser has one (Chrome on
  Android), or from a contacts file, a vCard or a CSV, which every address
  book can export. The box for pasting addresses is gone. As before, only
  SHA-256 hashes of the addresses leave the browser.
* **Saved.** A heart on a tile and on a sitter's page keeps that sitter on
  the member's Saved page. Nobody else is told, the sitter's parent
  included.
* **Ages.** School age split in two: 5 to 7, and 8 and up.
* **A tile** is the name and the sits in bold, one line of facts with dots
  between them, and the price. The dots are Evan's ask, after Airbnb, and
  the one place the house rule against them does not apply.
* **From Wyndy,** which Evan sent as a second reference: the ages a sitter
  watches as colored tiles, training as tags, and the four numbers as soft
  tiles in place of a ruled box.

## To confirm

* Invitations left counts today's, out of 20. A fixed number for each
  member, as early Gmail had, would be a different rule.
* "Notifications" was read as the number on Messages. A bell with its own
  list, or push notifications, are not built.
* The picture is shown only to its owner. Showing parents' pictures to
  each other would mean handing each member a link that can be traced to
  an email address, unless the pictures are copied here first.

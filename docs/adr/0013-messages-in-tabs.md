# 13. Messages in tabs, and requests with kids by age and animals

Date: 2026-12-25. Asked for by Evan.

## Decision

* **Messages** has four tabs: Waiting, Upcoming, Chats and Past. It opens
  on the one with something new, else the first with anything in it. A
  member who hires and has sitters, or has several sitters, also gets a
  row to look at one at a time. Each line is the student's avatar and
  name, the date and the last message. No parent is named there, except in
  a chat that is about no sitter.
* **One request** shows the student, the date and the one thing to do now,
  then tabs: Messages, Details, and How it went once the day has come.
* **The past stays put.** A sit that is over cannot be canceled, and one
  never answered cannot be accepted. The page goes by the reader's clock.
  `sbs_over()` goes by Hawaii's, so it never refuses too early.
* **Kids** on a sitter's page are chosen by age, as in the search, and
  start from what was searched. Only the ages the sitter watches are
  offered. `requests.who` keeps the counts, in place of the typed ages.
* **A request** shows the date, time, kids, price and total first, then
  the message, whether an adult will be home, and the animals there:
  a yes or no that must be answered, then small, medium and large dogs,
  cats, others. `requests.pets` keeps them: `{}` is none, null not asked.
* **Kinds.** Sitting alone is not said on a tile or a sitter's page. The
  others are Mother's Helper and Student + Parent. Where a kind is chosen,
  in the form and the filters, sitting alone is called Babysitter.

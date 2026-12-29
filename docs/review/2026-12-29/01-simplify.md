# Simplify, round 1

Reviewed after ADR 74, by one separate reviewer: everything since the review
of 2026-12-26, with most effort on Admin. Two checks were added to
`repo.test.mjs`: an id in the stylesheet that no page has, which flagged the
code as it was in one place, and whatever cancels a booking keeps by whom.

| Finding | Where | Kind | Verdict | Ended |
| --- | --- | --- | --- | --- |
| opening a report marks both parents' answers read, though its first tab shows neither | `sbs_admin_report` | stale reader | real | fixed, with a test. A tab with an unread answer says New |
| the email about a parent who opened 200 pages leads to another parent, and says to suspend them | `sbs_look_mail` | silent default | real | fixed, with a test |
| a booking called off by a change that lapsed, or by a suspension, is put down to a parent | `sbs_lapse`, `sbs_admin_set_account` | wrong measure | real | fixed, with a test |
| a sitter's cancellations are counted by the latest news and not by who canceled | `sbs_called_off` | second copy | real | fixed, with a test |
| a parent just blocked or confirmed stays in the list beside them | `app.js` `bindBlock()`, `bindConfirm()` | stale reader | real | fixed |
| Admin asks for a whole list again at every line opened, and twice on arrival | `app.js` | wasted work | worth fixing | fixed, `adminList()` |
| New message downloads every parent, and past 2,000 cannot find one | `newMessageDialog()` | silent default | worth fixing | fixed, `sbs_admin_find()`, with a test |
| every open booking asks for the calendar it does not show | `bookingsPage()` | wasted work | worth fixing | fixed |
| `sbs_classmates` works out a list nobody reads, and sends its names | database, demo | no reader | worth fixing | fixed |
| Invitations pays for the list of who one knows | `sbs_people` | wasted work | worth fixing | fixed |
| the report email has its own rule for who may open a student's page | `sbs_report` | second copy | worth fixing | fixed: admin emails lead to Admin |
| a search works out who may see a student up to five times | `sbs_sitters` | wasted work | worth fixing | one taken out, the rest answered: small at this load |
| `sbs_knows()` is another name for `sbs_trusts()` | database | unclear name | worth fixing | the note is fixed, the name answered: replaced as functions are |
| answers no page reads: `quote`, `free`, `trusted`, `tapped`, `kids` and four in Admin | several functions | no reader | minor | fixed. `recs`, `since` and `skipped` answered: tests go by them |
| a hash of every member's email, for matching contacts, which are gone | `accounts.email_hash` | no reader | minor | fixed, dropped |
| making a new link or turning one off, which no page does | `sbs_sitter_link` | no reader | minor | fixed |
| a limit of 12 schools behind one of 8 | `sbs_add_school` | other | minor | fixed |
| two admin emails look up a setting that does not exist | `_mail.js` | silent default | minor | fixed: several schools goes by Unusual activity. An answer from a parent always goes out |
| the date dialog, messages by day, tools, facts and lists each written twice or more in `app.js` | `app.js` | second copy | minor | fixed. A time already gone is refused in Admin too |
| the admin table can do more than its one page asks | `app.js` | needless indirection | minor | one option taken out, the rest answered: it is small, and works |
| a default of 84 days beside a page's 90, dead styles, an unused key | several | no reader | minor | fixed |
| `requests.info` is emptied and never written | database | no reader | minor | answered: old bookings may still hold it until a week after |
| notes on tiles and tabs that are no longer true | `CLAUDE.md` | text | text | fixed in the text pass |

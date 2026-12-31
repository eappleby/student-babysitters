# 77. Help pages and a contact page

Date: 2026-12-30

Status: asked for by Evan, after the FAQ and contact pages of ForOurSchool.org.

## Context

Parents had five questions on the homepage and no way to ask another. Evan wanted
a search over common questions, and a contact page that looks for
an answer before it sends him a question.

## Decision

* `/help` is laid out as on ForOurSchool.org: a wide search over two cards with a photo, I need a babysitter
  and My student babysits, with the first questions of each. Joining, safety and accounts have no section, and are found by searching.
* The search answers when it is sent, not while someone types, so nobody is told there is no answer halfway through a question.
* Each side has a page and so does each question, `/help/how-do-i-cancel-a-booking`. The server writes the title, the description and
  the answer into the page, so a search engine does not have to run the script. An address with no question is a 404. `/sitemap.xml` lists them.
* Answers are for parents who do not use the site yet (2026-12-31). Each answers in its first sentence and then says how
  the site works around that, written as Evan writes. Under it are numbered steps to do it on the site, whose links open in the demo for a guest.
* An answer's page is laid out as Google's help is, in one column: the path to it, the answer, the steps, Back and Next through its side, and a row to contact us (2026-12-31). It lists no other questions. The contact page is in the same column.
* The homepage has no questions and no search of its own, since Help has both. It links to Help at the foot.
* The questions, answers and other words for them are in `public/help.js`.
* Matching is done in the browser: the words of what was typed against the words of each
  question, its other words and its answer. Rare words count for more, a typing mistake is forgiven, and a long
  text is taken a sentence at a time. Below a set score it says it found nothing. No service is sent what people type.
* `/contact` asks for a name, an email, what it is about and the question, with the Turnstile check. The first press
  lists up to five answers over the button, each a link, and the button then says Still need help? Send my question.
  With none found it sends at once. What was written stays when someone reads an answer and comes back (2026-12-31).
* A safety concern is sent at once, with a line to call 911 first if a child is in danger.
* A member is known by their account, and is not asked for a name or email.
* The question goes to the admins by email, and a reply goes to whoever asked. It is not kept in the database, so
  if the email does not leave, the page says so.

## Consequences

* An answer that no longer fits the site misleads people, so it changes with the site.
* There is no list of questions in Admin. The inbox is the list.

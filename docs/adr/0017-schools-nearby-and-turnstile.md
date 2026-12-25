# 17. Schools near the parent, and a check for bots

Date: 2026-12-25. Asked for by Evan.

## Decision

* **Welcome has two voices.** A family sees "Find a babysitter". A student's
  parent sees "Add your student" and goes on to that page. Someone invited,
  who has not said which they are, is asked first. Someone who opened a
  student's link is a family. Someone asked for a referral is neither.
* **Schools come after the address.** The list is the schools within twenty
  miles of the ZIP code, nearest first, because kids often go to school
  outside their own ZIP code or city. A school is placed at the middle of
  its ZIP code, from the table the site already has.
* **A school that is not listed is added on the spot.** It is the parent's
  at once, marked pending. Others do not see or pick it until the admin
  approves it, so nobody can put words in front of every parent. Someone
  who types the same name and city gets the same one. Declining removes it.
  This replaces school requests, whose table is gone.
* **Turnstile** guards Join and Log in, the only two forms that send an
  email or write a row for someone signed out. It is Cloudflare's, free,
  and shows itself only when it needs something. The token is made for one
  form and checked in the function. If Turnstile cannot be reached the form
  is refused. Typing the emailed code is not checked again.

## What follows

The list starts empty and grows as parents add schools. A directory of
every school, such as the one the National Center for Education Statistics
publishes, would fill it. Each member may add five schools a day.

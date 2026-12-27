# 46. Each member chooses their emails

Date: 2026-12-27

Status: accepted by Evan

## Context

One checkbox turned every email on or off, and the admin was written to each
time someone asked to join.

## Decision

* Settings has a Notifications page with each email a member can turn off.
  `accounts.mail_off` holds the ones they did, and `sbs_save_mail()` saves
  each as it is ticked.
* Always sent: sign-in codes, a date change to answer, a cancellation, and
  word that an account is approved.
* The admin is not written to about each person who asks to join. They are in
  the summaries: daily when there is anything new, weekly on Mondays, monthly
  on the first. Daily is on to begin with.
* The admin also chooses the emails about a school to approve, a reported
  concern and unusual activity.
* `sbs_digests()` sends each summary once, from `/tasks/daily`, and
  `admin_digests` holds when.

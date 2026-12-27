# 47. Every email can be stopped

Date: 2026-12-27

Status: accepted by Evan

## Context

Evan wants every email to have a link to unsubscribe or change settings, and
the site to meet the CAN-SPAM Act. Most emails are about a booking or an
account, which the act mostly leaves out. Invitations promote the site to
people with no account, so they are treated as commercial.

## Decision

* `letter()` puts a foot on every email: Email settings for members,
  Unsubscribe for everyone, the company and `MAIL_ADDRESS`.
* Unsubscribe works with no account and no sign-in, at `/unsubscribe/` and a
  key for that address. Opening the link changes nothing, because mail
  scanners open links. One button does, and so does a mail app's own, through
  the `List-Unsubscribe` headers.
* It stops everything but `ALWAYS` in `_mail.js`: sign-in codes, account
  approved, date changes to answer and cancellations.
* It is kept per address, so one of two parents can stop and the other not.
  An address that stopped is kept so that it stays stopped. The inviter is not
  told.
* An invitation, or a referral request to someone with no account, says that
  it is promotional and who asked for it. Neither goes out until
  `MAIL_ADDRESS` is set.
* Subjects and the sender's name say what the email is and who sent it.

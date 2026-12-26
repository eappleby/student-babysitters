# 18. Privacy policy and terms

Date: 2026-12-26

Status: accepted by Evan's request, the wording waiting on a lawyer

## Context

Evan asked for both, with On The Vine Media, LLC as the company, clear that
the site is for parents and other adults who are 18 or older. Google also
asks for a public privacy policy before it opens the contacts permission to
everyone.

## Decision

* Two plain HTML pages, `/privacy` and `/terms`, linked from a footer on
  every page. They need no script and no sign in.
* The policy says what the code does and nothing it does not. That includes
  the awkward parts: a shared link shows a first name before anyone signs
  in, deleting an account also takes its messages from the other parent's
  view, and nothing is deleted on a schedule.
* People agree by pressing Join, or the button on Welcome, under a line that
  says so. Everyone with a new account passes Welcome.

## Left for Evan and a lawyer

* New York law and courts in New York City were chosen because Evan is
  there. There is no arbitration clause and no class action waiver.
* The cap on liability is $100 or a year's fees.
* A ticked box, with the version and time kept, would be stronger proof of
  agreement than a line over a button. It needs a column on `accounts`.
* A parent often cannot sign away a child's own claims, so the terms do not
  take the place of insurance.

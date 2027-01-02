# 82. Continue with Google

Date: 2027-01-01

Status: accepted by Evan's request.

## Context

Signing in waits for an email. Many parents use Gmail, and Google can say at once that an address is theirs.

## Decision

* Log in, a student's link and a school's link have Continue with Google over the email form. Join the waitlist does not,
  since it asks for more than an email. The emailed link and code stay.
* Google only proves an address. `sbs_session()` decides what it opens, so the site is as invite only as before. Someone
  not invited is told so, which is safe here: they have proved the address is their own.
* The site's own functions talk to Google, with a code, PKCE, a state and a nonce. Supabase's Google login would show a
  supabase.co address on Google's screen, and let anyone become a Supabase user. No script of Google's runs on a page.
* Only the email address is asked for. Their name and picture are not.
* Google speaks for gmail.com and for its Workspaces. Another address, such as a Yahoo one a Google account was made with,
  may have changed hands since, so it is refused and its owner gets an email as before.
* The logo is Google's own file, from its branding page.

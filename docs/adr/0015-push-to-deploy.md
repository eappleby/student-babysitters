# 15. A push deploys, and one command does the rest

Date: 2026-12-25. Asked for by Evan, who wants to manage it from the
command line and may be logged in to other accounts on the same computer.

## Decision

* `.env` holds every key and setting, and `npm run live` does the rest:
  migrations, Supabase's settings, and the keys on Cloudflare.
* Access tokens in `.env` choose the accounts. They win over
  `supabase login` and `wrangler login`, so neither has to change.
* A push to `main` deploys the site. Pages connects to GitHub and GitLab
  only, so the repository moves from Bitbucket to GitHub. The first Pages
  project was made by uploading a folder and cannot be connected to Git, so
  a new one takes its place.
* The secret key is read from the project when it is needed. Both the newer
  `sb_secret_` keys and the older `service_role` key work.
* CloudMailin sends every sign-in email, or a Gmail account until it is
  set up. The earlier fallback to Supabase's
  own email is gone: since June 2026 a new free project cannot change that
  email, and the standard one carries no code and a link this site cannot use.

## What follows

Push a change to the database with `npm run live db` before pushing the
code that needs it. New keys take effect at the next deploy, which
`npm run live deploy` starts without a push.

# 1. Cloudflare Pages and Supabase

Date: 2026-12-24. Decided by Evan.

## Decision

A static site with no build step in `public/`, Cloudflare Pages Functions in
`functions/`, and Supabase for the database and the login. The same setup
as condoboard.

## Why

Evan already runs this stack, it costs nothing at this size, and there is
no server to keep patched.

## What follows

The site cannot be run locally without standing in for Supabase.
`tests/world.mjs` does that with PGlite, so `npm install` is all a local
run needs. Nothing has been tried against a live Supabase project yet.

# 3. Only adults have accounts, and schools filter without gating

ADR 16 changes how people join and drops the identity mark.

Date: 2026-12-24. Decided by Evan.

## Decision

Every account belongs to a parent. A student who babysits is a page kept
by their parent, who answers every request. Students never sign in and are
never messaged.

Joining takes an invitation from any member, or since ADR 14 a sitter's
link. Everyone who invited a person
before they joined is named on that person's page for good. The platform
admin needs no invitation.

A school is a label to filter by. Any member can ask any other member about
a sitter, whatever their schools. Anyone can ask for a school to be added,
and the admin approves it. Approving a request from someone signed out also
invites them.

Identity checks are optional and shown as a mark. There is no school
directory check, no PTA role, no yearly renewal of membership, and no
shared rate card. Each sitter's parent sets the rate.

## Why

With every conversation between two adults, a hard school boundary adds
little, and it would keep out the cousin or the neighbor at another school.
Names on invitations are what make people careful about whom they bring in.

## What follows

Trust rests on the invitation chain, on recommendations made under real
names, and on reports to the admin. See ADR 4.

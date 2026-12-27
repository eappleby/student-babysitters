# 42. The buttons over the results only narrow them

Date: 2026-12-27

Status: accepted by Evan

## Context

A Mother's Helper was left out of a search until a parent said they would be
home (ADR 38). A button that adds results is not what a button there does, and
most parents would never have seen a Mother's Helper.

## Decision

* Every sitter who fits is listed, Mother's Helpers too. Babysitter and
  Mother's Helper are buttons that narrow the list to one kind.
* Babysitter lists everyone who can come while the parents are out, so Student +
  Parent too. Student + Parent alone is under Kind in Filters.
* A parent says they will be home the whole time on the Mother's Helper's page,
  before a request. Nothing about it is asked in the search.
* No count is shown over the results. A screen reader still hears it.

# 69. All emails off, and who invited a parent

Date: 2026-12-28

Status: accepted by Evan's request

## Decision

* Unsubscribing from all emails leaves the Emails page as it is, with every
  switch off. It is still kept per address (ADR 47).
* Turn emails back on restores the choices made before. Turning on one switch
  instead gets that email alone (`sbs_save_mail()`).
* A parent's page no longer says who invited them. How the reader knows them, and
  what happened between the two, says more. The admin's list still has it.
* `sbs_member()` and `sbs_people()` no longer send it, and the privacy policy no
  longer lists it.

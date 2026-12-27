# 25. The town before accepting

Date: 2026-12-26

Status: accepted by Evan

## Decision

* The sitter's parent sees the town and ZIP code of a sit when they are
  asked. The street stays back until they accept. This changes the rule
  that no ZIP code is shown to another parent, for a sit's alone.
* The town is read from the address by the API, or looked up when the
  address does not say it, and never taken from the page. When nothing can
  tell, the page says the address shows once they accept.
* What is written with a request is a message like any other: it counts on
  Messages, and seeing the booking reads it.
* A booking at the top of a conversation says its price, kids and town.

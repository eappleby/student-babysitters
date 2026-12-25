# 11. ZIP codes, and suggestions while an address is typed

Date: 2026-12-25. Evan typed a ZIP code and then an address and was told
neither was found. He asked for addresses to fill in as they are typed,
and for the home address to be there already.

## What was wrong

* The Census geocoder finds nothing for a ZIP code alone, while the page
  said one would do.
* `npm run dev` knew only the ten sample addresses.
* A search opened without an address, such as from the logo, stayed empty.

## Decision

* **ZIP codes** come from a table in `functions/_zips.js`, the middle of
  each of 33,791 areas from the Census Bureau's 2025 gazetteer.
* **Suggestions** come from `POST /api/suggest`: Geoapify when
  `GEOAPIFY_KEY` is set, else Photon, komoot's free server over
  OpenStreetMap. The server asks, so the Content Security Policy is
  unchanged and the service is not told who is typing. It is sent the text
  and a point near the member, rounded to about half a mile, to put close
  addresses first. The page gets text and never a point.
* **An address the Census cannot place** is tried with the same service.
  One with no state goes there first, nearest to home, because the Census
  may choose a town of the same name in another state.
* **Home** is the address of any search that has none.
* 300 suggestion requests a day for each member.
* `npm run dev` looks up real addresses. `OFFLINE=1` keeps to the samples.

## Before launch

Get a free Geoapify key. As read on 2026-12-24 its free plan is 3,000
requests a day, allows commercial use and asks for the credit the list
shows. Photon promises nothing and may slow or refuse a busy site. The
Geoapify path follows its documentation and has not been run with a key.

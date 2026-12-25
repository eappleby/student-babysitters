// Student Babysitters. Turning a street address into a point.
//
// The Census Bureau's geocoder: free, no key, United States only, and it
// wants a street address, not a ZIP code alone. The address goes from here,
// not from the browser, so the page's Content Security Policy stays shut.
// See docs/adr/0007.

import { rpc } from "./_auth.js";

const CENSUS = "https://geocoding.geo.census.gov/geocoder/locations/onelineaddress";

/** { lat, lng, zip } for an address, null when it matches nothing, or { down: true } when the geocoder cannot be reached. */
export async function locate(address) {
  try {
    const resp = await fetch(CENSUS + "?benchmark=Public_AR_Current&format=json&address=" + encodeURIComponent(address),
      { signal: AbortSignal.timeout(8000) });
    if (!resp.ok) return { down: true };
    const data = await resp.json();
    const hit = data && data.result && data.result.addressMatches && data.result.addressMatches[0];
    if (!hit || !hit.coordinates) return null;
    const lat = Number(hit.coordinates.y);
    const lng = Number(hit.coordinates.x);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
    const zip = String((hit.addressComponents && hit.addressComponents.zip) || "");
    return { lat: lat.toFixed(5), lng: lng.toFixed(5), zip: /^\d{5}$/.test(zip) ? zip : "" };
  } catch (e) {
    return { down: true };
  }
}

/**
 * The point a search is from. The member's home and the last address they
 * searched are already known to the database. Anything else is looked up,
 * which the database counts, and then kept as their last address.
 * Gives { lat, lng, zip } or { reason }.
 */
export async function placeFor(env, me, where, keep = true) {
  const known = await rpc(env, "sbs_place", { p_me: me, p: { where } });
  if (known.error || !known.data) return { reason: "down" };
  if (!known.data.ok) return { reason: known.data.reason };
  if (!known.data.lookup) return { lat: known.data.lat, lng: known.data.lng, zip: known.data.zip };
  const found = await locate(where);
  if (!found) return { reason: "address" };
  if (found.down) return { reason: "geocoder" };
  if (keep) await rpc(env, "sbs_save_place", { p_me: me, p: { where, ...found } });
  return found;
}

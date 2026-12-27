// Student Babysitters. Addresses: finding the point one stands for, and
// suggesting the rest of one while it is typed.
//
// A ZIP code alone comes from the table in _zips.js. A street address goes
// to the Census Bureau's geocoder: free, no key, United States only. What
// it cannot place is tried with the suggestion service.
//
// Suggestions come from Geoapify when GEOAPIFY_KEY is set. Without it they
// come from Photon, komoot's free server over OpenStreetMap, which promises
// nothing and slows down whoever leans on it, so set the key before launch.
//
// All of it is asked from here, not from the browser, so the page's Content
// Security Policy stays shut and none of these services sees who is asking.
// See docs/adr/0007 and 0011.

import { rpc } from "./_auth.js";
import { ZIPS } from "./_zips.js";

const CENSUS = "https://geocoding.geo.census.gov/geocoder/locations/onelineaddress";
const GEOAPIFY = "https://api.geoapify.com/v1/geocode/autocomplete";
const PHOTON = "https://photon.komoot.io/api";
const BOROUGHS = ["Brooklyn", "Queens", "Manhattan", "The Bronx", "Bronx", "Staten Island"];
const STATES = Object.fromEntries(("Alabama AL,Alaska AK,Arizona AZ,Arkansas AR,California CA,Colorado CO,Connecticut CT,Delaware DE," +
  "District of Columbia DC,Florida FL,Georgia GA,Hawaii HI,Idaho ID,Illinois IL,Indiana IN,Iowa IA,Kansas KS,Kentucky KY,Louisiana LA," +
  "Maine ME,Maryland MD,Massachusetts MA,Michigan MI,Minnesota MN,Mississippi MS,Missouri MO,Montana MT,Nebraska NE,Nevada NV," +
  "New Hampshire NH,New Jersey NJ,New Mexico NM,New York NY,North Carolina NC,North Dakota ND,Ohio OH,Oklahoma OK,Oregon OR," +
  "Pennsylvania PA,Puerto Rico PR,Rhode Island RI,South Carolina SC,South Dakota SD,Tennessee TN,Texas TX,Utah UT,Vermont VT," +
  "Virginia VA,Washington WA,West Virginia WV,Wisconsin WI,Wyoming WY").split(",").map((s) => [s.slice(0, -3), s.slice(-2)]));

async function ask(url, ms) {
  try {
    // Free services turn away a caller that does not say who it is.
    const resp = await fetch(url, { signal: AbortSignal.timeout(ms), headers: { "User-Agent": "StudentBabysitters/1.0 (+https://studentbabysitters.com)", Accept: "application/json" } });
    if (resp.ok) return await resp.json();
    console.error(new URL(url).hostname + " answered " + resp.status);
    return null;
  } catch (e) {
    // The Pages log says which service failed and never what was typed.
    console.error(new URL(url).hostname + " did not answer: " + ((e && e.name) || "Error"));
    return null;
  }
}

/** The point for a ZIP code with no street: "11215" or "Brooklyn, NY 11215". Null for anything else. */
function byZip(address) {
  const m = address.match(/^[^\d]*\b(\d{5})(?:-\d{4})?$/);
  if (!m) return null;
  const at = ZIPS.indexOf("\n" + m[1] + " ");
  if (at < 0) return null;
  const [zip, lat, lng] = ZIPS.slice(at + 1, ZIPS.indexOf("\n", at + 1)).split(" ");
  return { lat, lng, zip };
}

/** The middle of a ZIP code: { lat, lng, zip }, or null when there is no such code. */
export const zipPoint = (zip) => (/^\d{5}$/.test(String(zip || "")) ? byZip(String(zip)) : null);

/**
 * Up to five addresses that begin the way text does: [{ text, lat, lng, zip }].
 * near is a point to prefer. Null when the service cannot be reached.
 */
async function candidates(env, text, near) {
  let found;
  if (env.GEOAPIFY_KEY) {
    const data = await ask(GEOAPIFY + "?format=json&limit=8&lang=en&filter=countrycode:us&text=" + encodeURIComponent(text) +
      (near ? "&bias=proximity:" + near.lng + "," + near.lat : "") + "&apiKey=" + encodeURIComponent(env.GEOAPIFY_KEY), 4000);
    if (!data || !Array.isArray(data.results)) return null;
    found = data.results.map((r) => ({ number: r.housenumber, street: r.street, city: r.city, parts: [r.district, r.suburb, r.city, r.county],
      state: r.state_code, zip: r.postcode, country: r.country_code, lat: r.lat, lng: r.lon }));
  } else {
    // The box is the United States, which Photon has no other way to ask for.
    const data = await ask(PHOTON + "?limit=15&lang=en&bbox=-179.2,17.6,-64.5,71.5&q=" + encodeURIComponent(text) +
      (near ? "&zoom=12&lat=" + near.lat + "&lon=" + near.lng : ""), 4000);
    if (!data || !Array.isArray(data.features)) return null;
    found = data.features.map((f) => {
      const p = f.properties || {};
      return { number: p.housenumber, street: p.street || (p.type === "street" ? p.name : ""), city: p.city, parts: [p.district, p.city, p.county],
        state: STATES[p.state], zip: p.postcode, country: p.countrycode, lat: f.geometry && f.geometry.coordinates[1], lng: f.geometry && f.geometry.coordinates[0] };
    });
  }
  const typed = (text.match(/^\s*(\d+[A-Za-z]?(?:-\d+)?)\s/) || [])[1];
  const out = new Map();
  for (const r of found) {
    // A street the service knows but whose houses it does not takes the number that was typed.
    const number = r.number || typed;
    const lat = Number(r.lat);
    const lng = Number(r.lng);
    if (!number || !r.street || !r.state || !/^us$/i.test(r.country || "") || !Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    if (typed && String(number).toLowerCase() !== typed.toLowerCase()) continue;
    // New York mail goes to the borough. Manhattan's goes to New York.
    const borough = /new york/i.test(r.city || "") || !r.city ? (r.parts || []).find((x) => BOROUGHS.includes(x)) : "";
    const city = !borough ? r.city : borough === "Manhattan" ? "New York" : borough.replace("The ", "");
    if (!city) continue;
    const zip = /^\d{5}/.test(r.zip || "") ? String(r.zip).slice(0, 5) : "";
    const says = number + " " + r.street + ", " + city + ", " + r.state + (zip ? " " + zip : "");
    if (!out.has(says)) out.set(says, { text: says, lat: lat.toFixed(5), lng: lng.toFixed(5), zip, town: city + ", " + r.state });
  }
  return [...out.values()].slice(0, 5);
}

/** Whether an address says which state it is in, by name, by its two letters or by a ZIP code. */
const hasState = (address) => /\b\d{5}(-\d{4})?$/.test(address) ||
  Object.entries(STATES).some(([name, code]) => new RegExp("[\\s,](" + name + "|" + code + ")\\.?$", "i").test(address.replace(/, *(USA?|United States)$/i, "")));

/** Brooklyn, NY from the Census Bureau's BROOKLYN and NY. */
const townOf = (c) => (c && c.city && c.state ? String(c.city).toLowerCase().replace(/\b[a-z]/g, (x) => x.toUpperCase()) + ", " + c.state : "");

/** { lat, lng, zip, town } for an address, null when it matches nothing, or { down: true } when nothing can be reached. */
export async function locate(env, address, near) {
  const zip = byZip(address);
  if (zip) return zip;
  // With no state the Census may pick a town of the same name far away, so
  // the nearest match to home is asked for first. The number has to be
  // there: a guess at a whole town is worse than asking again.
  const numbered = /^\s*\d+[A-Za-z]?(-\d+)?\s/.test(address);
  const nearest = async () => {
    const [first] = (numbered && await candidates(env, address, near)) || [];
    return first ? { lat: first.lat, lng: first.lng, zip: first.zip, town: first.town } : null;
  };
  const vague = !hasState(address);
  if (vague) {
    const found = await nearest();
    if (found) return found;
  }
  const data = await ask(CENSUS + "?benchmark=Public_AR_Current&format=json&address=" + encodeURIComponent(address), 8000);
  const hit = data && data.result && data.result.addressMatches && data.result.addressMatches[0];
  if (hit && hit.coordinates) {
    const lat = Number(hit.coordinates.y);
    const lng = Number(hit.coordinates.x);
    const code = String((hit.addressComponents && hit.addressComponents.zip) || "");
    if (Number.isFinite(lat) && Number.isFinite(lng)) return { lat: lat.toFixed(5), lng: lng.toFixed(5), zip: /^\d{5}$/.test(code) ? code : "", town: townOf(hit.addressComponents) };
  }
  return (!vague && await nearest()) || (data ? null : { down: true });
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
  const found = await locate(env, where, known.data.lat != null ? { lat: known.data.lat, lng: known.data.lng } : null);
  if (!found) return { reason: "address" };
  if (found.down) return { reason: "geocoder" };
  if (keep) await rpc(env, "sbs_save_place", { p_me: me, p: { where, lat: found.lat, lng: found.lng, zip: found.zip } });
  return found;
}

/**
 * A home from its parts: { home, lat, lng }, or { reason }. One the maps do
 * not know, such as a new building, is put in the middle of its ZIP code, so
 * nobody is kept out by it.
 */
export async function homeOf(env, me, parts) {
  const says = (k, max) => String(parts[k] || "").replace(/\s+/g, " ").trim().slice(0, max);
  const home = { street: says("street", 100), apt: says("apt", 20), city: says("city", 60), state: says("state", 2).toUpperCase(), zip: says("zip", 5) };
  if (!home.street || !home.city || !Object.values(STATES).includes(home.state) || !/^\d{5}$/.test(home.zip)) return { reason: "home" };
  const middle = zipPoint(home.zip);
  if (!middle) return { reason: "zip" };
  const place = await placeFor(env, me, home.street + ", " + home.city + ", " + home.state + " " + home.zip, false);
  if (place.reason && !["address", "geocoder"].includes(place.reason)) return place;
  const at = place.reason ? middle : place;
  return { home, lat: at.lat, lng: at.lng };
}

/**
 * The town and ZIP code of an address, such as Brooklyn, NY 11215, and
 * never any of its street. It is read from the address when that says so
 * plainly, and looked up when it does not. Empty when neither can tell.
 */
export async function areaOf(env, me, address) {
  const m = address.trim().replace(/, *(USA?|United States)$/i, "").match(/,\s*([^,\d]{2,40}?),?\s+([A-Za-z]{2})\.?,?\s*(\d{5})(?:-\d{4})?$/);
  if (m && Object.values(STATES).includes(m[2].toUpperCase())) return m[1].trim() + ", " + m[2].toUpperCase() + " " + m[3];
  const found = await placeFor(env, me, address, false);
  return [found.town, found.zip].filter(Boolean).join(" ").slice(0, 80);
}

/**
 * Suggestions for an address being typed, as text alone: a point is never
 * sent to a page. Nearest first, to the member's home or else to where
 * Cloudflare puts their connection. Never an error: typing goes on without.
 */
export async function suggest(env, request, me, text) {
  const none = { suggestions: [], from: "" };
  if (/^\d{5}$/.test(text)) return { suggestions: byZip(text) ? [text] : [], from: "" };
  if (text.length < 4) return none;
  const may = await rpc(env, "sbs_may_suggest", { p_me: me, p: {} });
  if (may.error || !may.data || !may.data.ok) return none;
  const cf = request.cf || {};
  const near = may.data.lat != null ? { lat: may.data.lat, lng: may.data.lng }
    : cf.latitude && cf.longitude ? { lat: Number(cf.latitude).toFixed(2), lng: Number(cf.longitude).toFixed(2) } : null;
  const list = await candidates(env, text, near);
  return { suggestions: (list || []).map((x) => x.text), from: env.GEOAPIFY_KEY ? "geoapify" : "osm" };
}

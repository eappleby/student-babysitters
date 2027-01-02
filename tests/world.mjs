// Student Babysitters. A whole site in one process, for the tests and for
// `npm run dev`: the real migrations in an in-memory Postgres (PGlite), the
// real Pages Functions, and stand-ins for the two outside services the
// functions call, Supabase (its Auth and its database API), CloudMailin, the
// Census Bureau's geocoder and Gravatar.
//
// Nothing here ships. It exists so the site can be run and tested with
// `npm install` alone: no Supabase project, no Docker, no wrangler.

import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import { PGlite } from "@electric-sql/pglite";

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SUPABASE = "http://supabase.test";
const SERVICE_KEY = "test-service-key";
export const ADMIN_EMAIL = "evan@example.com";

// The addresses the stand-in for the Census geocoder knows: how each starts, then latitude, longitude and ZIP code.
const PLACES = [
  ["412 7th st", 40.66721, -73.98052, "11215"], ["520 3rd st", 40.67118, -73.97771, "11215"], ["288 12th st", 40.6661, -73.98703, "11215"],
  ["95 union st", 40.68382, -74.00101, "11231"], ["601 8th ave", 40.66549, -73.97702, "11215"], ["140 henry st", 40.69751, -73.99254, "11201"],
  ["300 sterling pl", 40.67604, -73.96651, "11238"], ["30 clinton st", 40.69402, -73.99204, "11201"], ["1 main st, buffalo", 42.8779, -78.8767, "14203"],
  ["75 prospect park west", 40.66905, -73.97391, "11215"],
];

const sha256 = async (text) => Buffer.from(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))).toString("hex");
const b64url = (s) => Buffer.from(s).toString("base64url");
const random = (n) => [...crypto.getRandomValues(new Uint8Array(n))].map((b) => (b % 36).toString(36)).join("");

const NATIVE_FETCH = globalThis.fetch;
const SHORT = { st: "Street", ave: "Avenue", pl: "Place" };
/** Photon's answer for text that begins one of the addresses above. */
const photon = (text) => ({ type: "FeatureCollection", features: PLACES.filter(([starts, , , zip]) => zip.startsWith("112") && starts.startsWith(text.toLowerCase().split(",")[0]))
  .map(([starts, lat, lng, postcode]) => {
    const [housenumber, ...rest] = starts.split(" ");
    const street = rest.map((x) => SHORT[x] || x[0].toUpperCase() + x.slice(1)).join(" ");
    return { type: "Feature", geometry: { type: "Point", coordinates: [lng, lat] },
      properties: { type: "house", housenumber, street, district: "Brooklyn", city: "New York", state: "New York", postcode, countrycode: "US" } };
  }) });

/**
 * The way back from Google for whoever picks this address there. location is where the site sent the browser, and
 * claims is anything Google should say differently. The code holds it all, and the stand-in below reads it.
 */
export function backFromGoogle(location, email, claims = {}) {
  const q = new URL(location).searchParams;
  const says = { iss: "https://accounts.google.com", aud: q.get("client_id"), exp: Math.floor(Date.now() / 1000) + 3600, nonce: q.get("nonce"), email, email_verified: true, hd: "example.com", ...claims };
  const code = b64url(JSON.stringify({ says, challenge: q.get("code_challenge"), to: q.get("redirect_uri") }));
  return new URL(q.get("redirect_uri")).pathname + "?state=" + q.get("state") + "&code=" + code;
}

// The migrations and the sample families, applied once and copied for each world, which is most of what a test would wait for.
let prepared = null;
const open = [];
async function prepare() {
  const db = new PGlite();
  // Supabase's three roles, which the migrations grant to and revoke from.
  // Supabase also lets the first two at everything made in public unless a migration takes it back.
  await db.exec("create role anon; create role authenticated; create role service_role; alter default privileges in schema public grant all on tables to anon, authenticated, service_role; alter default privileges in schema public grant all on functions to anon, authenticated, service_role; alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;");
  const dir = path.join(ROOT, "supabase", "migrations");
  for (const f of readdirSync(dir).filter((x) => x.endsWith(".sql")).sort()) await db.exec(readFileSync(path.join(dir, f), "utf8"));
  await db.exec(readFileSync(path.join(ROOT, "tests", "seed.sql"), "utf8"));
  // The sample families are measured from their homes, so that the tests come out the same each time.
  await db.exec("update accounts set area_lat = lat, area_lng = lng");
  const copy = await db.dumpDataDir("none");
  await db.close();
  return copy;
}

/**
 * live sends address lookups and suggestions to the real services, and answers from PLACES only when those cannot be reached.
 * Most tests are about a last name that is held back, so the sample families show a last initial unless initials is false.
 */
export async function makeWorld({ origin = "http://localhost:8788", live = false, initials = true } = {}) {
  prepared ||= prepare();
  const db = await PGlite.create({ loadDataDir: await prepared });
  // Each holds its own memory, so the ones earlier tests are done with are closed.
  open.push(db);
  if (initials) await db.exec("update accounts set initial_only = true");
  if (open.length > 3) await open.shift().close();

  const users = new Set();      // emails Supabase Auth knows
  const otps = new Map();       // email -> { code, hash }
  const access = new Map();     // access token -> email
  const refreshTokens = new Map();
  const outbox = [];            // every email that left: sign-in codes and CloudMailin's
  const looked = [];            // every address sent to the geocoder
  const spent = new Set();      // every Turnstile token used
  const pictures = [];          // every hash Gravatar was asked for
  const signatures = new Map();

  const env = { SUPABASE_URL: SUPABASE, SUPABASE_SERVICE_ROLE_KEY: SERVICE_KEY, SUPERADMIN_EMAILS: ADMIN_EMAIL, MAIL_ADDRESS: "1 Main St, Brooklyn, NY 11215",
    CLOUDMAILIN_USERNAME: "test", CLOUDMAILIN_API_KEY: "test", FROM_EMAIL: "hello@example.com" };

  const reply = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
  const ids = new Map();
  const user = (email) => ({ id: ids.get(email) || ids.set(email, crypto.randomUUID()).get(email), email, email_confirmed_at: "2026-01-01T00:00:00Z" });

  function session(email, life = 3600) {
    const at = b64url('{"alg":"none"}') + "." + b64url(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + life, email, jti: random(12) })) + ".x";
    const rt = random(24);
    access.set(at, email);
    refreshTokens.set(rt, email);
    return { access_token: at, refresh_token: rt, user: user(email) };
  }

  async function database(fn, args) {
    if (!signatures.has(fn)) {
      const r = await db.query("select pg_get_function_arguments(p.oid) a from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = $1", [fn]);
      if (!r.rows.length) return reply({ message: "no such function" }, 404);
      signatures.set(fn, r.rows[0].a.replace(/ DEFAULT [^,]+/g, "").split(", ").filter(Boolean).map((x) => [x.slice(0, x.indexOf(" ")), x.slice(x.indexOf(" ") + 1)]));
    }
    const sig = signatures.get(fn);
    try {
      const r = await db.query("select public." + fn + "(" + sig.map(([n, t], i) => n + " => $" + (i + 1) + "::" + t).join(", ") + ") as r",
        sig.map(([n]) => (args[n] === undefined ? null : args[n])));
      return reply(r.rows[0].r);
    } catch (e) {
      return reply({ message: String(e.message || e) }, 400);
    }
  }

  // Stands in for fetch() inside the functions.
  async function outside(input, init = {}) {
    const url = new URL(typeof input === "string" ? input : input.url);
    const headers = new Headers(init.headers || {});
    if (url.hostname === "oauth2.googleapis.com") {
      const q = new URLSearchParams(init.body);
      const { says, challenge, to } = JSON.parse(Buffer.from(q.get("code"), "base64url").toString());
      const proved = Buffer.from(await sha256(q.get("code_verifier")), "hex").toString("base64url") === challenge;
      return proved && to === q.get("redirect_uri") && q.get("client_secret") === env.GOOGLE_CLIENT_SECRET ? reply({ id_token: "x." + b64url(JSON.stringify(says)) + ".x" }) : reply({ error: "invalid_grant" }, 400);
    }
    const body = init.body ? JSON.parse(init.body) : {};
    if (url.hostname === "api.cloudmailin.com") {
      const hash = (String(body.html).match(/token_hash=(\w+)/) || [])[1];
      const otp = hash && otps.get(body.to);
      outbox.push({ to: body.to, subject: body.subject, html: body.html, plain: body.plain, headers: body.headers, ...(otp ? { code: otp.code, link: origin + "/login?token_hash=" + hash } : {}) });
      return reply({ id: random(8) });
    }
    if (url.hostname === "challenges.cloudflare.com") {
      // A token here is the word person and the form it was made for, good once.
      const good = body.secret === env.TURNSTILE_SECRET_KEY && /^person-/.test(body.response) && !spent.has(body.response);
      spent.add(body.response);
      return reply({ success: good, action: String(body.response).split("-")[1], "error-codes": good ? [] : ["invalid-input-response"] });
    }
    if (url.hostname === "gravatar.com") {
      pictures.push(url.pathname.split("/").pop());
      // Only Evan has a picture.
      return url.pathname.includes(await sha256(ADMIN_EMAIL))
        ? new Response(Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgaGD4DwAChAGAZ0VrFwAAAABJRU5ErkJggg==", "base64"), { headers: { "Content-Type": "image/png" } })
        : new Response("", { status: 404, headers: { "Content-Type": "text/plain" } });
    }
    if (live && ["geocoding.geo.census.gov", "photon.komoot.io", "api.geoapify.com"].includes(url.hostname)) {
      const real = await NATIVE_FETCH(input, init).catch(() => null);
      if (real && real.ok) return real;
    }
    if (url.hostname === "photon.komoot.io") return reply(photon(url.searchParams.get("q")));
    if (url.hostname === "geocoding.geo.census.gov") {
      looked.push(url.searchParams.get("address"));
      const hit = PLACES.find(([starts]) => String(url.searchParams.get("address")).toLowerCase().startsWith(starts));
      return reply({ result: { addressMatches: hit ? [{ matchedAddress: hit[0].toUpperCase(), coordinates: { x: hit[2], y: hit[1] },
        addressComponents: { zip: hit[3] } }] : [] } });
    }
    if (url.origin !== SUPABASE) throw new Error("The functions reached for " + url.origin);
    if (headers.get("apikey") !== env.SUPABASE_SERVICE_ROLE_KEY) return reply({ message: "Invalid API key" }, 401);
    // The gateway turns a newer secret key into the service role, and refuses one sent as a token.
    const newer = env.SUPABASE_SERVICE_ROLE_KEY.startsWith("sb_");
    const sent = String(headers.get("Authorization") || "").replace(/^Bearer /, "");
    if (sent.startsWith("sb_")) return reply({ message: "Invalid JWT" }, 401);
    const bearer = sent || (newer ? SERVICE_KEY : "");
    const p = url.pathname;
    const rpc = p.match(/^\/rest\/v1\/rpc\/([a-z_]+)$/);
    if (rpc) return bearer === SERVICE_KEY || (!newer && bearer === env.SUPABASE_SERVICE_ROLE_KEY) ? database(rpc[1], body) : reply({ message: "permission denied" }, 403);
    if (p.startsWith("/auth/v1/admin/users/") && init.method === "DELETE") {
      for (const [email, id] of ids) if (id === p.split("/").pop()) { users.delete(email); ids.delete(email); }
      return reply({});
    }
    if (p === "/auth/v1/admin/users") { users.add(body.email); return reply(user(body.email)); }
    if (p === "/auth/v1/admin/generate_link") {
      const otp = { code: String(Math.floor(10000000 + Math.random() * 89999999)), hash: random(32) };
      otps.set(body.email, otp);
      return reply({ ...user(body.email), email_otp: otp.code, hashed_token: otp.hash, verification_type: "magiclink" });
    }
    if (p === "/auth/v1/verify") {
      for (const [email, otp] of otps) {
        if ((body.token_hash && body.token_hash === otp.hash) || (body.email === email && body.token === otp.code)) {
          otps.delete(email);
          return reply(session(email));
        }
      }
      return reply({ message: "Token has expired or is invalid" }, 403);
    }
    if (p === "/auth/v1/user") {
      const email = access.get(bearer);
      const exp = email ? JSON.parse(Buffer.from(bearer.split(".")[1], "base64url").toString()).exp : 0;
      return email && exp > Date.now() / 1000 ? reply(user(email)) : reply({ message: "invalid JWT" }, 401);
    }
    if (p === "/auth/v1/token") {
      const email = refreshTokens.get(body.refresh_token);
      if (!email) return reply({ message: "Invalid Refresh Token" }, 400);
      refreshTokens.delete(body.refresh_token);
      return reply(session(email));
    }
    if (p === "/auth/v1/logout") { access.delete(bearer); return reply({}); }
    return reply({ message: "not found" }, 404);
  }

  const mods = {
    auth: await import("../functions/auth/[[route]].js"),
    api: await import("../functions/api/[[route]].js"),
    tasks: await import("../functions/tasks/daily.js"),
    lapse: await import("../functions/tasks/lapse.js"),
    unsubscribe: await import("../functions/unsubscribe/[token].js"),
    help: await import("../functions/help/index.js"),
    question: await import("../functions/help/[id].js"),
    sitemap: await import("../functions/sitemap.xml.js"),
    middleware: await import("../functions/_middleware.js"),
    shared: await import("../functions/_auth.js"),
  };

  // The functions remember who is who for half a minute, which must not carry over from another world.
  mods.shared.forget();

  const out = {};
  /**
   * Runs one request through the middleware and the function for its path,
   * as Pages would. fallback answers anything that is not a function.
   */
  async function handle(request, fallback = async () => new Response("Not found", { status: 404 })) {
    const realFetch = globalThis.fetch;
    globalThis.fetch = (url, init) => { const status = out.trouble && out.trouble(String((url && url.url) || url)); return status ? Promise.resolve(new Response("{}", { status })) : outside(url, init); };
    try {
      const url = new URL(request.url);
      const seg = url.pathname.split("/").filter(Boolean);
      const waiting = [];
      const next = async () => {
        const mod = seg[0] === "auth" ? mods.auth : seg[0] === "api" ? mods.api : url.pathname === "/tasks/daily" ? mods.tasks : url.pathname === "/tasks/lapse" ? mods.lapse : seg[0] === "unsubscribe" ? mods.unsubscribe : seg[0] === "help" && seg.length < 3 ? (seg[1] ? mods.question : mods.help) : url.pathname === "/sitemap.xml" ? mods.sitemap : null;
        if (!mod || (seg.length < 2 && !["help", "sitemap.xml"].includes(seg[0]))) return fallback(request);
        return mod.onRequest({ request, env, params: { route: seg.slice(1), token: seg[1], id: seg[1] }, next: () => fallback(request), waitUntil: (p) => waiting.push(p) });
      };
      const resp = await mods.middleware.onRequest({ request, env, next });
      await Promise.all(waiting);
      return resp;
    } finally {
      globalThis.fetch = realFetch;
    }
  }

  /** A browser of one person: keeps their cookies between calls. */
  function browser() {
    const jar = new Map();
    async function send(method, pathname, body, headers = {}) {
      const h = new Headers({ Origin: origin, ...headers });
      if (jar.size) h.set("Cookie", [...jar].map(([k, v]) => k + "=" + v).join("; "));
      if (body !== undefined && !h.has("Content-Type")) h.set("Content-Type", "application/json");
      const resp = await handle(new Request(origin + pathname, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) }));
      for (const c of resp.headers.getSetCookie()) {
        const [pair] = c.split(";");
        const at = pair.indexOf("=");
        const value = pair.slice(at + 1);
        if (value && !/Max-Age=0/.test(c)) jar.set(pair.slice(0, at), value); else jar.delete(pair.slice(0, at));
      }
      const data = await resp.json().catch(() => null);
      return { status: resp.status, data, headers: resp.headers };
    }
    return {
      jar,
      get: (p) => send("GET", p),
      post: (p, body = {}, headers) => send("POST", p, body, headers),
      api: (action, body = {}) => send("POST", "/api/" + action, body),
      /** Signs in by email and code, the way a person does. */
      async signIn(email) {
        await send("POST", "/auth/start", { email });
        const otp = otps.get(email);
        if (!otp) return { status: 0, data: null };
        return send("POST", "/auth/verify", { email, code: otp.code });
      },
    };
  }

  /** Session cookies for an address without the email round trip, for the dev page. */
  function cookiesFor(email) {
    users.add(email);
    return mods.shared.sessionCookies(session(email));
  }

  const one = async (sql, params = []) => (await db.query(sql, params)).rows[0];

  // trouble answers an address with a status, for a test of what is said when a service fails.
  Object.assign(out, { trouble: null, outside, db, env, handle, browser, cookiesFor, users, outbox, otps, looked, pictures, one, origin, forget: mods.shared.forget });
  return out;
}

/** Makes these the schools a member is known at, one at a time, and gives the last answer. */
export async function setSchools(b, ids) {
  const has = (await b.get("/auth/me")).data.me.schools.map((x) => x.id);
  let last = { data: { ok: true } };
  for (const id of has) if (!ids.includes(id)) last = await b.api("save_school", { id, remove: true });
  for (const id of ids) if (!has.includes(id)) { last = await b.api("save_school", { id }); if (last.status !== 200) return last; }
  return last;
}

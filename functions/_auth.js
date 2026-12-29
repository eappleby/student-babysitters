// Student Babysitters. Who is asking.
//
// Supabase Auth proves an email with a link or code it sends there, and
// keeps the session. Its two tokens live in HttpOnly cookies set by /auth,
// so page scripts never see them:
//
//   sbs_at   the access token, good for about an hour
//   sbs_rt   the refresh token, swapped for a new pair when sbs_at runs out
//
// A Supabase login alone opens nothing. whoIs() turns the proved email into
// an account with sbs_session(), which refuses an address nobody invited
// and an account that is suspended. Every database call after that names
// the account as p_me, and the sbs_ functions decide what it may reach.
//
// Environment variables, set on the Pages project:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
//   SUPERADMIN_EMAILS   comma separated emails of the platform admin. They
//                       need no invitation and may open /admin.

const MONTH = 30 * 24 * 60 * 60;
const SEEN_TTL = 60 * 1000;
const KNOWN_TTL = 30 * 1000;
const seen = new Map();        // hash of access token -> { at, email }
const refreshing = new Map();  // refresh token -> promise of a session
const known = new Map();       // email -> { at, id }

const enc = new TextEncoder();
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes)))
  .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

export function base(env) { return String(env.SUPABASE_URL || "").replace(/\/+$/, ""); }

export function configured(env) { return !!(base(env) && env.SUPABASE_SERVICE_ROLE_KEY); }

export function readCookies(request) {
  const out = {};
  for (const part of String(request.headers.get("Cookie") || "").split(/;\s*/)) {
    const at = part.indexOf("=");
    if (at > 0) out[part.slice(0, at)] = part.slice(at + 1);
  }
  return out;
}

function cookie(name, value, maxAge) {
  return name + "=" + value + "; Path=/; Max-Age=" + maxAge + "; Secure; SameSite=Lax; HttpOnly";
}
export function sessionCookies(session) {
  return [cookie("sbs_at", session.access_token, MONTH), cookie("sbs_rt", session.refresh_token, MONTH)];
}
export function clearCookies() { return [cookie("sbs_at", "", 0), cookie("sbs_rt", "", 0)]; }

/**
 * The headers that name the caller. Supabase's newer secret keys, sb_secret_,
 * are not tokens and go in apikey alone. The older service_role key goes in both.
 */
function asWhom(key, token) {
  return token || !key.startsWith("sb_") ? { apikey: key, Authorization: "Bearer " + (token || key) } : { apikey: key };
}

/** A request to Supabase Auth. With a token it speaks for that user, without one for the service. */
export function authFetch(env, path, { method = "GET", body, token } = {}) {
  const key = env.SUPABASE_SERVICE_ROLE_KEY;
  const headers = asWhom(key, token);
  if (body !== undefined) headers["Content-Type"] = "application/json";
  return fetch(base(env) + "/auth/v1/" + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
}

async function sha(text) {
  return b64url(await crypto.subtle.digest("SHA-256", enc.encode(text)));
}

function expiry(token) {
  try {
    const part = String(token).split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return Number(JSON.parse(atob(part)).exp) || 0;
  } catch { return 0; }
}

function emailOf(user) {
  const email = String((user && user.email) || "").trim().toLowerCase();
  // An address nobody has proved is not a login.
  return email && (user.email_confirmed_at || user.confirmed_at) ? email : null;
}

/** Whether Supabase says a session is over. Anything else it answers is trouble of its own, and nobody is signed out for that. */
function ended(resp) {
  if ([400, 401, 403, 404].includes(resp.status)) return null;
  throw new Error("Supabase Auth answered " + resp.status);
}

async function emailForToken(env, token) {
  const key = await sha(token);
  const hit = seen.get(key);
  if (hit && Date.now() - hit.at < SEEN_TTL) return hit.email;
  const resp = await authFetch(env, "user", { token });
  if (!resp.ok) return ended(resp);
  const email = emailOf(await resp.json().catch(() => null));
  if (email) {
    if (seen.size > 5000) seen.clear();
    seen.set(key, { at: Date.now(), email });
  }
  return email;
}

function refresh(env, rt) {
  let p = refreshing.get(rt);
  if (!p) {
    // One swap per refresh token, however many requests arrive together.
    p = (async () => {
      const resp = await authFetch(env, "token?grant_type=refresh_token", { method: "POST", body: { refresh_token: rt } });
      if (!resp.ok) return ended(resp);
      const s = await resp.json().catch(() => null);
      return s && s.access_token && s.refresh_token && emailOf(s.user) ? s : null;
    })();
    refreshing.set(rt, p);
    const t = setTimeout(() => refreshing.delete(rt), 10 * 1000);
    if (t && t.unref) t.unref();
  }
  return p;
}

/**
 * Returns { email, setCookies }. email is null for nobody. setCookies holds
 * new cookies to send back when the session was refreshed, or the cookies
 * to clear when it has ended.
 */
export async function identify(request, env) {
  const c = readCookies(request);
  const at = c.sbs_at, rt = c.sbs_rt;
  if (at && expiry(at) > Date.now() / 1000 + 20) {
    const email = await emailForToken(env, at);
    if (email) return { email, setCookies: [] };
  }
  if (rt) {
    const s = await refresh(env, rt);
    if (s) return { email: emailOf(s.user), setCookies: sessionCookies(s) };
  }
  return { email: null, setCookies: at || rt ? clearCookies() : [] };
}

/** An access token that still works, to end the session with, or null. */
export async function liveToken(request, env) {
  const c = readCookies(request);
  if (c.sbs_at && expiry(c.sbs_at) > Date.now() / 1000 + 20) return c.sbs_at;
  const s = c.sbs_rt ? await refresh(env, c.sbs_rt).catch(() => null) : null;
  return s ? s.access_token : null;
}

export function forget() { seen.clear(); refreshing.clear(); known.clear(); }

export function superadmins(env) {
  return String(env.SUPERADMIN_EMAILS || "").toLowerCase().split(/[\s,;]+/).filter(Boolean);
}
export function isSuperadmin(env, email) {
  return !!email && superadmins(env).includes(String(email).toLowerCase());
}

/**
 * The account behind the request: { email, accountId, admin, me, setCookies }.
 * email is null when nobody is signed in, the address was never invited, or
 * the account is suspended, and reason says which. With fresh, the account
 * is read again and me is filled in. Otherwise the answer is kept for half
 * a minute, and the sbs_ functions still check the account on every call.
 */
export async function whoIs(request, env, fresh = false) {
  let id;
  try { id = await identify(request, env); } catch (e) {
    console.error("Nobody could be signed in: " + String((e && e.message) || e));
    return { email: null, reason: "down", setCookies: [] };
  }
  if (!id.email) return { email: null, reason: "signed_out", setCookies: id.setCookies };
  const admin = isSuperadmin(env, id.email);
  const hit = known.get(id.email);
  if (!fresh && hit && Date.now() - hit.at < KNOWN_TTL) return { email: id.email, accountId: hit.id, agreed: hit.agreed, second: hit.second, admin, setCookies: id.setCookies };
  const r = await rpc(env, "sbs_session", { p_email: id.email, p_admin: admin });
  if (r.error || !r.data) return { email: null, reason: "down", setCookies: id.setCookies };
  if (!r.data.ok) {
    known.delete(id.email);
    return { email: null, reason: r.data.reason, setCookies: clearCookies() };
  }
  if (known.size > 5000) known.clear();
  // Two parents may be parted at any moment, by a copy of this that others do not hear of, so either is asked after each time.
  if (r.data.me.owner !== false && !r.data.me.partner) known.set(id.email, { at: Date.now(), id: r.data.me.id, agreed: r.data.me.agreed !== false, second: r.data.me.owner === false });
  return { email: id.email, accountId: r.data.me.id, agreed: r.data.me.agreed !== false, second: r.data.me.owner === false, admin, me: r.data.me, setCookies: id.setCookies };
}

/** A request that changes something must come from the site's own pages. */
export function sameOrigin(request) {
  const origin = request.headers.get("Origin");
  // A browser says where a request came from in one of these two, and a page cannot change either.
  if (!["same-origin", null].includes(request.headers.get("Sec-Fetch-Site"))) return false;
  return !origin || origin === new URL(request.url).origin;
}

/** Calls a database function with the service key. */
export async function rpc(env, name, args) {
  const key = env.SUPABASE_SERVICE_ROLE_KEY;
  try {
    const resp = await fetch(base(env) + "/rest/v1/rpc/" + name, {
      method: "POST",
      headers: { ...asWhom(key), "Content-Type": "application/json" },
      body: JSON.stringify(args || {}),
    });
    if (!resp.ok) {
      console.error(name + " failed: " + resp.status);
      return { error: "The database refused that." };
    }
    return { data: await resp.json() };
  } catch {
    console.error(name + " could not be reached.");
    return { error: "The database could not be reached." };
  }
}

export function json(body, status = 200, cookies = []) {
  const headers = new Headers({ "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
  for (const c of cookies) headers.append("Set-Cookie", c);
  return new Response(JSON.stringify(body), { status, headers });
}

/** The JSON body of a request, or null when it is not JSON or is too large. */
export async function readBody(request, limit = 64 * 1024) {
  if (!/^application\/json\b/i.test(request.headers.get("Content-Type") || "")) return null;
  const text = await request.text().catch(() => "");
  if (text.length > limit) return null;
  try {
    const body = JSON.parse(text || "{}");
    return body && typeof body === "object" && !Array.isArray(body) ? body : null;
  } catch { return null; }
}

/**
 * Deletes these sign-ins from Supabase Auth, which names a user only by an
 * id. Making a link says which. One that fails stays in login_drops, and
 * the daily work tries it again.
 */
export async function dropLogins(env, emails) {
  const done = [];
  for (const email of emails) {
    const made = await authFetch(env, "admin/generate_link", { method: "POST", body: { type: "magiclink", email } }).then((r) => (r.ok ? r.json() : null)).catch(() => null);
    const gone = made && /^[0-9a-f-]{36}$/.test(made.id || "") ? await authFetch(env, "admin/users/" + made.id, { method: "DELETE" }).catch(() => null) : null;
    if (gone && gone.ok) done.push(email); else console.error("A sign-in to be deleted is still in Supabase Auth.");
  }
  if (done.length) await rpc(env, "sbs_dropped", { p_emails: done });
}

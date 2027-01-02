// Student Babysitters. Joining, and signing in and out.
//
//   POST /auth/ask       { name, email, topic, text }
//                        a question from the contact page, sent to the
//                        admins by email. A member is known by their cookie.
//   POST /auth/start     { email, link }  emails a sign-in link and code when
//                        the address is a member's, was invited by one, was
//                        let in by the admin, or comes with a student's or a
//                        school's link. The answer is the same either way, so
//                        it never says which emails are here.
//   GET  /auth/link      the first name and avatar behind a student's link.
//   GET  /auth/school    the name of the school behind a school's link.
//   POST /auth/join      { name, email, zip, wants, agree }
//                        asks to join. Someone who may sign in already gets
//                        the sign-in email instead, and the same answer.
//   POST /auth/verify    { email, code } typed, or { token_hash } from the
//                        link. Sets the session cookies.
//   GET  /auth/google    off to Google, and /auth/google/back is where it returns
//                        to. Ends at /login, signed in or with the reason not.
//   POST /auth/logout    ends the session.
//   GET  /auth/me        who is signed in, or me: null.
//
// There are no passwords. Supabase Auth makes the code and the link's
// token, checks them, and keeps the session. This only decides who may be
// sent one, and keeps the tokens in HttpOnly cookies. Signed out, the page
// the link opens has a button, because mail scanners open links.

import { authFetch, clearCookies, configured, forget, isSuperadmin, json, liveToken, readBody, rpc,
  sameOrigin, sessionCookies, whoIs } from "../_auth.js";
import { forgetGoogle, fromGoogle, googleOn, redirect, toGoogle } from "../_google.js";
import { zipPoint } from "../_geo.js";
import { deliver, deliverAll, mailOn } from "../_mail.js";
import { botCheckOn, isPerson } from "../_turnstile.js";

const DOWN = { error: "The site cannot reach its database right now. Try again in a minute." };
const NOT_A_PERSON = "The check that you are a person did not pass. Try again.";

// What follows /s/ in a student's link, and /join/ in a school's.
const TOKEN = /^[0-9A-Za-z]{16}$/;
const EMAIL = /^[^@\s\\]+@[^@\s\\]+\.[^@\s\\]+$/;

/** later keeps work going after the answer, so how long the answer takes does not say whether an address is a member's. */
async function start(env, request, body, later, checked = false) {
  const email = String(body.email || "").trim().toLowerCase();
  if (!EMAIL.test(email) || email.length > 320) return json({ error: "Enter your email address." }, 400);
  if (!mailOn(env)) return json({ error: "Email is not set up yet, so nobody can sign in. Try again later." }, 503);
  if (!checked && !(await isPerson(env, request, body.bot, "login"))) return json({ error: NOT_A_PERSON }, 400);
  const link = TOKEN.test(String(body.link || "")) ? body.link : null;
  const may = await rpc(env, "sbs_start", { p_email: email, p_token: link, p_admin: isSuperadmin(env, email) });
  // The same for every address, so it says nothing about one.
  if (may.error) return json(DOWN, 503);
  if (may.data === true) later((async () => {
    // Public sign-ups stay off in Supabase, so the user is made here. An existing one is left as is.
    await authFetch(env, "admin/users", { method: "POST", body: { email, email_confirm: true } }).catch(() => {});
    const made = await authFetch(env, "admin/generate_link", { method: "POST", body: { type: "magiclink", email } })
      .then((r) => (r.ok ? r.json() : null)).catch(() => null);
    // When either step fails the page is not told, since that would say the address is a member's. The Pages log is.
    if (made && made.hashed_token && made.email_otp) await deliver(env, request, { kind: "signin", to: email, code: made.email_otp, hash: made.hashed_token });
    else console.error("Supabase Auth would not make a sign-in link.");
  })());
  return json({ ok: true });
}

async function verify(env, body) {
  const hash = String(body.token_hash || "").trim();
  const email = String(body.email || "").trim().toLowerCase();
  const code = String(body.code || "").replace(/\s+/g, "");
  let payload;
  if (hash) {
    if (!/^[A-Za-z0-9_-]{16,200}$/.test(hash)) return json({ error: "That link is not valid." }, 400);
    payload = { type: "email", token_hash: hash };
  } else {
    if (!EMAIL.test(email) || !/^\d{6,10}$/.test(code)) return json({ error: "Enter the code from the email." }, 400);
    // A code is short enough to guess at, so an address gets a few tries. The link is not.
    const may = await rpc(env, "sbs_try", { p_email: email });
    if (may.error) return json(DOWN, 503);
    if (may.data !== true) return json({ error: "Too many tries. Use the link in the email, or wait 15 minutes." }, 429);
    payload = { type: "email", email, token: code };
  }
  const resp = await authFetch(env, "verify", { method: "POST", body: payload }).catch(() => null);
  // A code that is wrong is refused with one of these. Anything else is Supabase's own trouble.
  if (!resp || (!resp.ok && ![400, 401, 403, 404, 422].includes(resp.status))) return json(DOWN, 503);
  const s = resp.ok ? await resp.json().catch(() => null) : null;
  if (!s || !s.access_token || !s.refresh_token || !s.user || !s.user.email) {
    return json({ error: hash ? "That link has expired or was already used. Ask for a new one."
      : "That code is not right, or it has expired. Check it or ask for a new one." }, 401);
  }
  const who = String(s.user.email).toLowerCase();
  const r = await rpc(env, "sbs_session", { p_email: who, p_admin: isSuperadmin(env, who) });
  if (r.error || !r.data || !r.data.ok) {
    await authFetch(env, "logout?scope=local", { method: "POST", token: s.access_token }).catch(() => {});
    if (r.error || !r.data) return json({ error: "Signing in is not working right now. Try again later." }, 503);
    return json({ error: r.data.reason === "suspended" ? "This account is suspended." : "That email cannot join yet. Ask to join, and we will email you." }, 403);
  }
  return json({ ok: true }, 200, sessionCookies(s));
}

/**
 * Back from Google with a proved email. Who may come in is asked first, so
 * that nobody else becomes a user in Supabase, which then makes and takes a
 * sign-in link at once in place of sending it.
 */
async function back(env, request) {
  const end = (why, cookies = []) => redirect("/login" + (why ? "?google=" + why : "?in=google"), [forgetGoogle(), ...cookies]);
  const g = await fromGoogle(env, request);
  if (g.why) return end(g.why);
  const p_admin = isSuperadmin(env, g.email);
  // A student's or a school's link is noted first, since it may be what lets them in.
  if (TOKEN.test(g.link || "")) await rpc(env, "sbs_start", { p_email: g.email, p_token: g.link, p_admin });
  const r = await rpc(env, "sbs_session", { p_email: g.email, p_admin });
  if (r.error || !r.data) return end("failed");
  if (!r.data.ok) return end(r.data.reason === "suspended" ? "suspended" : "uninvited");
  const post = (path, body) => authFetch(env, path, { method: "POST", body }).then((x) => (x.ok ? x.json() : null)).catch(() => null);
  await post("admin/users", { email: g.email, email_confirm: true });
  const made = await post("admin/generate_link", { type: "magiclink", email: g.email });
  const s = made && made.hashed_token ? await post("verify", { type: "email", token_hash: made.hashed_token }) : null;
  if (!s || !s.access_token || !s.refresh_token) {
    console.error("Supabase Auth would not sign in someone back from Google.");
    return end("failed");
  }
  return end("", sessionCookies(s));
}

async function logout(env, request) {
  // One that has run out ends nothing, so a new one is asked for first.
  const at = await liveToken(request, env);
  if (at) await authFetch(env, "logout?scope=local", { method: "POST", token: at }).catch(() => {});
  forget();
  return json({ ok: true }, 200, clearCookies());
}

async function me(env, request) {
  const who = await whoIs(request, env, true);
  // Sent to a member too, who may log out and in again on the same page.
  const turnstile = botCheckOn(env) ? String(env.TURNSTILE_SITE_KEY) : null;
  const google = googleOn(env);
  if (!who.email) {
    if (who.reason === "down") return json({ error: "The site cannot reach its database right now." }, 503, who.setCookies);
    // Not an error: a signed out visitor is the ordinary case, and a 401 would fill their console.
    return json({ me: null, reason: who.reason, turnstile, google }, 200, who.setCookies);
  }
  // Someone added as a second parent, perhaps by a wrong address, is told whose family it is and nothing else until they say it is theirs.
  const m = who.me;
  const shown = who.agreed ? m : { id: m.id, email: m.login, login: m.login, called: m.called, name: m.called, with: m.with, owner: m.owner, agreed: false, welcomed: m.welcomed };
  return json({ me: shown, admin: who.admin, turnstile, google }, 200, who.setCookies);
}

// A 1 by 1 clear GIF, for a member with no picture. The page shows their initial under it.
const CLEAR = Uint8Array.from(atob("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"), (c) => c.charCodeAt(0));

/**
 * The signed in member's own Gravatar. It is fetched here, so the page
 * never holds a hash of anyone's email and the Content Security Policy
 * still lets images come only from this site. Nobody else is shown it.
 */
async function avatar(env, request) {
  const who = await whoIs(request, env);
  const clear = () => new Response(CLEAR, { headers: { "Content-Type": "image/gif", "Cache-Control": "private, max-age=600" } });
  if (!who.email) return clear();
  try {
    const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(who.email.trim().toLowerCase()));
    const hash = [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
    const resp = await fetch("https://gravatar.com/avatar/" + hash + "?s=96&d=404&r=g", { signal: AbortSignal.timeout(5000) });
    const type = resp.headers.get("Content-Type") || "";
    if (!resp.ok || !/^image\/(png|jpeg|gif|webp)$/.test(type)) return clear();
    return new Response(await resp.arrayBuffer(), { headers: { "Content-Type": type, "Cache-Control": "private, max-age=86400" } });
  } catch {
    return clear();
  }
}

const JOIN_SAY = { email: "Enter your email address.", name: "Enter your name.", site_name: "That name belongs to the site. Use your own.", zip: "That ZIP code was not found.", wants: "Choose what you want to do.", agree: "Confirm that you are 18 or older and agree to the privacy policy and terms.", busy: "Too many people asked today. Try again tomorrow." };

async function join(env, request, body, later) {
  // A field people never see. Only a script fills it in.
  if (String(body.website || "").trim()) return json({ ok: true });
  if (!mailOn(env)) return start(env, request, body, later);
  if (!(await isPerson(env, request, body.bot, "join"))) return json({ error: NOT_A_PERSON }, 400);
  if (body.agree !== true) return json({ error: JOIN_SAY.agree }, 400);
  const zip = String(body.zip || "").trim();
  if (!zipPoint(zip)) return json({ error: JOIN_SAY.zip }, 400);
  const r = await rpc(env, "sbs_join", { p: { name: body.name, email: body.email, zip, wants: body.wants } });
  if (r.error || !r.data) return json({ error: "That could not be saved. Try again later." }, 503);
  if (!r.data.ok) return json({ error: JOIN_SAY[r.data.reason] || JOIN_SAY.email }, 400);
  if (r.data._mail) later(deliverAll(env, request, [r.data._mail]));
  return start(env, request, { email: body.email }, later, true);
}

const ASK_SAY = { name: "Enter your name.", email: "Enter your email address.", body: "Write your question.", slow_down: "That is a lot of questions for one day. Try again tomorrow." };

/** Sends a question to the admins. It waits for the email to leave, since the question is kept nowhere else. */
async function ask(env, request, body) {
  if (String(body.website || "").trim()) return json({ ok: true });
  const failed = json({ error: "Your question was not sent. Try again later." }, 503);
  if (!mailOn(env)) return failed;
  if (!(await isPerson(env, request, body.bot, "contact"))) return json({ error: NOT_A_PERSON }, 400);
  const who = await whoIs(request, env);
  const p = { name: body.name, email: body.email, topic: body.topic, text: body.text };
  const r = await rpc(env, "sbs_ask", { p: who.email ? { ...p, email: who.email, account_id: who.accountId } : p });
  if (r.error || !r.data) return failed;
  if (!r.data.ok) return json({ error: ASK_SAY[r.data.reason] || ASK_SAY.body }, 400, who.setCookies);
  return (await deliver(env, request, r.data._mail)) ? json({ ok: true }, 200, who.setCookies) : failed;
}

export async function onRequest(context) {
  const { request, env, params } = context;
  const later = (work) => context.waitUntil(work.catch((e) => console.error(String((e && e.message) || e))));
  if (!configured(env)) return json({ error: "The login is not set up. See README.md, Setup." }, 503);
  const route = [].concat(params.route || []).join("/");
  if (route === "me" && request.method === "GET") return me(env, request);
  if (request.method === "GET" && googleOn(env)) {
    const link = new URL(request.url).searchParams.get("link") || "";
    if (route === "google") return toGoogle(env, request, TOKEN.test(link) ? link : "");
    if (route === "google/back") return back(env, request);
  }
  if (route === "avatar" && request.method === "GET") return avatar(env, request);
  if ((route === "link" || route === "school") && request.method === "GET") {
    const token = new URL(request.url).searchParams.get("token") || "";
    const r = TOKEN.test(token) ? await rpc(env, route === "link" ? "sbs_link_card" : "sbs_school_card", { p_token: token }) : {};
    if (r.error) return json(DOWN, 503);
    // Not an error: a link that has ended is an ordinary thing to open.
    return json({ [route === "link" ? "sitter" : "school"]: r.data || null });
  }
  if (request.method !== "POST") return json({ error: "Not found." }, 404);
  if (!sameOrigin(request)) return json({ error: "That request did not come from this site." }, 403);
  const body = await readBody(request);
  if (!body) return json({ error: "That request could not be read." }, 400);
  if (route === "start") return start(env, request, body, later);
  if (route === "verify") return verify(env, body);
  if (route === "logout") return logout(env, request);
  if (route === "join") return join(env, request, body, later);
  if (route === "ask") return ask(env, request, body);
  return json({ error: "Not found." }, 404);
}

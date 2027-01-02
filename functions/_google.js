// Student Babysitters. Continue with Google: another way to prove an email.
//
// The browser is sent to Google and comes back with a code, which is swapped
// here for a signed statement of whose email it is. Nothing else is asked
// for, no script of Google's runs on a page, and Supabase has no part in it,
// so Google's screen names this site. What the email may open is decided as
// for anyone who signs in, by sbs_session(). See ADR 82.
//
// Environment variables, set on the Pages project:
//   GOOGLE_CLIENT_ID
//   GOOGLE_CLIENT_SECRET   stays here
// With either missing there is no button. `npm run live check` says so.

import { readCookies } from "./_auth.js";

export const googleOn = (env) => !!(env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_SECRET);

const COOKIE = "sbs_g";
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const random = () => b64url(crypto.getRandomValues(new Uint8Array(32)));
const keep = (value, age) => COOKIE + "=" + value + "; Path=/; Max-Age=" + age + "; Secure; SameSite=Lax; HttpOnly";
/** Where Google sends the browser back to. Google has to have this address, letter for letter. */
const backTo = (request) => new URL(request.url).origin + "/auth/google/back";

export function redirect(to, cookies = []) {
  const headers = new Headers({ Location: to, "Cache-Control": "no-store" });
  for (const c of cookies) headers.append("Set-Cookie", c);
  return new Response(null, { status: 302, headers });
}

/** Sends the browser to Google. What ties the answer to this browser is kept in a cookie for ten minutes, with the token of the link they came by. */
export async function toGoogle(env, request, link) {
  const [state, nonce, verifier] = [random(), random(), random()];
  const challenge = b64url(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)));
  const to = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  to.search = new URLSearchParams({ client_id: env.GOOGLE_CLIENT_ID, redirect_uri: backTo(request), response_type: "code", scope: "openid email",
    state, nonce, code_challenge: challenge, code_challenge_method: "S256", prompt: "select_account" });
  return redirect(to.href, [keep([state, nonce, verifier, link || ""].join("."), 600)]);
}

/** The middle of a token. It came straight from Google over TLS, so its signature says nothing more. */
function claimsOf(token) {
  const part = String(token).split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
  return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(part), (c) => c.charCodeAt(0))));
}

/**
 * Whose email Google says it is: { email, link }, or { why }. why is stopped when they turned back,
 * unsure when Google cannot vouch for the address, and failed for anything else.
 */
export async function fromGoogle(env, request) {
  const q = new URL(request.url).searchParams;
  const [state, nonce, verifier, link] = String(readCookies(request)[COOKIE] || "").split(".");
  if (q.get("error") === "access_denied") return { why: "stopped" };
  if (!state || !nonce || !verifier || q.get("state") !== state || !q.get("code")) return { why: "failed" };
  try {
    const resp = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: env.GOOGLE_CLIENT_ID, client_secret: env.GOOGLE_CLIENT_SECRET, code: q.get("code"), code_verifier: verifier,
        redirect_uri: backTo(request), grant_type: "authorization_code" }).toString(),
      signal: AbortSignal.timeout(8000),
    });
    const got = await resp.json();
    if (!resp.ok) { console.error("Google refused a sign-in: " + got.error); return { why: "failed" }; }
    const c = claimsOf(got.id_token);
    if (!["https://accounts.google.com", "accounts.google.com"].includes(c.iss) || c.aud !== env.GOOGLE_CLIENT_ID || c.nonce !== nonce || !(c.exp > Date.now() / 1000)) return { why: "failed" };
    const email = String(c.email || "").trim().toLowerCase();
    // Google speaks for Gmail and for its Workspaces. Any other address was proved to it once, perhaps by someone who has since lost it.
    if (!email || c.email_verified !== true || !(email.endsWith("@gmail.com") || c.hd)) return { why: "unsure" };
    return { email, link };
  } catch {
    console.error("Google could not be reached.");
    return { why: "failed" };
  }
}

export const forgetGoogle = () => keep("", 0);

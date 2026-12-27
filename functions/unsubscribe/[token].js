// Student Babysitters. Stops the site's emails to one address.
//
//   POST /unsubscribe/<token>              stops them
//   POST /unsubscribe/<token> { on: true } starts them again
//
// The token comes from the foot of an email and stands for whoever got it,
// so nobody has to sign in, as the CAN-SPAM Act asks. A mail app's own
// Unsubscribe button posts here too, with a body that is not read. Opening
// the link only shows the page, because mail scanners open links.

import { configured, json, rpc } from "../_auth.js";

export async function onRequest(context) {
  const { request, env, params } = context;
  if (request.method !== "POST") return context.next();
  if (!configured(env)) return json({ error: "The site is not set up." }, 503);
  const body = /json/.test(request.headers.get("Content-Type") || "") ? await request.json().catch(() => null) : null;
  const r = await rpc(env, "sbs_stop_mail", { p_token: String([].concat(params.token)[0] || "").slice(0, 100), p_stop: !(body && body.on === true) });
  if (r.error) return json({ error: "That did not go through. Try again in a minute." }, 503);
  return r.data === true ? json({ ok: true }) : json({ error: "This link is not in use." }, 404);
}

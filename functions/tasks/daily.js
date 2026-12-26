// Student Babysitters. The once a day work: a reminder to both parents the
// day before a sit, a question to the one who hired after it, and emptying
// what a sitter was told once the sit is a week past.
//
//   POST /tasks/daily
//
// Supabase's scheduler calls it, set up by `npm run live db`. It takes no
// key, because calling it does no harm: sbs_daily() hands out each email
// once, when it is due, and the answer says nothing.

import { configured, json, rpc } from "../_auth.js";
import { deliverAll, mailOn } from "../_mail.js";

export async function onRequest({ request, env }) {
  if (request.method !== "POST") return json({ error: "Not found." }, 404);
  if (!configured(env) || !mailOn(env)) return json({ error: "The site is not set up." }, 503);
  const r = await rpc(env, "sbs_daily", { p_now: new Date().toISOString() });
  if (r.error) return json({ error: "The database could not be reached." }, 503);
  await deliverAll(env, request, r.data || []);
  return json({ ok: true });
}

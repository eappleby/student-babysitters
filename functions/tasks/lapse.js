// Student Babysitters. Calls off each booking whose new date or time nobody
// answered by the time the email gave, and tells both parents.
//
//   POST /tasks/lapse
//
// Supabase's scheduler calls it every ten minutes, set up by `npm run live
// db`. It takes no key, because calling it does no harm: sbs_lapse() does
// only what is due, once, and the answer says nothing.

import { configured, json, rpc } from "../_auth.js";
import { deliverAll } from "../_mail.js";

export async function onRequest(context) {
  const { request, env } = context;
  if (request.method !== "POST") return json({ error: "Not found." }, 404);
  if (!configured(env)) return json({ error: "The site is not set up." }, 503);
  const r = await rpc(env, "sbs_lapse", {});
  if (r.error) return json({ error: "The database could not be reached." }, 503);
  if (r.data.length) context.waitUntil(deliverAll(env, request, r.data));
  return json({ ok: true });
}

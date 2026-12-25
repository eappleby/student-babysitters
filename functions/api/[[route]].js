// Student Babysitters. Everything a signed in parent does.
//
//   POST /api/<action>   with a JSON body
//
// Each action is one database function. This checks the session, that the
// request came from the site's own pages, and that the action is on the
// list, then calls the function with the account as p_me and the body as p.
// The function decides what that account may see or change. The browser
// never names an account to act as, and never reaches a table.
//
// A function may ask for an email by returning _mail. That is sent from
// here and never reaches the browser.

import { configured, json, readBody, rpc, sameOrigin, whoIs, forget } from "../_auth.js";
import { deliver } from "../_mail.js";

const ACTIONS = new Map(Object.entries({
  update_account: "sbs_update_account",
  schools: "sbs_schools",
  school_request: "sbs_school_request",
  sitters: "sbs_sitters",
  sitter: "sbs_sitter",
  family: "sbs_family",
  save_sitter: "sbs_save_sitter",
  remove_sitter: "sbs_remove_sitter",
  recommend: "sbs_recommend",
  unrecommend: "sbs_unrecommend",
  requests: "sbs_requests",
  request: "sbs_request",
  send_request: "sbs_send_request",
  decide_request: "sbs_decide_request",
  cancel_request: "sbs_cancel_request",
  send_message: "sbs_send_message",
  message_parent: "sbs_message_parent",
  feedback: "sbs_feedback",
  people: "sbs_people",
  invite: "sbs_invite",
  match_contacts: "sbs_match_contacts",
  member: "sbs_member",
  report: "sbs_report",
}));

// Only for an address in SUPERADMIN_EMAILS.
const ADMIN = new Map(Object.entries({
  admin_overview: "sbs_admin_overview",
  admin_add_school: "sbs_admin_add_school",
  admin_decide_school: "sbs_admin_decide_school",
  admin_set_account: "sbs_admin_set_account",
  admin_set_sitter: "sbs_admin_set_sitter",
  admin_close_report: "sbs_admin_close_report",
}));

// What a function's refusal says on the page.
const SAY = {
  signed_out: "Sign in again.",
  not_found: "That is no longer here.",
  name: "Enter your name first, under My family.",
  fields: "Fill in every field.",
  busy: "Too many requests today. Try again tomorrow.",
  first_name: "Enter the sitter's first name.",
  grade: "Choose a grade from 6th to 12th.",
  rate: "Enter an hourly rate from 0 to 200 dollars.",
  rate_extra: "Enter what each additional kid adds, from 0 to 50 dollars.",
  zip: "Enter a 5 digit ZIP code.",
  too_many_kids: "That is more kids than this sitter watches at once.",
  too_many: "An account can have six sitters.",
  own: "That is your own sitter.",
  relation: "Choose how you know the sitter.",
  day: "Choose a date within the next year.",
  kids: "Enter how many kids, from 1 to 8.",
  slow_down: "That is the limit for today. Try again tomorrow.",
  body: "Write a message first.",
  closed: "This request is closed.",
  email: "Enter an email address.",
  self: "That is your own account.",
  reason: "Say what happened.",
};

const STATUS = { signed_out: 401, not_found: 404, slow_down: 429, busy: 429 };

export async function onRequest(context) {
  const { request, env, params } = context;
  if (!configured(env)) return json({ error: "The site is not set up. See README.md, Setup." }, 503);
  if (request.method !== "POST") return json({ error: "Not found." }, 404);
  if (!sameOrigin(request)) return json({ error: "That request did not come from this site." }, 403);
  const action = [].concat(params.route || []).join("/");
  const who = await whoIs(request, env);
  if (!who.email) {
    return json({ error: who.reason === "down" ? "The site cannot reach its database right now." : "Sign in again.", reason: who.reason },
      who.reason === "down" ? 503 : 401, who.setCookies);
  }
  const fn = ACTIONS.get(action) || (who.admin ? ADMIN.get(action) : undefined);
  if (!fn) return json({ error: "Not found." }, 404, who.setCookies);
  // A list of contacts is the one large body.
  const body = await readBody(request, action === "match_contacts" ? 512 * 1024 : 64 * 1024);
  if (!body) return json({ error: "That request could not be read." }, 400, who.setCookies);
  const r = await rpc(env, fn, { p_me: who.accountId, p: body });
  if (r.error || !r.data || typeof r.data !== "object") {
    return json({ error: "That could not be done. Try again later." }, 503, who.setCookies);
  }
  const out = r.data;
  const mail = out._mail;
  delete out._mail;
  if (!out.ok) {
    if (out.reason === "signed_out") forget();
    return json({ error: SAY[out.reason] || "That could not be done.", reason: out.reason }, STATUS[out.reason] || 400, who.setCookies);
  }
  if (mail) {
    const sending = deliver(env, request, mail);
    if (context.waitUntil) context.waitUntil(sending); else await sending;
  }
  return json(out, 200, who.setCookies);
}

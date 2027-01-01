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
// A function may ask for an email, or a list of them, by returning _mail.
// They are sent from here and never reach the browser.

import { clearCookies, configured, dropLogins, forget, json, readBody, rpc, sameOrigin, whoIs } from "../_auth.js";
import { deliverAll } from "../_mail.js";
import { areaOf, homeOf, placeFor, suggest, zipPoint } from "../_geo.js";

const ACTIONS = new Map(Object.entries({
  update_account: "sbs_update_account",
  schools: "sbs_schools",
  add_school: "sbs_add_school",
  // Answered by _geo.js, which asks this one first.
  suggest: "sbs_may_suggest",
  sitters: "sbs_sitters",
  sitter: "sbs_sitter",
  family: "sbs_family",
  save_sitter: "sbs_save_sitter",
  set_hours: "sbs_set_hours",
  set_days: "sbs_set_days",
  save: "sbs_save",
  remove_sitter: "sbs_remove_sitter",
  recommend: "sbs_recommend",
  unrecommend: "sbs_unrecommend",
  referral_people: "sbs_referral_people",
  ask_referral: "sbs_ask_referral",
  decline_ask: "sbs_decline_ask",
  sitter_link: "sbs_sitter_link",
  open_link: "sbs_open_link",
  confirm: "sbs_confirm",
  requests: "sbs_requests",
  request: "sbs_request",
  talks: "sbs_talks",
  talk: "sbs_talk",
  sits: "sbs_sits",
  send_request: "sbs_send_request",
  decide_request: "sbs_decide_request",
  support: "sbs_support",
  support_send: "sbs_support_send",
  cancel_request: "sbs_cancel_request",
  send_message: "sbs_send_message",
  message_parent: "sbs_message_parent",
  feedback: "sbs_feedback",
  people: "sbs_people",
  invite: "sbs_invite",
  member: "sbs_member",
  report: "sbs_report",
  change_request: "sbs_change_request",
  answer_change: "sbs_answer_change",
  house: "sbs_house",
  save_house: "sbs_save_house",
  save_kids: "sbs_save_kids",
  save_school: "sbs_save_school",
  block: "sbs_block",
  know: "sbs_know",
  may_know: "sbs_may_know",
  notices: "sbs_open_notices",
  find_parent: "sbs_find_parent",
  mail: "sbs_mail",
  save_mail: "sbs_save_mail",
  drop_referral: "sbs_drop_referral",
  refer_family: "sbs_refer_family",
  drop_family_referral: "sbs_drop_family_referral",
  add_partner: "sbs_add_partner",
  partner_agree: "sbs_partner_agree",
  remove_partner: "sbs_remove_partner",
  make_primary: "sbs_make_primary",
  delete_account: "sbs_delete_account",
}));

// Only for an address in SUPERADMIN_EMAILS.
const ADMIN = new Map(Object.entries({
  admin_home: "sbs_admin_home",
  admin_reports: "sbs_admin_reports",
  admin_report: "sbs_admin_report",
  admin_people: "sbs_admin_people",
  admin_person: "sbs_admin_person",
  admin_sitters: "sbs_admin_sitters",
  admin_sitter: "sbs_admin_sitter",
  admin_bookings: "sbs_admin_bookings",
  admin_booking: "sbs_admin_booking",
  admin_cancel_booking: "sbs_admin_cancel_booking",
  admin_move_booking: "sbs_admin_move_booking",
  admin_schools: "sbs_admin_schools",
  admin_school_link: "sbs_admin_school_link",
  admin_list: "sbs_admin_list",
  admin_let_in: "sbs_admin_let_in",
  admin_drop_asker: "sbs_admin_drop_asker",
  admin_talks: "sbs_admin_talks",
  admin_find: "sbs_admin_find",
  admin_add_school: "sbs_admin_add_school",
  admin_edit_school: "sbs_admin_edit_school",
  admin_merge_school: "sbs_admin_merge_school",
  admin_remove_school: "sbs_admin_remove_school",
  admin_set_account: "sbs_admin_set_account",
  admin_set_sitter: "sbs_admin_set_sitter",
  admin_close_report: "sbs_admin_close_report",
  admin_talk: "sbs_admin_talk",
  admin_message: "sbs_admin_message",
}));

// The actions that take an address in `where`.
const PLACED = new Set(["sitters", "sitter"]);

// What a function's refusal says on the page.
const SAY = {
  signed_out: "Sign in again.",
  not_found: "That is no longer here.",
  name: "Enter your name first, in your profile.",
  fields: "Fill in every field.",
  busy: "Too many requests today. Try again tomorrow.",
  first_name: "Enter the sitter's first name.",
  kid_taken: "They already have a babysitter page.",
  kid_young: "Babysitters are in 6th to 12th grade.",
  kid_page: "They have a babysitter page. Remove it first, under My students.",
  kid_grade: "They have a babysitter page, which is for 6th to 12th grade. Remove it first, under My students.",
  grade: "Choose a grade from 6th to 12th.",
  down: "The site cannot reach its database right now. Try again in a minute.",
  late: "The time to answer has passed, so the booking is canceled.",
  moved: "The date or time was changed while you had this open. Look again before you answer.",
  rate: "Enter an hourly rate from 0 to 200 dollars, in whole dollars.",
  rate_extra: "Enter what each additional kid adds, from 0 to 50 dollars, in whole dollars.",
  address: "That address was not found. Enter a street address with a city and state, or a ZIP code.",
  home: "Enter your street address, city, state and ZIP code.",
  geocoder: "Addresses cannot be looked up right now. Try again in a minute.",
  travel: "Enter how far they go, from a quarter mile to 25 miles, or name a ZIP code.",
  max_hours: "Enter the longest booking, from 1 to 12 hours.",
  when: "Choose a date, a start and a later end.",
  ages: "They do not watch kids of every age you chose.",
  past: "That day has passed.",
  unfinished: "Fill in the name, kind, kids and price first.",
  not_free: "They are not free then. Their calendar shows when they are.",
  too_many_kids: "That is more kids than this sitter watches at once.",
  too_many: "An account can have six sitters.",
  too_many_saved: "That is the most sitters one account can save.",
  own: "That is your own sitter.",
  relation: "Choose how you know the sitter.",
  day: "Choose a date within the next year.",
  kids: "Enter how many kids, from 1 to 8.",
  born: "Choose the month and year they were born. Kids are under 18.",
  grades: "You have changed grades many times this month. Try again later.",
  many_kids: "An account can have eight kids.",
  slow_down: "That is the limit for today. Try again tomorrow.",
  body: "Write a message first.",
  closed: "This conversation is closed.",
  suspended: "That account is suspended, so they cannot sign in to read it.",
  going: "Say whether you will go along.",
  email: "Enter an email address.",
  self: "That is your own account.",
  reason: "Say what happened.",
  zip: "That ZIP code was not found.",
  kids_school: "Kids go there, so it has to be a school.",
  same_school: "There is already a school with that name in that city.",
  school: "Enter the school's name, city, state and ZIP code.",
  range: "Choose a first and a last date within the next year.",
  days: "Choose at least one day of the week.",
  hours: "Choose a start and a later end.",
  link: "This link is not in use. Check with the family who sent it.",
  site_name: "That name belongs to the site. Use your own.",
  dropped: "You removed a referral they wrote, so they cannot write another.",
  newcomer: "You can do that once a parent here has said they know you.",
  asked: "You already asked this family. Message them instead.",
  too_long: "That is longer than they babysit at a time.",
  reach: "Leave out phone numbers, email addresses and links. Parents write to each other here.",
  last_name: "Use a first name only.",
  schools: "That is as many schools and groups as you can add for now.",
  full_name: "Enter a first and last name.",
  taken: "There is already a booking then.",
  same: "That is when it is now.",
  blocked: "You cannot message this parent.",
  owner: "Only the parent who made this account can do that.",
  has_account: "That email has an account of its own here. They can delete it in their profile first.",
};

const STATUS = { signed_out: 401, not_found: 404, link: 404, slow_down: 429, busy: 429, geocoder: 503, down: 503 };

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
  // An address added as a second parent may be mistyped, so it opens nothing until whoever has it says they are the one.
  if (!who.agreed && !["partner_agree", "remove_partner"].includes(action)) return json({ error: "Say that you are joining this family first.", reason: "partner" }, 403, who.setCookies);
  const body = await readBody(request, 64 * 1024);
  if (!body) return json({ error: "That request could not be read." }, 400, who.setCookies);
  // Suggestions for an address have no database function of their own to answer them.
  if (action === "suggest") {
    return json(await suggest(env, request, who.accountId, String(body.text || "").trim().slice(0, 200)), 200, who.setCookies);
  }
  // Only this function says where a point is. A page sends an address, never a point.
  delete body.lat;
  delete body.lng;
  delete body.zip;
  if (action === "update_account") {
    delete body.address;
    if (body.home) {
      const at = await homeOf(env, who.accountId, body.home);
      if (at.reason) return json({ error: SAY[at.reason] || "That could not be done.", reason: at.reason }, STATUS[at.reason] || 400, who.setCookies);
      Object.assign(body, at);
    }
  }
  const where = PLACED.has(action) ? body.where : "";
  if (typeof where === "string" && where.trim()) {
    const place = await placeFor(env, who.accountId, where.trim().slice(0, 200));
    if (place.reason) {
      return json({ error: SAY[place.reason] || "That could not be done.", reason: place.reason }, STATUS[place.reason] || 400, who.setCookies);
    }
    Object.assign(body, place);
  }
  // The other parent is shown the town of a sit before they answer. It comes from the address, never from the page.
  if (action === "send_request") {
    const at = typeof body.address === "string" ? body.address.trim().slice(0, 200) : "";
    body.area = at ? await areaOf(env, who.accountId, at) : "";
  }
  // A school is placed by its ZIP code, and the ones to choose from are near one.
  const code = action === "schools" ? body.near : ["add_school", "admin_add_school", "admin_edit_school"].includes(action) ? body.school_zip : "";
  if (code !== "") {
    const at = zipPoint(code);
    if (!at && action !== "schools") return json({ error: SAY.zip, reason: "zip" }, 400, who.setCookies);
    Object.assign(body, at || {});
  }
  // An email that promotes the site needs a postal address at its foot.
  if (!env.MAIL_ADDRESS && (action === "invite" || (action === "ask_referral" && !body.account_id))) return json({ error: "Invitations are not set up yet. Try again later." }, 503, who.setCookies);
  // Two parents may share an account, and some functions care which of them it is. Only this says so.
  for (const k of Object.keys(body)) if (k.startsWith("_")) delete body[k];
  body._by = who.email;
  const r = await rpc(env, fn, { p_me: who.accountId, p: body });
  if (r.error || !r.data || typeof r.data !== "object") {
    return json({ error: "That could not be done. Try again later." }, 503, who.setCookies);
  }
  const out = r.data;
  let mail = [].concat(out._mail || []);
  // What the second parent did goes out in their own name.
  if (mail.length && who.second) mail = (await rpc(env, "sbs_sign_mail", { p_me: who.accountId, p_by: who.email, p_mail: mail })).data || mail;
  const gone = out._gone || [];
  delete out._mail;
  delete out._gone;
  if (!out.ok) {
    if (out.reason === "signed_out") forget();
    return json({ error: SAY[out.reason] || "That could not be done.", reason: out.reason }, STATUS[out.reason] || 400, who.setCookies);
  }
  if (mail.length) {
    const sending = deliverAll(env, request, mail);
    if (context.waitUntil) context.waitUntil(sending); else await sending;
  }
  if (["remove_partner", "partner_agree", "make_primary", "delete_account"].includes(action)) forget();
  if (gone.length) await dropLogins(env, gone);
  // A second parent who leaves is signed out, as whoever deletes the account is. One who says it is not their family stays, and may join on their own.
  // Whoever says it is not their family is told nothing about it.
  if (action === "remove_partner" && who.second && !who.agreed) return json({ ok: true }, 200, who.setCookies);
  if (action === "delete_account" || (action === "remove_partner" && who.second)) {
    return json({ ok: true }, 200, clearCookies());
  }
  return json(out, 200, who.setCookies);
}

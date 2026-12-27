// Student Babysitters. The emails the site sends itself, through
// CloudMailin: the sign-in link and code, an invitation, and a notice that
// a request, a message or a referral is waiting.
//
// An email never carries what a parent wrote. It says who, about which
// sitter, and links to the site, where the reader has to be signed in.
//
// Environment variables, set on the Pages project:
//   CLOUDMAILIN_USERNAME, CLOUDMAILIN_API_KEY
//   FROM_EMAIL   the sending address
//   GMAIL_USER, GMAIL_APP_PASSWORD   a Gmail account to send from until those
//                three are set. See _gmail.js.
//   MAIL_ADDRESS   the postal address at the foot of every email, which the law asks for
// With neither set nothing is sent, and nobody can ask for a sign-in email. `npm run live link` makes a sign-in link without one.

import { rpc, superadmins } from "./_auth.js";
import { sendGmail } from "./_gmail.js";

const cloudmailinOn = (env) => !!(env.CLOUDMAILIN_USERNAME && env.CLOUDMAILIN_API_KEY && env.FROM_EMAIL);
export const mailOn = (env) => cloudmailinOn(env) || !!(env.GMAIL_USER && env.GMAIL_APP_PASSWORD);

export function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

// Names go in emails that carry the site's own name, so nothing in one may be, or turn into, a link.
const LINK = /(?:https?:|www\.)\S*|[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}(?:[/?#:]\S*)?/gi;
const oneLine = (s, n) => String(s == null ? "" : s).replace(/[\u0000-\u001f\u007f\u200b-\u200f\u2028-\u202e\u2060-\u2069]+/g, " ").replace(LINK, "").replace(/[<>@]/g, "").replace(/ +/g, " ").trim().slice(0, n);

/** A link in a line of text. label is already safe. */
const at = (site, path, label) => '<a href="' + esc(site + path) + '" style="color:#0b7a6e">' + label + "</a>";
/** A parent's name, linked to their page. */
const who = (site, p) => { const name = esc(oneLine((p || {}).name, 80)) || "A parent"; return p && p.id ? at(site, "/members/" + encodeURIComponent(p.id), name) : name; };
const STANDS = { sent: "Not answered yet", accepted: "Accepted", declined: "Declined", canceled: "Canceled" };
// What the grown-up is to the student, when not a parent, and whose profile it is.
const KIN = { guardian: "guardian", grandmother: "grandmother", grandfather: "grandfather", aunt: "aunt", uncle: "uncle" };
const THEIR = { she: "her", he: "his", they: "their" };
const button = (site, label, path, plain) => '<a href="' + esc(site + path) + '" style="display:inline-block;background:' + (plain ? "#ffffff;color:#0b7a6e" : "#0b7a6e;color:#ffffff") + ';border:1px solid #0b7a6e;text-decoration:none;font-weight:700;padding:12px 20px;border-radius:8px">' + esc(label) + "</a>";

/** lines, then a button or two, then an optional line under them. */
function page(site, lines, label, path, under = "", second = null) {
  return '<div style="font-family:-apple-system,BlinkMacSystemFont,\'Segoe UI\',Roboto,Helvetica,Arial,sans-serif;font-size:16px;line-height:1.5;color:#22303c;max-width:480px;margin:0 auto;padding:24px 12px">' +
    '<p style="margin:0 0 16px;font-size:18px;font-weight:700">Student Babysitters</p>' +
    lines.map((l) => '<p style="margin:0 0 12px">' + l + "</p>").join("") +
    '<p style="margin:8px 0 0">' + button(site, label, path) + (second ? "&nbsp; " + button(site, second[0], second[1], true) : "") + "</p>" + (under ? '<p style="margin:16px 0 0">' + under + "</p>" : "") + "</div>";
}

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const clock = (t) => { const [h, m] = String(t).split(":").map(Number); return (h % 12 || 12) + (m ? ":" + String(m).padStart(2, "0") : "") + (h < 12 ? " AM" : " PM"); };
/** When a sit is, such as Tuesday, December 29, 6 PM to 9:30 PM. */
function whenOf(m) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(m.day || "")) return "";
  const [y, mo, d] = m.day.split("-").map(Number);
  return DAYS[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()] + ", " + MONTHS[mo - 1] + " " + d + (m.start && m.end ? ", " + clock(m.start) + " to " + clock(m.end) : "");
}

/** When a change has to be answered by, such as Friday, January 8, 4 PM. */
function untilOf(m) {
  const [day, at] = String((m.change || {}).until || "").split(" ");
  return whenOf({ day }) + (at ? ", " + clock(at) : "");
}

/** The first date of a sit, and how many more there are when it repeats. */
const datesOf = (m) => whenOf(m) + (m.more > 0 ? ", and " + m.more + " more " + (m.more === 1 ? "date" : "dates") : "");
// The address is put in the form for whoever opens this. After a # it is never sent to a server or kept in a log.
const fill = (m) => "#email=" + encodeURIComponent(String(m.to || ""));

// Sent whatever someone stopped: what they asked for, and what changes a booking or an account they have.
const ALWAYS = ["signin", "approved", "change", "change_no", "lapsed", "canceled", "left"];
// To someone with no account, on another parent's word, about the site itself.
const promotes = (m) => m.kind === "invite" || (m.kind === "referral" && !!m.joins);

/** The subject, body and recipients for what a database function asked to have sent. token is the reader's, for the link that stops emails. */
export function letter(env, site, m, token) {
  const l = write(env, site, m);
  if (!l) return null;
  const link = (path, label) => '<a href="' + esc(site + path) + '" style="color:#55636f">' + label + "</a>";
  const member = !promotes(m) && !["partner", "signin"].includes(m.kind);
  const foot = [promotes(m) && (esc(oneLine(m.from, 80)) || "A parent") + " asked us to send you this promotional email.",
    (member || !token) && link("/notifications", "Email settings"), token && link("/unsubscribe/" + encodeURIComponent(token), "Unsubscribe"),
    ["On The Vine Media, LLC", esc(oneLine(env.MAIL_ADDRESS, 200))].filter(Boolean).join(", ")].filter(Boolean);
  l.html = l.html.replace(/<\/div>$/, '<p style="margin:32px 0 0;padding-top:16px;border-top:1px solid #d9dee2;font-size:14px;color:#55636f">' + foot.join("<br>") + "</p></div>");
  return l;
}

function write(env, site, m) {
  const from = esc(oneLine(m.from, 80)) || "A parent";
  const sitter = esc(oneLine(m.sitter, 40));
  const to = m.admins ? m.only || superadmins(env) : [String(m.to || "")].filter(Boolean);
  const subjectFrom = oneLine(m.from, 80) || "A parent";
  const about = oneLine(m.sitter, 40);
  const school = oneLine(m.school, 120);
  const thread = "/bookings/" + encodeURIComponent(String(m.id || ""));
  switch (m.kind) {
    case "invite":
      return { to, subject: subjectFrom + " invited you to Student Babysitters",
        html: page(site, [from + " invited you to Student Babysitters, where parents find student babysitters through parents they know."], "Sign in", "/login" + fill(m)) };
    case "partner":
      return { to, subject: subjectFrom + " added you on Student Babysitters",
        html: page(site, [from + " added you as the second parent on their family's account, so you can find sitters and answer messages together.", "Sign in within 14 days."], "Sign in", "/login" + fill(m)) };
    case "signin":
      return { to, subject: "Sign in to Student Babysitters",
        html: page(site, ["Your code is:", '<span style="font-size:28px;font-weight:700;letter-spacing:4px">' + esc(m.code) + "</span>", "Or click this button:"],
        "Sign in", "/login?token_hash=" + encodeURIComponent(m.hash), "If you did not ask to sign in, you can ignore this email.") };
    case "joined":
      return { to, subject: "Do you know " + subjectFrom + "?",
        html: page(site, [from + " signed up from the link you shared for " + sitter + ". Do you know them?", "If you do, confirm them so they can hire " + sitter + ". If not, decline."], "Confirm or decline", "/bookings") };
    case "approved":
      return { to, subject: "Your account is approved",
        html: page(site, ["Your account has been approved! " + (m.role === "sitter" ? "Your student babysitters can now be hired by other families." : "You can now find babysitters with Student Babysitters.")],
        m.role === "sitter" ? "Open your page" : "Find a babysitter", m.role === "sitter" ? "/family" : "/sitters") };
    case "referral":
      return { to, subject: subjectFrom + " would like a referral for " + about,
        html: page(site, [sitter + " would like to use " + at(site, "/", "Student Babysitters") + " to find families to babysit for.",
          sitter + "'s " + (KIN[m.parent_is] || "parent") + ", " + from + ", is asking for referrals to help establish " + (THEIR[m.pronouns] || sitter + "'s") + " babysitting profile. Would you write a few words about " + sitter + "?"], "Write a referral",
        "/sitters/" + encodeURIComponent(String(m.id || "")) + "/refer" + (m.joins ? fill(m) : "")) };
    case "request":
      return { to, subject: subjectFrom + " would like to hire " + about,
        html: page(site, [from + " would like to hire " + sitter + " to babysit on " + datesOf(m) + "."], "View the request", thread) };
    case "accepted":
      return { to, subject: about + " can babysit for you",
        html: page(site, [from + " accepted your request. " + sitter + " will babysit on " + datesOf(m) + "."], "See the details", thread) };
    case "declined":
      return { to, subject: about + " cannot babysit for you",
        html: page(site, [from + " declined your request for " + datesOf(m) + "."], "See the request", thread) };
    case "canceled":
      return { to, subject: subjectFrom + " canceled " + about + "'s booking",
        html: page(site, [from + " canceled. " + sitter + " will not babysit on " + whenOf(m) + (m.more > 0 && !m.repeats ? ", or on any of the other dates" : "") + "."].concat(m.repeats ? ["This booking repeats, so check the other dates."] : []), "See the details", thread) };
    case "remind":
      return { to, subject: "Reminder: " + about + " babysits tomorrow",
        html: page(site, [sitter + " babysits for " + (m.mine ? from : "you") + " tomorrow, " + whenOf(m) + "."], "See the details", thread) };
    case "after":
      // Each button opens the booking with that answer picked. Nothing is saved until the parent saves it there.
      return { to, subject: "How did it go with " + about + "?",
        html: page(site, ["Would you hire " + sitter + " again?"], "Yes", thread + "?again=yes", "", ["No", thread + "?again=no"]) };
    case "change":
      return { to, subject: subjectFrom + " would like to change " + about + "'s booking",
        html: page(site, [from + " would like to change when " + sitter + " babysits.", "Old: " + whenOf(m) + "<br>New: " + whenOf(m.change || {}), "Accept by " + untilOf(m) + ", or the booking is canceled."], "View the change", thread) };
    case "changed":
      return { to, subject: about + "'s booking has a new date or time",
        html: page(site, [m.asked ? from + " changed their request for " + sitter + ". It is now for " + whenOf(m) + "." : from + " agreed. " + sitter + " will now babysit on " + whenOf(m) + "."], m.asked ? "View the request" : "See the details", thread) };
    case "change_no":
      return { to, subject: about + "'s booking is canceled",
        html: page(site, [from + " cannot make the new date or time, so the booking is canceled.", "Old: " + whenOf(m) + "<br>New: " + whenOf(m.change || {})], "See the details", thread) };
    case "lapsed":
      return { to, subject: about + "'s booking is canceled",
        html: page(site, [(m.mine ? from + " did not answer" : "You did not answer " + from) + " about the new date or time by " + untilOf(m) + ", so the booking is canceled.", "Old: " + whenOf(m) + "<br>New: " + whenOf(m.change || {})], "See the details", thread) };
    case "left":
      return { to, subject: about + "'s booking is canceled",
        html: page(site, [from + " deleted their account. " + sitter + " will not babysit on " + whenOf(m) + (m.repeats ? ", or on any later date you had planned" : "") + "."], "Open Bookings", "/bookings") };
    case "message":
      return { to, subject: subjectFrom + " sent a message" + (sitter ? " about " + about : ""),
        html: page(site, [from + " sent you a message" + (sitter ? " about " + sitter : "") + "."], "Read the message", "/messages/" + encodeURIComponent(String(m.from_id || ""))) };
    case "looks":
      return { to, subject: subjectFrom + " has looked at a lot of students today",
        html: page(site, [from + " opened 200 lists and pages today, the most allowed. If you do not know why, suspend their account."], "Open Admin", "/admin/people") };
    case "report": {
      const b = m.booking;
      const s = m.student;
      return { to, subject: subjectFrom + " reported a concern" + (s ? " about " + oneLine(s.name, 40) : m.about ? " about " + oneLine(m.about.name, 80) : ""),
        html: page(site, [who(site, { id: m.from_id, name: m.from }) + " reported a concern.",
          s ? "About: " + (s.id ? at(site, "/sitters/" + encodeURIComponent(s.id), esc(oneLine(s.name, 40))) : esc(oneLine(s.name, 40))) + "<br>Parent: " + who(site, s.parent) : m.about && "About: " + who(site, m.about),
          b && "Booking: " + esc(oneLine(b.sitter, 40)) + " for " + who(site, b.hirer) + "<br>" + whenOf(b) + "<br>" + (STANDS[b.status] || "") + "<br>" + esc(oneLine(b.sitter, 40)) + "'s parent: " + who(site, b.parent)].filter(Boolean),
        "Read the report", "/admin/reports") };
    }
    case "school": {
      const town = esc(oneLine(m.city, 80)) + ", " + esc(oneLine(m.state, 2)) + " " + esc(oneLine(m.zip, 5));
      return { to, subject: subjectFrom + " would like to add " + school,
        html: page(site, [who(site, { id: m.from_id, name: m.from }) + " would like to add a school.",
          "<strong>" + esc(school) + "</strong><br>" + town + '<br><a href="https://www.google.com/maps/search/?api=1&amp;query=' + encodeURIComponent([school, oneLine(m.city, 80), oneLine(m.state, 2), oneLine(m.zip, 5)].join(" ")) + '" style="color:#0b7a6e">Find it on a map</a>'], "Approve or decline", "/admin/schools") };
    }
    case "digest": {
      const n = m.new || {};
      const open = m.open || {};
      const list = (rows) => rows.filter(([k]) => k > 0).map(([k, one, many]) => k + " " + (Number(k) === 1 ? one : many)).join("<br>");
      const news = list([[n.waiting, "parent joined the waitlist", "parents joined the waitlist"], [n.members, "new member", "new members"], [n.sitters, "student listed", "students listed"], [n.schools, "school added", "schools added"],
        [n.requests, "booking request", "booking requests"], [n.booked, "booking accepted", "bookings accepted"], [n.reports, "concern reported", "concerns reported"]]);
      const waits = list([[open.waiting, "parent to approve", "parents to approve"], [open.schools, "school to approve", "schools to approve"], [open.reports, "report to read", "reports to read"]]);
      const waitlist = (m.who || []).map((w) => esc(oneLine(w.name, 80)) + (w.school ? ", " + esc(oneLine(w.school, 120)) : "")).join("<br>");
      return { to, subject: { daily: "Daily", weekly: "Weekly", monthly: "Monthly" }[m.period] + " summary",
        html: page(site, ["<strong>" + { daily: "New since the last summary", weekly: "The past week", monthly: "The past month" }[m.period] + "</strong><br>" + (news || "Nothing new"),
          waitlist && "<strong>On the waitlist</strong><br>" + waitlist, waits && "<strong>Waiting for you</strong><br>" + waits].filter(Boolean), "Open Admin", "/admin") };
    }
    default:
      return null;
  }
}

async function sendCloudmailin(env, { to, subject, html, plain, headers }) {
  const resp = await fetch("https://api.cloudmailin.com/api/v0.1/" + encodeURIComponent(env.CLOUDMAILIN_USERNAME) + "/messages", {
    method: "POST",
    headers: { Authorization: "Bearer " + env.CLOUDMAILIN_API_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ from: "Student Babysitters <" + env.FROM_EMAIL + ">", to, subject, html, plain,
      headers: Object.fromEntries(Object.entries(headers).map(([k, v]) => [k, [v]])) }),
  });
  if (!resp.ok) throw new Error("CloudMailin answered " + resp.status);
}

/** Sends what a database function asked for. Never throws. */
export async function deliver(env, request, m) {
  if (!m || !mailOn(env)) return;
  const site = new URL(request.url).origin;
  const draft = letter(env, site, m);
  if (!draft || !draft.to.length) return;
  const send = cloudmailinOn(env) ? sendCloudmailin : sendGmail;
  const readers = draft.to.slice(0, 10);
  const keys = (await rpc(env, "sbs_mail_keys", { p_emails: readers })).data;
  const always = ALWAYS.includes(m.kind);
  // Nobody is written to while it is not known whether they stopped, unless it goes to everyone.
  if (!keys && !always) return console.error("An email did not leave (" + m.kind + "): the database could not say who stopped them");
  for (const to of readers) {
    const { token, stopped } = (keys || {})[to.toLowerCase()] || {};
    if (stopped && !always) continue;
    const { subject, html } = letter(env, site, m, token);
    const plain = html.replace(/<a href="([^"]+)"[^>]*>([^<]*)<\/a>/g, "$2: $1").replace(/<\/p>/g, "\n\n").replace(/<br>/g, "\n").replace(/<[^>]+>/g, "").replace(/&nbsp; /g, "\n")
      .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
    // What a mail app's own Unsubscribe button uses.
    const headers = token && !always ? { "List-Unsubscribe": "<" + site + "/unsubscribe/" + token + ">", "List-Unsubscribe-Post": "List-Unsubscribe=One-Click" } : {};
    try {
      await send(env, { to, subject: subject.slice(0, 200), html, plain, headers });
    } catch (e) {
      // An email that does not leave changes nothing else. The reason goes to the Pages log, without the address.
      console.error("An email did not leave (" + m.kind + "): " + String((e && e.message) || e).replace(/[^\s<]+@[^\s>]+/g, "an address"));
    }
  }
}

/** Sends several, each to the second parent on the account too when there is one. */
export async function deliverAll(env, request, mail) {
  const own = (m) => m.to && !["invite", "partner", "signin", "digest"].includes(m.kind);
  const emails = [...new Set(mail.filter(own).map((m) => m.to))];
  const also = emails.length && mailOn(env) ? (await rpc(env, "sbs_also", { p_emails: emails })).data || {} : {};
  // An admin may have turned off this kind.
  for (const m of mail.filter((x) => x.admins)) {
    const r = await rpc(env, "sbs_admins_wanting", { p_emails: superadmins(env), p_key: "admin_" + m.kind });
    if (Array.isArray(r.data)) m.only = r.data;
  }
  await Promise.all(mail.flatMap((m) => [m].concat(own(m) && also[m.to] ? [{ ...m, to: also[m.to] }] : [])).map((m) => deliver(env, request, m)));
}

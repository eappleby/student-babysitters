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

// Names go in emails that carry the site's own name, so nothing in one may be, or turn into, a link. What starts as one is taken
// out, and a dot inside a word gets a space after it, which leaves a name like Mary St.James whole and evil.com no longer an address.
const LINK = /(?:https?:|www[.\u3002\uff0e\uff61])\S*/gi;
const oneLine = (s, n) => String(s == null ? "" : s).replace(/[\u0000-\u001f\u007f\u00ad\u200b-\u200f\u2028-\u202e\u2060-\u2069]+/g, " ").replace(/[<>@]/g, "").replace(LINK, "")
  .replace(/[.\u3002\uff0e\uff61](?=[\p{L}\p{N}-]{2})/gu, ". ").replace(/ +/g, " ").trim().slice(0, n);

/** A link in a line of text. label is already safe. */
const at = (site, path, label) => '<a href="' + esc(site + path) + '" style="color:#0b7a6e">' + label + "</a>";
/** A parent's name in an email to an admin, linked to their page in Admin. */
const who = (site, p) => { const name = esc(oneLine((p || {}).name, 80)) || "A parent"; return p && p.id ? at(site, "/admin/parents/" + encodeURIComponent(p.id), name) : name; };
const STANDS = { sent: "Not answered yet", accepted: "Accepted", declined: "Declined", canceled: "Canceled" };
// What the grown-up is to the student, when not a parent, and whose profile it is.
const KIN = { guardian: "guardian", grandmother: "grandmother", grandfather: "grandfather", aunt: "aunt", uncle: "uncle" };
const THEIR = { she: "her", he: "his", they: "their" };
const button = (site, label, path, plain) => '<a href="' + esc(site + path) + '" style="display:inline-block;background:' + (plain ? "#ffffff;color:#0b7a6e" : "#0b7a6e;color:#ffffff") + ';border:2px solid #0b7a6e;text-decoration:none;font-size:16px;line-height:20px;font-weight:700;padding:12px 24px;border-radius:10px">' + esc(label) + "</a>";
const table = (style, rows) => '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="border-collapse:separate;' + style + '">' + rows + "</table>";
const circle = (size, gap, drop) => '<span style="display:inline-block;width:' + size + "px;height:" + size + "px;border-radius:50%;background:#ffffff;margin-right:" + gap + 'px;vertical-align:-' + drop + 'px"></span>';
/** Facts as rows, a name and what it is. Each value is already safe. */
const facts = (rows) => table("margin:8px 0 24px;border-top:1px solid #e2e7eb", rows.filter(([, v]) => v || v === 0).map(([k, v]) => '<tr><td width="34%" valign="top" style="padding:12px 16px 12px 0;border-bottom:1px solid #e2e7eb;color:#55636f">' + k + '</td><td valign="top" style="padding:12px 0;border-bottom:1px solid #e2e7eb;font-weight:700">' + v + "</td></tr>").join(""));

/**
 * The whole email: the site's name on a teal band, a white card with a
 * title, the body and a button or two, and the foot under it. The body is
 * lines of text and lists of facts, in order. It is tables with the styles
 * on each part, which is what mail apps read, and has no pictures, which
 * many of them hide.
 */
function page(site, title, body, label, path, { under = "", second = null } = {}) {
  return '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="light"></head><body style="margin:0;padding:0;background:#eef2f4">' +
    table("background:#eef2f4;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:16px;line-height:24px;color:#22303c", '<tr><td align="center" style="padding:32px 12px">' +
      table("max-width:600px;text-align:left", '<tr><td bgcolor="#0b7a6e" style="background:#0b7a6e;border-radius:16px 16px 0 0;padding:20px 28px"><a href="' + esc(site) + '/" style="color:#ffffff;text-decoration:none;font-size:20px;line-height:28px;font-weight:700">' + circle(18, 3, 2) + circle(10, 10, 5) + "Student Babysitters</a></td></tr>" +
        '<tr><td bgcolor="#ffffff" style="background:#ffffff;border-radius:0 0 16px 16px;padding:32px 28px 36px"><h1 style="margin:0 0 16px;font-size:26px;line-height:32px;font-weight:800">' + title + "</h1>" +
        body.filter(Boolean).map((b) => (Array.isArray(b) ? facts(b) : '<p style="margin:0 0 16px">' + b + "</p>")).join("") +
        '<p style="margin:24px 0 0">' + button(site, label, path) + (second ? "&nbsp; " + button(site, second[0], second[1], true) : "") + "</p>" + (under ? '<p style="margin:24px 0 0;color:#55636f">' + under + "</p>" : "") + "</td></tr>" +
        FOOT) + "</td></tr>") + "</body></html>";
}
// Where letter() puts the foot, which differs by who reads it.
const FOOT = "<!--foot-->";

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const clock = (t) => { const [h, m] = String(t).split(":").map(Number); return (h % 12 || 12) + (m ? ":" + String(m).padStart(2, "0") : "") + (h < 12 ? " AM" : " PM"); };
/** The date of a sit, such as Tuesday, December 29. */
function dateOf(m) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(m.day || "")) return "";
  const [y, mo, d] = m.day.split("-").map(Number);
  return DAYS[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()] + ", " + MONTHS[mo - 1] + " " + d;
}
/** From one time to another: 6-9:30 PM, or 11 AM-2 PM. The site's fmtHoursOf() writes the same. */
const timeOf = (m) => {
  if (!m.start || !m.end) return "";
  const [a, b] = [clock(m.start), clock(m.end)];
  return (a.slice(-2) === b.slice(-2) && m.start < m.end ? a.slice(0, -3) : a) + "-" + b;
};
/** Both, such as Tuesday, December 29, 6-9:30 PM. */
const whenOf = (m) => [dateOf(m), dateOf(m) && timeOf(m)].filter(Boolean).join(", ");

/** When a change has to be answered by, such as Friday, January 8, 4 PM. */
function untilOf(m) {
  const [day, at] = String((m.change || {}).until || "").split(" ");
  return whenOf({ day }) + (at ? ", " + clock(at) : "");
}

// The address is put in the form for whoever opens this. After a # it is never sent to a server or kept in a log.
const fill = (m) => "#email=" + encodeURIComponent(String(m.to || ""));

// What a question on the contact page may be about. TOPICS in app.js says the same.
const TOPICS = { hiring: "Finding a babysitter", student: "My student babysits", account: "Joining or my account", safety: "A safety concern", press: "Schools, press or partnerships", other: "Something else" };

// Sent whatever someone stopped: what they asked for, and what changes a booking or an account they have.
const ALWAYS = ["signin", "let_in", "question", "change", "change_no", "lapsed", "canceled", "left", "site_message", "site_canceled", "site_moved"];
// To someone with no account, on another parent's word, about the site itself.
const promotes = (m) => m.kind === "invite" || (m.kind === "referral" && !!m.joins);

/** The subject, body and recipients for what a database function asked to have sent. token is the reader's, for the link that stops emails. */
export function letter(env, site, m, token) {
  const l = write(env, site, m);
  if (!l) return null;
  const link = (path, label) => '<a href="' + esc(site + path) + '" style="color:#55636f">' + label + "</a>";
  const member = !promotes(m) && !["partner", "signin", "let_in"].includes(m.kind);
  const foot = [promotes(m) && (esc(oneLine(m.from, 80)) || "A parent") + " asked us to send you this promotional email.",
    [(member || !token) && link("/emails", "Email settings"), token && link("/unsubscribe/" + encodeURIComponent(token), "Unsubscribe")].filter(Boolean).join(" &nbsp; "),
    ["On The Vine Media, LLC", esc(oneLine(env.MAIL_ADDRESS, 200))].filter(Boolean).join(", ")].filter(Boolean);
  l.html = l.html.replace(FOOT, () => '<tr><td style="padding:20px 28px 0;font-size:14px;line-height:22px;color:#55636f">' + foot.map((f) => '<p style="margin:0 0 4px">' + f + "</p>").join("") + "</td></tr>");
  return l;
}

function write(env, site, m) {
  const name = (s, n) => esc(oneLine(s, n));
  const from = name(m.from, 80) || "A parent";
  const sitter = name(m.sitter, 40);
  const to = m.admins ? m.only || superadmins(env) : [String(m.to || "")].filter(Boolean);
  const subjectFrom = oneLine(m.from, 80) || "A parent";
  const about = oneLine(m.sitter, 40);
  const given = from === "A parent" ? "them" : from.split(" ")[0];
  const school = oneLine(m.school, 120);
  const thread = "/bookings/" + encodeURIComponent(String(m.id || ""));
  const when = [["Date", dateOf(m) + (m.more > 0 ? ", and " + m.more + " more " + (m.more === 1 ? "date" : "dates") : "")], ["Time", timeOf(m)]];
  const both = (x) => [dateOf(x), timeOf(x)].filter(Boolean).join("<br>");
  const moved = [["Old", both(m)], ["New", both(m.change || {})]];
  // The title says what the subject does, unless a title is given.
  // Someone not named yet is the 10th grader's parent, which may begin a sentence.
  const cap = (x) => (typeof x === "string" ? x.charAt(0).toUpperCase() + x.slice(1) : x);
  const mail = (subject, body, label, path, { title, ...more } = {}) => ({ to, subject: cap(subject), html: page(site, cap(title || esc(subject)), body.map(cap), label, path, more) });
  switch (m.kind) {
    case "invite":
      return mail(subjectFrom + " invited you to Student Babysitters", [from + " is on Student Babysitters, where parents find babysitters through other parents they know, and invited you to join.", "The babysitters are students in 6th to 12th grade. Their parents make their pages, answer every request and write every message. You can look for a babysitter, or list a student of your own."], "Join", "/login" + fill(m));
    case "let_in":
      return mail("Your spot on Student Babysitters is ready!", ["Hi " + (name(m.name, 80).split(" ")[0] || "there") + ",",
        "Thank you for asking to join Student Babysitters, where parents find babysitters and mother's helpers through other parents they know. We're excited to welcome you to the community!",
        "Your spot is saved for 14 days. After that, it goes to the next family, and you go back on the waitlist."], "Set up my account", "/login" + fill(m), { under: "Questions? Just reply to this email.<br><br>Evan<br>Student Babysitters" });
    // From the contact page. An answer to this email goes to whoever asked. What they wrote is in it, since it is written to the site.
    case "question":
      return { ...mail("Question from " + subjectFrom, [[["From", m.from_id ? who(site, { id: m.from_id, name: m.from }) : from], ["Email", esc(m.email)], ["About", TOPICS[m.topic] || TOPICS.other]], esc(m.text).replace(/\n/g, "<br>")], "Open Admin", "/admin"), replyTo: String(m.email || "") };
    // Someone who asked to join, told to the admins.
    case "join":
      return mail(subjectFrom + " asked to join", [[["Name", from], ["Email", name(m.email, 320)], ["ZIP code", name(m.zip, 5)], ["Wants", { family: "A babysitter", sitter: "Their student to babysit", both: "A babysitter, and their student to babysit" }[m.wants]]]], "Open the waitlist", "/admin/waiting");
    case "partner":
      return mail(subjectFrom + " added you on Student Babysitters", ["You are the second parent on their family's account, so you can find sitters and answer messages together.", "Sign in within 14 days."], "Sign in", "/login" + fill(m));
    case "signin":
      return mail("Sign in to Student Babysitters", ["Your code is:", '<span style="display:inline-block;background:#e2f4f1;color:#075e55;border-radius:10px;padding:14px 20px;font-size:30px;line-height:36px;font-weight:700;letter-spacing:6px">' + esc(m.code) + "</span>", "Or click this button:"],
        "Sign in", "/login?token_hash=" + encodeURIComponent(m.hash), { under: "If you did not ask to sign in, you can ignore this email." });
    case "joined":
      return mail(subjectFrom + " joined from " + about + "'s link", ["You shared a link to " + sitter + "'s page. " + from + " used it to join Student Babysitters, so they can see the page and ask to book " + sitter + ".", "If you know " + given + ", confirm it. If you do not, decline, and they will no longer see the page."], "Confirm or decline", "/notifications");
    case "referral":
      return mail(subjectFrom + " would like a referral for " + about, [sitter + " would like to use " + at(site, "/", "Student Babysitters") + " to find families to babysit for.",
        sitter + "'s " + (KIN[m.parent_is] || "parent") + ", " + from + ", is asking for referrals to help establish " + (THEIR[m.pronouns] || sitter + "'s") + " babysitting profile. Would you write a few words about " + sitter + "?"], "Write a referral",
      "/sitters/" + encodeURIComponent(String(m.id || "")) + "/refer" + (m.joins ? fill(m) : ""));
    case "request":
      return mail(subjectFrom + " would like to hire " + about, [m.stranger && from + " is a parent on Student Babysitters. You have no connection to them yet." + (m.with_adult ? "" : " Before you accept, you say whether you will go along."), when], "View the request", thread);
    case "accepted":
      return mail(about + " can babysit for you", [from + " accepted your request." + (m.with_adult ? " They will come along." : m.said_along ? " " + sitter + " will come without a parent." : ""), when], "See the details", thread);
    case "declined":
      return mail(about + " cannot babysit for you", [from + " declined your request.", when], "See the request", thread);
    case "canceled":
      return mail(subjectFrom + (m.unanswered ? " canceled " + (m.unanswered === "theirs" ? "their" : "your") + " request for " + about : " canceled " + about + "'s booking"), [[["Date", dateOf(m)], ["Time", timeOf(m)]], m.repeats ? "This booking repeats, so check the other dates." : m.more > 0 && "The other dates are canceled too."], "See the details", thread);
    case "remind":
      return mail("Reminder: " + about + " babysits tomorrow", [sitter + " babysits for " + (m.mine ? from : "you") + " tomorrow, " + whenOf(m) + "."], "See the details", thread, { title: sitter + " babysits tomorrow" });
    case "after":
      // Each button opens the booking with that answer picked. Nothing is saved until the parent saves it there.
      if (m.mine) return mail("How did it go with " + subjectFrom + "?", ["Would " + sitter + " babysit for " + from + " again?", "They do not see your answer."], "Yes", thread + "?again=yes", { second: ["No", thread + "?again=no"] });
      return mail("How did it go with " + about + "?", ["Would you hire " + sitter + " again?"], "Yes", thread + "?again=yes", { second: ["No", thread + "?again=no"] });
    case "change":
      return mail(subjectFrom + " would like to change " + about + "'s booking", [moved, "Accept by " + untilOf(m) + ", or the booking is canceled."], "View the change", thread);
    case "changed":
      return mail(about + "'s booking has a new date or time", [m.asked ? from + " changed their request." : from + " agreed.", when], m.asked ? "View the request" : "See the details", thread);
    case "change_no":
      return mail(about + "'s booking is canceled", [from + " cannot make the new date or time, so the booking is canceled.", moved], "See the details", thread);
    case "lapsed":
      return mail(about + "'s booking is canceled", [(m.mine ? from + " did not answer" : "You did not answer " + from) + " about the new date or time by " + untilOf(m) + ", so the booking is canceled.", moved], "See the details", thread);
    case "left":
      return mail(m.unanswered ? "The request for " + about + " is canceled" : about + "'s booking is canceled", [from + " deleted their account.", [["Date", dateOf(m)], ["Time", timeOf(m)]], m.repeats && "Any later date you had planned is canceled too."], "Open Bookings", "/bookings");
    case "message":
      return mail(subjectFrom + " sent a message" + (sitter ? " about " + about : ""), ["We do not put messages in emails. You can read it and reply on Student Babysitters."], "Read the message", "/messages/" + encodeURIComponent(String(m.from_id || "")), { title: from + " sent you a message" + (sitter ? " about " + sitter : "") });
    // What an admin did with a booking, told to both of its parents.
    case "site_canceled":
      return mail(m.unanswered ? "Student Babysitters canceled a request for " + about : "Student Babysitters canceled " + about + "'s booking", ["We canceled this " + (m.unanswered ? "request" : "booking") + ". It was not the other parent.", [["Date", dateOf(m)], ["Time", timeOf(m)]], m.more > 0 && "The other dates are canceled too."], "See the details", thread);
    case "site_moved":
      return mail("Student Babysitters changed " + about + "'s booking", ["We changed the date or time of this booking. It was not the other parent.", [["Old", both(m.was || {})], ["New", both(m)]]], "See the details", thread);
    // From the site itself, about their account or a concern. What it says is read there.
    case "site_message":
      return mail("A message from Student Babysitters", ["We sent you a message. You can read it and reply on Student Babysitters."], "Read the message", "/messages/support");
    case "site_answer":
      return mail(subjectFrom + " answered your message", [from + " wrote back to Student Babysitters."], "Read the message", "/admin/messages/" + encodeURIComponent(String(m.from_id || "")));
    case "claims":
      return mail(subjectFrom + " is new and has added several schools", [[["From", who(site, { id: m.from_id, name: m.from })], ["Schools and groups", (m.schools || []).map((x) => name(x, 120)).join("<br>")]], "They can see the names of parents there. If it looks wrong, suspend their account."], "Open Admin", "/admin/parents/" + encodeURIComponent(String(m.from_id || "")));
    case "looks":
      return mail(subjectFrom + " has looked at a lot of students today", [from + " opened 200 lists and pages today, the most allowed. If you do not know why, suspend their account."], "Open Admin", "/admin/parents/" + encodeURIComponent(String(m.from_id || "")));
    case "report": {
      const b = m.booking;
      const s = m.student;
      const child = s && name(s.name, 40);
      return mail(subjectFrom + " reported a concern" + (s ? " about " + oneLine(s.name, 40) : m.about ? " about " + oneLine(m.about.name, 80) : ""), [[
        ["From", who(site, { id: m.from_id, name: m.from })],
        ["About", s ? at(site, "/admin/sitters/" + encodeURIComponent(s.id), child) : m.about && who(site, m.about)],
        ...(s ? [[child + "'s parent", who(site, s.parent)]] : []),
        ...(b ? [["Booking", name(b.sitter, 40) + " for " + who(site, b.hirer)], ["Date", dateOf(b)], ["Time", timeOf(b)], ["Status", STANDS[b.status]], [name(b.sitter, 40) + "'s parent", who(site, b.parent)]] : [])]],
      "Read the report", "/admin/reports/" + encodeURIComponent(String(m.id || "")));
    }
    case "school":
      return mail(subjectFrom + " added " + school, [[["From", who(site, { id: m.from_id, name: m.from })], [{ faith: "Place of worship", sports: "Sports group", other: "Group" }[m.what] || "School", esc(school)], ["Town", name(m.city, 80) + ", " + name(m.state, 2) + " " + name(m.zip, 5)],
        ["Address", '<a href="https://www.google.com/maps/search/?api=1&amp;query=' + encodeURIComponent([school, oneLine(m.city, 80), oneLine(m.state, 2), oneLine(m.zip, 5)].join(" ")) + '" style="color:#0b7a6e">Find it on a map</a>']]], "Open Schools", "/admin/schools");
    case "digest": {
      const n = m.new || {};
      const open = m.open || {};
      const some = (heading, rows) => { const list = rows.filter(([, v]) => v && v !== "0"); return list.length ? ["<strong>" + heading + "</strong>", list] : []; };
      const news = some({ daily: "New since the last summary", weekly: "The past week", monthly: "The past month" }[m.period], [["New members", n.members], ["Students listed", n.sitters],
        ["Schools added", n.schools], ["Booking requests", n.requests], ["Bookings accepted", n.booked], ["Concerns reported", n.reports]]);
      return mail({ daily: "Daily", weekly: "Weekly", monthly: "Monthly" }[m.period] + " summary", [...(news.length ? news : ["Nothing new."]),
        ...some("New members", (m.who || []).map((w) => [name(w.name, 80), name(w.school, 120) || "No school yet"])),
        ...some("Waiting for you", [["People asking to join", open.joining], ["Reports to read", open.reports]])], "Open Admin", "/admin");
    }
    default:
      return null;
  }
}

/** The same email as plain text, for whoever reads it that way. */
export const plainOf = (html) => html.replace(/<head>.*?<\/head>/, "").replace(/<a href="([^"]+)"[^>]*>([^<]*)<\/a>/g, "$2: $1").replace(/<\/td><td[^>]*>/g, ": ").replace(/<\/(?:p|h1|table)>/g, "\n\n").replace(/<br>|<\/tr>/g, "\n").replace(/<[^>]+>/g, "")
  .replace(/ ?&nbsp; /g, "\n").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, "&").replace(/\n{3,}/g, "\n\n").trim();

async function sendCloudmailin(env, { to, subject, html, plain, headers }) {
  const resp = await fetch("https://api.cloudmailin.com/api/v0.1/" + encodeURIComponent(env.CLOUDMAILIN_USERNAME) + "/messages", {
    method: "POST",
    headers: { Authorization: "Bearer " + env.CLOUDMAILIN_API_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ from: "Student Babysitters <" + env.FROM_EMAIL + ">", to, subject, html, plain,
      headers: Object.fromEntries(Object.entries(headers).map(([k, v]) => [k, [v]])) }),
  });
  if (!resp.ok) throw new Error("CloudMailin answered " + resp.status);
}

/** Sends what a database function asked for. Never throws. Gives back how many left. */
export async function deliver(env, request, m) {
  if (!m || !mailOn(env)) return 0;
  const site = new URL(request.url).origin;
  const draft = letter(env, site, m);
  if (!draft || !draft.to.length) return 0;
  const send = cloudmailinOn(env) ? sendCloudmailin : sendGmail;
  const readers = draft.to.slice(0, 10);
  const keys = (await rpc(env, "sbs_mail_keys", { p_emails: readers })).data;
  const always = ALWAYS.includes(m.kind);
  // Nobody is written to while it is not known whether they stopped, unless it goes to everyone.
  if (!keys && !always) { console.error("An email did not leave (" + m.kind + "): the database could not say who stopped them"); return 0; }
  let sent = 0;
  for (const to of readers) {
    const { token, stopped } = (keys || {})[to.toLowerCase()] || {};
    if (stopped && !always) continue;
    const { subject, html } = letter(env, site, m, token);
    const plain = plainOf(html);
    // What a mail app's own Unsubscribe button uses.
    const headers = token && !always ? { "List-Unsubscribe": "<" + site + "/unsubscribe/" + token + ">", "List-Unsubscribe-Post": "List-Unsubscribe=One-Click" } : {};
    if (draft.replyTo) headers["Reply-To"] = "<" + draft.replyTo + ">";
    try {
      await send(env, { to, subject: subject.slice(0, 200), html, plain, headers });
      sent++;
    } catch (e) {
      // An email that does not leave changes nothing else. The reason goes to the Pages log, without the address.
      console.error("An email did not leave (" + m.kind + "): " + String((e && e.message) || e).replace(/[^\s<]+@[^\s>]+/g, "an address"));
    }
  }
  return sent;
}

// The emails a member may turn off, by the name each has under Emails.
const TURNED_OFF_BY = { request: "requests", accepted: "requests", declined: "requests", changed: "requests", message: "messages", remind: "reminders", after: "after", referral: "referrals", joined: "links" };

/** Sends several, each to the second parent on the account too when there is one. Either may have turned off that kind. */
export async function deliverAll(env, request, mail) {
  const own = (m) => m.to && !["invite", "partner", "signin", "let_in", "digest"].includes(m.kind);
  const emails = [...new Set(mail.filter(own).map((m) => m.to))];
  const members = emails.length && mailOn(env) ? (await rpc(env, "sbs_also", { p_emails: emails })).data : {};
  if (!members) console.error("The database could not say who turned emails off, so only the ones that always go out did");
  const wants = (off, m) => !TURNED_OFF_BY[m.kind] || (!!members && !(off || []).includes(TURNED_OFF_BY[m.kind]));
  // An admin may have turned off this kind. Several schools at once is unusual activity too. A parent's answer always goes out.
  for (const m of mail.filter((x) => x.admins)) {
    const r = await rpc(env, "sbs_admins_wanting", { p_emails: superadmins(env), p_key: "admin_" + (m.kind === "claims" ? "looks" : m.kind) });
    if (Array.isArray(r.data)) m.only = r.data;
  }
  await Promise.all(mail.flatMap((m) => {
    if (!own(m)) return [m];
    const to = (members || {})[m.to] || {};
    return (wants(to.off, m) ? [m] : []).concat(to.also && wants(to.also_off, m) ? [{ ...m, to: to.also }] : []);
  }).map((m) => deliver(env, request, m)));
}

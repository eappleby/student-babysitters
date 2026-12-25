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
// With neither set nothing is sent, and nobody can ask for a sign-in email. `npm run live link` makes a sign-in link without one.

import { superadmins } from "./_auth.js";
import { sendGmail } from "./_gmail.js";

const cloudmailinOn = (env) => !!(env.CLOUDMAILIN_USERNAME && env.CLOUDMAILIN_API_KEY && env.FROM_EMAIL);
export const mailOn = (env) => cloudmailinOn(env) || !!(env.GMAIL_USER && env.GMAIL_APP_PASSWORD);

export function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

const oneLine = (s, n) => String(s == null ? "" : s).replace(/[\r\n]+/g, " ").trim().slice(0, n);

function page(site, lines, label, path) {
  return '<div style="font-family:-apple-system,BlinkMacSystemFont,\'Segoe UI\',Roboto,Helvetica,Arial,sans-serif;font-size:16px;line-height:1.5;color:#22303c;max-width:480px;margin:0 auto;padding:24px 12px">' +
    '<p style="margin:0 0 16px;font-size:18px;font-weight:700">Student Babysitters</p>' +
    lines.map((l) => '<p style="margin:0 0 12px">' + l + "</p>").join("") +
    '<p style="margin:8px 0 0"><a href="' + esc(site + path) + '" style="display:inline-block;background:#0b7a6e;color:#ffffff;text-decoration:none;font-weight:700;padding:12px 20px;border-radius:8px">' + esc(label) + "</a></p></div>";
}

/** The subject, body and recipients for what a database function asked to have sent. */
export function letter(env, site, m) {
  const from = esc(oneLine(m.from, 80)) || "A parent";
  const sitter = esc(oneLine(m.sitter, 40));
  const to = m.admins ? superadmins(env) : [String(m.to || "")].filter(Boolean);
  const subjectFrom = oneLine(m.from, 80) || "A parent";
  const thread = "/requests/" + encodeURIComponent(String(m.id || ""));
  switch (m.kind) {
    case "invite":
      return { to, subject: subjectFrom + " invited you to Student Babysitters",
        html: page(site, [from + " invited you to Student Babysitters, where parents find student babysitters through parents they know.",
          "Sign in with this email address. " + from + " is shown on your page as the person who invited you."], "Sign in", "/login") };
    case "signin":
      return { to, subject: "Sign in to Student Babysitters",
        html: page(site, ["Sign in as " + esc(m.to) + ". Your code is:", '<span style="font-size:28px;font-weight:700;letter-spacing:4px">' + esc(m.code) + "</span>",
          "Enter it on the site, or use this button. Either one works once.", "If you did not ask to sign in, you can ignore this email."],
        "Sign in", "/login?token_hash=" + encodeURIComponent(m.hash)) };
    case "joined":
      return { to, subject: subjectFrom + " joined from " + oneLine(m.sitter, 40) + "'s link",
        html: page(site, [from + " joined from " + sitter + "'s link. Confirm them if you know who they are. Until you do, they cannot see other sitters and you cannot accept a request from them."], "Confirm or decline", "/requests") };
    case "waiting":
      return { to, subject: subjectFrom + " is waiting to join",
        html: page(site, [from + " asked to join Student Babysitters. Approve them only if you know them. Until someone does, they see no students."], "See who is waiting", m.admins ? "/admin/waitlist" : "/requests") };
    case "approved":
      return { to, subject: subjectFrom + " approved you on Student Babysitters",
        html: page(site, [from + " approved you, so you can now see students and ask their parents. " + from + "'s name is on your page."], "Open Student Babysitters", "/sitters") };
    case "offer":
      return { to, subject: subjectFrom + " offered to lead " + oneLine(m.school, 120),
        html: page(site, [from + " offered to approve parents from " + esc(oneLine(m.school, 120)) + "."], "Open Admin", "/admin/waitlist") };
    case "lead":
      return { to, subject: "You are a lead for " + oneLine(m.school, 120),
        html: page(site, [from + " made you a lead for " + esc(oneLine(m.school, 120)) + ". You will hear when a parent from the school asks to join.",
          "Approve only people you know. Your name goes on their page. Leave anyone else waiting."], "See who is waiting", "/requests") };
    case "referral":
      return { to, subject: subjectFrom + " asked you for a referral for " + oneLine(m.sitter, 40),
        html: page(site, [from + " asked you to write a few words about " + sitter + ", who babysits."].concat(m.joins
          ? ["Sign in with this email address. " + from + " is shown on your page as the person who invited you."] : []),
        "Write a referral", "/sitters/" + encodeURIComponent(String(m.id || "")) + "/refer") };
    case "request":
      return { to, subject: subjectFrom + " asked about " + oneLine(m.sitter, 40),
        html: page(site, [from + " sent you a request about " + sitter + "."], "Open the request", thread) };
    case "accepted":
    case "declined":
      return { to, subject: subjectFrom + " " + m.kind + " your request for " + oneLine(m.sitter, 40),
        html: page(site, [from + " " + m.kind + " your request for " + sitter + "."], "Open the request", thread) };
    case "canceled":
      return { to, subject: subjectFrom + " canceled the request for " + oneLine(m.sitter, 40),
        html: page(site, [from + " canceled the request for " + sitter + "."], "Open the request", thread) };
    case "message":
      return { to, subject: subjectFrom + " sent a message" + (sitter ? " about " + oneLine(m.sitter, 40) : ""),
        html: page(site, [from + " sent you a message" + (sitter ? " about " + sitter : "") + "."], "Read it", thread) };
    case "report":
      return { to, subject: "A report from " + subjectFrom,
        html: page(site, [from + " reported a concern."], "Open Admin", "/admin/reports") };
    case "school":
      return { to, subject: "School request: " + oneLine(m.school, 120),
        html: page(site, [from + " asked for " + esc(oneLine(m.school, 120)) + " to be added."], "Open Admin", "/admin/schools") };
    default:
      return null;
  }
}

async function sendCloudmailin(env, { to, subject, html, plain }) {
  const resp = await fetch("https://api.cloudmailin.com/api/v0.1/" + encodeURIComponent(env.CLOUDMAILIN_USERNAME) + "/messages", {
    method: "POST",
    headers: { Authorization: "Bearer " + env.CLOUDMAILIN_API_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ from: "Student Babysitters <" + env.FROM_EMAIL + ">", to, subject, html, plain }),
  });
  if (!resp.ok) throw new Error("CloudMailin answered " + resp.status);
}

/** Sends what a database function asked for. Never throws. Returns how many left. */
export async function deliver(env, request, m) {
  if (!m || !mailOn(env)) return 0;
  const l = letter(env, new URL(request.url).origin, m);
  if (!l) return 0;
  const send = cloudmailinOn(env) ? sendCloudmailin : sendGmail;
  const plain = l.html.replace(/<a href="([^"]+)"[^>]*>([^<]*)<\/a>/g, "$2: $1").replace(/<\/p>/g, "\n\n").replace(/<[^>]+>/g, "")
    .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
  let sent = 0;
  for (const to of l.to.slice(0, 10)) {
    try {
      await send(env, { to, subject: l.subject.slice(0, 200), html: l.html, plain });
      sent++;
    } catch (e) {
      // An email that does not leave changes nothing else. The reason goes to the Pages log, without the address.
      console.error("An email did not leave (" + m.kind + "): " + String((e && e.message) || e).replace(/[^\s<]+@[^\s>]+/g, "an address"));
    }
  }
  return sent;
}

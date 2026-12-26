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

/** lines, then a button, then an optional line under it. */
function page(site, lines, label, path, under = "") {
  return '<div style="font-family:-apple-system,BlinkMacSystemFont,\'Segoe UI\',Roboto,Helvetica,Arial,sans-serif;font-size:16px;line-height:1.5;color:#22303c;max-width:480px;margin:0 auto;padding:24px 12px">' +
    '<p style="margin:0 0 16px;font-size:18px;font-weight:700">Student Babysitters</p>' +
    lines.map((l) => '<p style="margin:0 0 12px">' + l + "</p>").join("") +
    '<p style="margin:8px 0 0"><a href="' + esc(site + path) + '" style="display:inline-block;background:#0b7a6e;color:#ffffff;text-decoration:none;font-weight:700;padding:12px 20px;border-radius:8px">' + esc(label) + "</a></p>" + (under ? '<p style="margin:16px 0 0">' + under + "</p>" : "") + "</div>";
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

/** The first date of a sit, and how many more there are when it repeats. */
const datesOf = (m) => whenOf(m) + (m.more > 0 ? ", and " + m.more + " more " + (m.more === 1 ? "date" : "dates") : "");
// The address is put in the form for whoever opens this. After a # it is never sent to a server or kept in a log.
const fill = (m) => "#email=" + encodeURIComponent(String(m.to || ""));

/** The subject, body and recipients for what a database function asked to have sent. */
export function letter(env, site, m) {
  const from = esc(oneLine(m.from, 80)) || "A parent";
  const sitter = esc(oneLine(m.sitter, 40));
  const to = m.admins ? superadmins(env) : [String(m.to || "")].filter(Boolean);
  const subjectFrom = oneLine(m.from, 80) || "A parent";
  const about = oneLine(m.sitter, 40);
  const school = oneLine(m.school, 120);
  const thread = "/requests/" + encodeURIComponent(String(m.id || ""));
  switch (m.kind) {
    case "invite":
      return { to, subject: subjectFrom + " invited you to Student Babysitters",
        html: page(site, [from + " invited you to Student Babysitters, where parents find student babysitters through parents they know."], "Sign in", "/login" + fill(m)) };
    case "partner":
      return { to, subject: subjectFrom + " added you on Student Babysitters",
        html: page(site, [from + " added you as the second parent on their family's account, so you can find sitters and answer messages together."], "Sign in", "/login" + fill(m)) };
    case "signin":
      return { to, subject: "Sign in to Student Babysitters",
        html: page(site, ["Your code is:", '<span style="font-size:28px;font-weight:700;letter-spacing:4px">' + esc(m.code) + "</span>", "Or click this button:"],
        "Sign in", "/login?token_hash=" + encodeURIComponent(m.hash), "If you did not ask to sign in, you can ignore this email.") };
    case "joined":
      return { to, subject: "Do you know " + subjectFrom + "?",
        html: page(site, [from + " signed up from the link you shared for " + sitter + ". Do you know them?", "If you do, confirm them so they can hire " + sitter + ". If not, decline."], "Confirm or decline", "/requests") };
    case "waiting":
      return { to, subject: "Do you know " + subjectFrom + "?",
        html: page(site, [from + " would like to join Student Babysitters." + (school ? " They say they are a parent at " + esc(school) + "." : "") + " Do you know them?",
          m.admins ? "Nobody approves parents for their school yet, so this came to you. Approve them only if you know them." : "You approve parents for this school. If you know them, approve them. If not, leave them waiting."], "See who is waiting", m.admins ? "/admin/waitlist" : "/requests") };
    case "approved":
      return { to, subject: "Your account is approved",
        html: page(site, [from + " approved your account. " + (m.role === "sitter" ? "Other families can now find the students you list." : "You can now find a babysitter.")],
        m.role === "sitter" ? "Open your page" : "Find a babysitter", m.role === "sitter" ? "/family" : "/sitters") };
    case "offer":
      return { to, subject: subjectFrom + " would like to approve parents for " + school,
        html: page(site, [from + " would like to approve parents from " + esc(school) + "."], "Accept or decline", "/admin/waitlist") };
    case "lead":
      return { to, subject: "You can now approve parents from " + school,
        html: page(site, [from + " chose you to approve parents from " + esc(school) + ". You will get an email when one would like to join.",
          "Approve only parents you know. Your name is shown on the page of each one you approve."], "See who is waiting", "/requests") };
    case "referral":
      return { to, subject: subjectFrom + " would like a referral for " + about,
        html: page(site, [from + " would like you to write a few words about " + sitter + ", who babysits."], "Write a referral",
        "/sitters/" + encodeURIComponent(String(m.id || "")) + "/refer" + (m.joins ? fill(m) : "")) };
    case "request":
      return { to, subject: subjectFrom + " would like to hire " + about,
        html: page(site, [from + " would like to hire " + sitter + " to babysit on " + datesOf(m) + "."], "Accept or decline", thread) };
    case "accepted":
      return { to, subject: about + " can babysit for you",
        html: page(site, [from + " accepted your request. " + sitter + " will babysit on " + datesOf(m) + "."], "See the details", thread) };
    case "declined":
      return { to, subject: about + " cannot babysit for you",
        html: page(site, [from + " declined your request for " + datesOf(m) + "."], "See the request", thread) };
    case "canceled":
      return { to, subject: subjectFrom + " canceled " + about + "'s sit",
        html: page(site, [from + " canceled. " + sitter + " will not babysit on " + whenOf(m) + "."].concat(m.repeats ? ["This sit repeats, so check the other dates."] : []), "See the details", thread) };
    case "remind":
      return { to, subject: "Tomorrow: " + about + " babysits",
        html: page(site, [sitter + " babysits for " + (m.mine ? from : "you") + " tomorrow, " + whenOf(m) + ".",
          m.mine ? "Check the address and what the family wants " + sitter + " to know." : "Make sure the address and what " + sitter + " needs to know are right. " + from + " is the parent to call."], "See the details", thread) };
    case "after":
      return { to, subject: "How did it go with " + about + "?",
        html: page(site, ["Would you hire " + sitter + " again? A yes counts on " + sitter + "'s page."], "Answer", thread) };
    case "change":
      return { to, subject: subjectFrom + " would like to change " + about + "'s sit",
        html: page(site, [from + " would like to change when " + sitter + " babysits.", "Now: " + whenOf(m) + "<br>New: " + whenOf(m.change || {}), "Nothing changes unless you agree."], "Agree or keep it", thread) };
    case "changed":
      return { to, subject: about + "'s sit has a new date or time",
        html: page(site, [m.asked ? from + " changed their request for " + sitter + ". It is now for " + whenOf(m) + "." : from + " agreed. " + sitter + " will now babysit on " + whenOf(m) + "."], m.asked ? "Accept or decline" : "See the details", thread) };
    case "kept":
      return { to, subject: subjectFrom + " cannot change " + about + "'s sit",
        html: page(site, [from + " cannot make the change. " + sitter + " will still babysit on " + whenOf(m) + "."], "See the details", thread) };
    case "left":
      return { to, subject: about + "'s sit is canceled",
        html: page(site, [from + " deleted their account. " + sitter + " will not babysit on " + whenOf(m) + (m.repeats ? ", or on any later date you had planned" : "") + "."], "Open Messages", "/requests") };
    case "message":
      return { to, subject: subjectFrom + " sent a message" + (sitter ? " about " + about : ""),
        html: page(site, [from + " sent you a message" + (sitter ? " about " + sitter : "") + "."], "Read the message", thread) };
    case "looks":
      return { to, subject: subjectFrom + " has looked at a lot of students today",
        html: page(site, [from + " opened 200 lists and pages today, the most allowed. If you do not know why, suspend their account."], "Open Admin", "/admin/people") };
    case "report":
      return { to, subject: subjectFrom + " reported a concern",
        html: page(site, [from + " reported a concern."], "Read the report", "/admin/reports") };
    case "school":
      return { to, subject: subjectFrom + " would like to add " + school,
        html: page(site, [from + " would like to add " + esc(school) + "."], "Approve or decline", "/admin/schools") };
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
  const plain = l.html.replace(/<a href="([^"]+)"[^>]*>([^<]*)<\/a>/g, "$2: $1").replace(/<\/p>/g, "\n\n").replace(/<br>/g, "\n").replace(/<[^>]+>/g, "")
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

/** Sends several, each to the second parent on the account too when there is one. */
export async function deliverAll(env, request, mail) {
  const own = (m) => m.to && !["invite", "partner", "signin"].includes(m.kind);
  const emails = [...new Set(mail.filter(own).map((m) => m.to))];
  const also = emails.length && mailOn(env) ? (await rpc(env, "sbs_also", { p_emails: emails })).data || {} : {};
  await Promise.all(mail.flatMap((m) => [m].concat(own(m) && also[m.to] ? [{ ...m, to: also[m.to] }] : [])).map((m) => deliver(env, request, m)));
}

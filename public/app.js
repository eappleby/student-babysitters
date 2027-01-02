// Student Babysitters. The whole front end, with no framework and no build step.
//
// The page talks only to its own site: /auth for the login and /api/<action>
// for everything else. It holds no keys and never names an account to act
// as. Everything that reaches innerHTML passes through esc() first.

(() => {
"use strict";

const main = document.getElementById("main");
const nav = document.getElementById("nav");
const toastBox = document.getElementById("toast");
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

// q is the search a parent last ran: where, when and who. The sitter's page
// picks it up. f is the filters over its results.
/** What the pages keep for whoever is signed in. It starts over with each who signs in. */
const nothingKept = () => ({
  q: { where: "", day: "", start: "", end: "", touched: false, who: { infant: 0, toddler: 0, preschool: 0, school: 0, older: 0 } },
  // Whose bookings are listed, how far each list is scrolled, and the notifications not opened yet.
  who: "", scrolled: {}, fresh: new Set(),
  // A question being written on the contact page, as { v, step }, and one searched for under Help.
  asking: null, helping: "",
  // The search open over a list, as { name, text }, and what closes it.
  find: null, unfind: null, free: null,
  // The parents, and an admin's list, being gone through one after another, and the dates of Overview.
  parents: null, found: null, kept: null, range: null,
  f: noFilters() });
const S = { me: null, admin: false, turnstile: null, google: false, down: "", signin: null, ...nothingKept() };
let turn = 0;

// Under /demo the same pages run on made up families, and demo.js answers in
// place of the site. BASE goes in front of every address there.
const BASE = /^\/demo(\/|$)/.test(location.pathname) ? "/demo" : "";
const here = () => location.pathname.slice(BASE.length).replace(/\/+$/, "") || "/";

// Sitting alone is what a babysitter does, so it is named only where kinds are chosen between.
const LEVEL = { sitter: "Babysitter", helper: "Mother's Helper", with_adult: "Student + Parent" };
const LEVEL_SAYS = { sitter: "", helper: "A parent is at home. ", with_adult: "Their parent stays. " };
// What the account's owner is to the student.
const PARENT_IS = { mom: "mom", dad: "dad", parent: "parent", guardian: "guardian", grandmother: "grandmother", grandfather: "grandfather", aunt: "aunt", uncle: "uncle" };
const parentOf = (name, is) => name + "'s " + (PARENT_IS[is] || "parent");
const AGE_COLOR = { infant: "butter", toddler: "pink", preschool: "lilac", school: "mint", older: "sky" };
const PRONOUNS = { she: "she/her", he: "he/him", they: "they/them" };
const WHO = { infant: ["Babies", "Under 1"], toddler: ["Toddlers", "Ages 1 and 2"], preschool: ["Preschoolers", "Ages 3 and 4"],
  school: ["Kids", "Ages 5 to 7"], older: ["Older kids", "Ages 8 and up"] };
const LEVEL_TILE = { sitter: "", helper: LEVEL.helper, with_adult: LEVEL.with_adult };
const TRAINING = { course: "Babysitting course", cpr: "CPR", first_aid: "First aid", epinephrine: "Epinephrine" };
const RELATION = { hired: "I hired them", friend: "Family friend", neighbor: "Neighbor", coach: "Coach or teacher", other: "I know the family" };
const STATUS = { sent: "Waiting for an answer", accepted: "Accepted", declined: "Declined", canceled: "Canceled" };
const HELPS = { homework: "Homework", bedtime: "Bedtime", dinner: "Making dinner" };
const COLORS = { sky: "Sky", mint: "Mint", butter: "Butter", peach: "Peach", pink: "Pink", lilac: "Lilac", sand: "Sand", aqua: "Aqua" };
const MILES = [["0.25", "A quarter mile"], ["0.5", "Half a mile"], ["1", "1 mile"], ["2", "2 miles"], ["3", "3 miles"], ["5", "5 miles"], ["10", "10 miles"], ["25", "25 miles"]];
// An id is a 4 letter prefix and a nano id, such as sitr_4fK9mQ2xLb7TnY0c.
const ID = "([a-z]{4}_[0-9A-Za-z]{16})";

// The avatars that stand for sitters, drawn on a plain color their parent
// picks. There are no photos of students.
const INK = "#2a2f36";
const eyes = (y, dx = 14, r = 4) => '<circle cx="' + (60 - dx) + '" cy="' + y + '" r="' + r + '" fill="' + INK + '"/><circle cx="' + (60 + dx) + '" cy="' + y + '" r="' + r + '" fill="' + INK + '"/>';
const smile = (y) => '<path d="M53 ' + y + 'c2 3 5 3 7-1 2 4 5 4 7 1" fill="none" stroke="' + INK + '" stroke-width="2.2" stroke-linecap="round"/>';
const AVATARS = {
  bear: ["Bear", '<circle cx="34" cy="36" r="15" fill="#9a6b4b"/><circle cx="86" cy="36" r="15" fill="#9a6b4b"/><circle cx="34" cy="36" r="7" fill="#e9cfb4"/><circle cx="86" cy="36" r="7" fill="#e9cfb4"/><circle cx="60" cy="66" r="38" fill="#9a6b4b"/><ellipse cx="60" cy="79" rx="17" ry="13" fill="#e9cfb4"/><ellipse cx="60" cy="73" rx="6" ry="4.5" fill="' + INK + '"/>' + smile(81) + eyes(60)],
  cat: ["Cat", '<path d="M26 50 30 14 56 34z" fill="#f0a24a"/><path d="M94 50 90 14 64 34z" fill="#f0a24a"/><path d="M34 40 36 25 47 34z" fill="#f7b9b0"/><path d="M86 40 84 25 73 34z" fill="#f7b9b0"/><ellipse cx="60" cy="68" rx="38" ry="34" fill="#f0a24a"/><ellipse cx="60" cy="81" rx="14" ry="10" fill="#fff"/><path d="M56 74h8l-4 5z" fill="#d9657a"/>' + smile(81) + eyes(62) + '<path d="M20 74h15M21 83l14-3M100 74H85M99 83l-14-3" fill="none" stroke="' + INK + '" stroke-width="1.8" stroke-linecap="round"/>'],
  fox: ["Fox", '<path d="M24 56 26 14 54 36z" fill="#e8743b"/><path d="M96 56 94 14 66 36z" fill="#e8743b"/><path d="M32 42 33 26 45 35z" fill="' + INK + '"/><path d="M88 42 87 26 75 35z" fill="' + INK + '"/><path d="M60 106C40 96 20 78 22 56c2-14 18-24 38-24s36 10 38 24c2 22-18 40-38 50z" fill="#e8743b"/><path d="M60 106C46 99 30 86 26 70c12-2 26 6 34 20 8-14 22-22 34-20-4 16-20 29-34 36z" fill="#fff"/><circle cx="60" cy="99" r="5" fill="' + INK + '"/>' + eyes(60, 15)],
  owl: ["Owl", '<path d="M30 40 28 16 50 30z" fill="#8c6a4f"/><path d="M90 40 92 16 70 30z" fill="#8c6a4f"/><circle cx="60" cy="68" r="38" fill="#8c6a4f"/><ellipse cx="60" cy="90" rx="22" ry="15" fill="#d9c3a5"/><circle cx="44" cy="58" r="16" fill="#fff"/><circle cx="76" cy="58" r="16" fill="#fff"/>' + eyes(58, 16, 7) + '<path d="M53 70h14l-7 11z" fill="#f2a03d"/>'],
  panda: ["Panda", '<circle cx="32" cy="34" r="15" fill="' + INK + '"/><circle cx="88" cy="34" r="15" fill="' + INK + '"/><circle cx="60" cy="66" r="38" fill="#fff"/><ellipse cx="44" cy="60" rx="10" ry="13" transform="rotate(20 44 60)" fill="' + INK + '"/><ellipse cx="76" cy="60" rx="10" ry="13" transform="rotate(-20 76 60)" fill="' + INK + '"/><circle cx="45" cy="59" r="3.5" fill="#fff"/><circle cx="75" cy="59" r="3.5" fill="#fff"/><ellipse cx="60" cy="77" rx="6" ry="4" fill="' + INK + '"/>' + smile(84)],
  rabbit: ["Rabbit", '<ellipse cx="44" cy="32" rx="10" ry="27" fill="#fbf8f3"/><ellipse cx="76" cy="32" rx="10" ry="27" fill="#fbf8f3"/><ellipse cx="44" cy="34" rx="4.5" ry="18" fill="#f7b9b0"/><ellipse cx="76" cy="34" rx="4.5" ry="18" fill="#f7b9b0"/><circle cx="60" cy="76" r="33" fill="#fbf8f3"/><ellipse cx="60" cy="81" rx="5" ry="3.5" fill="#d9657a"/>' + smile(88) + eyes(70) + '<circle cx="38" cy="84" r="5" fill="#f7b9b0"/><circle cx="82" cy="84" r="5" fill="#f7b9b0"/>'],
  frog: ["Frog", '<circle cx="40" cy="42" r="16" fill="#62b867"/><circle cx="80" cy="42" r="16" fill="#62b867"/><ellipse cx="60" cy="72" rx="42" ry="32" fill="#62b867"/><circle cx="40" cy="42" r="9" fill="#fff"/><circle cx="80" cy="42" r="9" fill="#fff"/><circle cx="40" cy="43" r="4.5" fill="' + INK + '"/><circle cx="80" cy="43" r="4.5" fill="' + INK + '"/><path d="M38 78c10 12 34 12 44 0" fill="none" stroke="' + INK + '" stroke-width="2.4" stroke-linecap="round"/><circle cx="30" cy="72" r="5" fill="#f7b9b0"/><circle cx="90" cy="72" r="5" fill="#f7b9b0"/>'],
  penguin: ["Penguin", '<ellipse cx="60" cy="66" rx="38" ry="40" fill="#2f3b4c"/><circle cx="46" cy="60" r="17" fill="#fff"/><circle cx="74" cy="60" r="17" fill="#fff"/><ellipse cx="60" cy="84" rx="24" ry="19" fill="#fff"/>' + eyes(60, 13) + '<path d="M52 70h16l-8 10z" fill="#f2a03d"/><circle cx="38" cy="76" r="4.5" fill="#f7b9b0"/><circle cx="82" cy="76" r="4.5" fill="#f7b9b0"/>'],
  koala: ["Koala", '<circle cx="26" cy="46" r="19" fill="#9aa4ae"/><circle cx="94" cy="46" r="19" fill="#9aa4ae"/><circle cx="26" cy="46" r="10" fill="#e4e8ec"/><circle cx="94" cy="46" r="10" fill="#e4e8ec"/><ellipse cx="60" cy="68" rx="36" ry="34" fill="#9aa4ae"/><ellipse cx="60" cy="72" rx="8" ry="12" fill="#3a4047"/>' + eyes(62, 18) + '<path d="M52 91c4 4 12 4 16 0" fill="none" stroke="' + INK + '" stroke-width="2.2" stroke-linecap="round"/>'],
  lion: ["Lion", '<circle cx="60" cy="64" r="46" fill="#c9772e"/><circle cx="36" cy="40" r="9" fill="#f4bd62"/><circle cx="84" cy="40" r="9" fill="#f4bd62"/><circle cx="60" cy="68" r="30" fill="#f4bd62"/><ellipse cx="60" cy="82" rx="12" ry="9" fill="#fff"/><path d="M55 75h10l-5 6z" fill="#8a4b2a"/>' + smile(83) + eyes(64, 12)],
};
const face = (key) => '<svg viewBox="0 0 120 120" aria-hidden="true" focusable="false">' + (AVATARS[key] || AVATARS.bear)[1] + "</svg>";
const avatar = (s, cls = "") => '<span class="ava bg-' + (COLORS[s.color] ? s.color : "sky") + (cls ? " " + cls : "") + '">' + face(s.avatar) + "</span>";

const ICON = {
  pin: '<path d="M12 21s-6.5-5.7-6.5-10.6a6.5 6.5 0 0 1 13 0C18.5 15.3 12 21 12 21z"/><circle cx="12" cy="10.4" r="2.3"/>',
  sitters: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  bookings: '<rect x="4" y="5.5" width="16" height="14.5" rx="2.5"/><path d="M4 10.5h16M8.5 3.5v4M15.5 3.5v4"/>',
  messages: '<path d="M21 12a8 8 0 0 1-11.8 7L4 20l1.1-4.5A8 8 0 1 1 21 12z"/>',
  family: '<path d="M4 11 12 4l8 7"/><path d="M6 10v10h12V10"/>',
  people: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.9 1.9 6.5 5.5"/><circle cx="17.5" cy="9" r="2.5"/><path d="M17 14.6c2.4.2 4 1.8 4.5 4.4"/>',
  one: '<circle cx="12" cy="8" r="3.5"/><path d="M5 20c.7-4 3.5-6 7-6s6.3 2 7 6"/>',
  filters: '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
  // The handshake is Lucide's (ISC license).
  handshake: '<path d="m11 17 2 2a1 1 0 1 0 3-3"/><path d="m14 14 2.5 2.5a1 1 0 1 0 3-3l-3.88-3.88a3 3 0 0 0-4.24 0l-.88.88a1 1 0 1 1-3-3l2.81-2.81a5.79 5.79 0 0 1 7.06-.87l.47.28a2 2 0 0 0 1.42.25L21 4"/><path d="m21 3 1 11h-2"/><path d="M3 3 2 14l6.5 6.5a1 1 0 1 0 3-3"/><path d="M3 4h8"/>',
  // So are the pencil and the thumbs.
  flag: '<path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"/><path d="M4 22v-7"/>',
  pencil: '<path d="M21.17 6.81a1 1 0 0 0-3.98-3.98L3.84 16.17a2 2 0 0 0-.5.83l-1.32 4.35a.5.5 0 0 0 .62.62l4.35-1.32a2 2 0 0 0 .83-.5z"/><path d="m15 5 4 4"/>',
  up: '<path d="M7 10v12"/><path d="M15 5.88 14 10h5.83a2 2 0 0 1 1.92 2.56l-2.33 8A2 2 0 0 1 17.5 22H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h2.76a2 2 0 0 0 1.79-1.11L12 2a3.13 3.13 0 0 1 3 3.88Z"/>',
  down: '<path d="M17 14V2"/><path d="M9 18.12 10 14H4.17a2 2 0 0 1-1.92-2.56l2.33-8A2 2 0 0 1 6.5 2H20a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-2.76a2 2 0 0 0-1.79 1.11L12 22a3.13 3.13 0 0 1-3-3.88Z"/>',
  schoolhouse: '<path d="M2 21h20M4 21V12l8-5 8 5v9M10 21v-5h4v5M12 7V2h4v3h-4"/>',
  known_mark: '<circle cx="12" cy="12" r="9"/><path d="m8 12.5 2.7 2.7L16 9.5"/>',
  close: '<path d="M6 6l12 12M18 6L6 18"/>',
  minus: '<path d="M6 12h12"/>',
  plus: '<path d="M6 12h12M12 6v12"/>',
  left: '<path d="m14.5 6-6 6 6 6"/>',
  envelope: '<rect x="3.5" y="5.5" width="17" height="13" rx="2"/><path d="m4.5 7.5 7.5 6 7.5-6"/>',
  back: '<path d="M19 12H5M11 6l-6 6 6 6"/>',
  right: '<path d="m9.5 6 6 6-6 6"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  heart: '<path d="M12 20.5s-7.5-4.4-7.5-10A4.3 4.3 0 0 1 12 7.6a4.3 4.3 0 0 1 7.5 2.9c0 5.6-7.5 10-7.5 10z"/>',
  notifications: '<path d="M6 10a6 6 0 0 1 12 0c0 5 2 6.5 2 6.5H4S6 15 6 10z"/><path d="M10 20a2.2 2.2 0 0 0 4 0"/>',
  menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
};
/** How a sitter, or the sitter of a booking, gets home. */
// Whole miles, in a straight line.
const rideSay = (miles) => (miles == null ? "" : miles < 1 ? ", less than a mile" : ", about " + plural(miles, "mile", "miles"));
const getsHome = (s) => (s.level === "with_adult" ? "Comes and goes with their parent" : s.needs_ride ? "Needs a ride home" + rideSay(s.ride) : "Gets home on their own");
const LEVEL_ICON = { sitter: "one", helper: "family", with_adult: "people" };
const icon = (key) => '<svg class="icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">' + ICON[key] + "</svg>";

class Halt extends Error {}

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
const plural = (n, one, many) => n + " " + (Number(n) === 1 ? one : many);
const first = (name) => String(name || "").trim().split(/\s+/)[0] || "them";
const capital = (t) => t.charAt(0).toUpperCase() + t.slice(1);

// ---- dates. Days are YYYY-MM-DD strings, read in local time. ----

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const LONG_MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const pad = (n) => String(n).padStart(2, "0");
const ymd = (d) => d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
const today = () => ymd(new Date());
/** Whether this time on this date has already come. */
const isGone = (day, start) => { const d = new Date(); return day < today() || (day === today() && minsOf(start) <= d.getHours() * 60 + d.getMinutes()); };
/** A date within half a year of today needs no year. */
const nearby = (date) => Math.abs(date - Date.now()) < 183 * 86400000;
function fmtDay(day) {
  if (!day) return "";
  const [y, m, d] = day.split("-").map(Number);
  const date = new Date(y, m - 1, d);
  return MONTHS[m - 1] + " " + d + (nearby(date) ? "" : ", " + y);
}
/** With the day of the week, where a date is agreed to. */
const fmtDate = (day) => (day ? DAYS[dateOf(day).getDay()] + ", " + fmtDay(day) : "");
function fmtTime(hm) {
  if (!hm) return "";
  const [h, m] = hm.split(":").map(Number);
  return (h % 12 || 12) + (m ? ":" + String(m).padStart(2, "0") : "") + (h < 12 ? " AM" : " PM");
}
/** From one time to another: 6-9:30 PM, or 11 AM-2 PM. */
const fmtHoursOf = (start, end) => { const [a, b] = [fmtTime(start), fmtTime(end)]; return (a.slice(-2) === b.slice(-2) && start < end ? a.slice(0, -3) : a) + "-" + b; };
function fmtSpan(r) {
  const t = r.start && r.end ? fmtHoursOf(r.start, r.end) : r.start ? "from " + fmtTime(r.start) : "";
  return [fmtDay(r.day), t].filter(Boolean).join(DOT);
}
const DOT = " \u00b7 ";
/** The same as HTML, with the date darker than the time. */
const whenOf = (r) => { const [day, ...t] = fmtSpan(r).split(DOT); return '<b class="on">' + esc(day) + "</b>" + esc(t.map((x) => DOT + x).join("")); };
function fmtStamp(iso, withTime) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const day = MONTHS[d.getMonth()] + " " + d.getDate() + (nearby(d) ? "" : ", " + d.getFullYear());
  return withTime ? day + ", " + fmtTime(d.getHours() + ":" + d.getMinutes()) : day;
}
/** When something was sent: 3 hours ago within a day, and the date after that. */
function fmtSent(iso) {
  const min = Math.floor((Date.now() - new Date(iso)) / 60000);
  return min < 1 ? "Just now" : min < 60 ? plural(min, "minute", "minutes") + " ago" : min < 1440 ? plural(Math.floor(min / 60), "hour", "hours") + " ago" : fmtStamp(iso);
}
/** The day a message was sent: Today, Yesterday, or its date. */
function fmtSentDay(day) {
  const y = new Date();
  y.setDate(y.getDate() - 1);
  return day === today() ? "Today" : day === ymd(y) ? "Yesterday" : fmtDay(day);
}
function fmtMonth(iso) {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleString("en-US", { month: "long" }) + " " + d.getFullYear();
}
const minsOf = (t) => { const [h, m] = t.split(":").map(Number); return h * 60 + m; };
const clock = (m) => String(Math.floor(m / 60) % 24).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
/** An end by 4 in the morning that is not after its start is the next day's. The database holds to the same. */
const LATEST = "04:00";
const endOf = (start, end) => minsOf(end) + (end <= start && end <= LATEST && start >= "06:00" ? 1440 : 0);
/** Hours from a start to an end, to the quarter hour, or null. */
function hoursBetween(start, end) {
  if (!start || !end) return null;
  const d = endOf(start, end) - minsOf(start);
  return d > 0 ? Math.round(d / 15) / 4 : null;
}
const fmtHours = (h) => (h === 1 ? "1 hour" : h + " hours");
/** What a sitter costs an hour for this many kids. */
const priceFor = (s, kids) => (s.rate || 0) + s.rate_extra * (Math.max(1, Number(kids) || 1) - 1);

// ---- talking to the site ----

async function send(path, body) {
  if (BASE) {
    const { status, data } = await window.studentBabysittersDemo(path, body);
    return { resp: { ok: status < 400, status }, data };
  }
  let resp;
  try {
    resp = await fetch(path, { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body || {}) });
  } catch {
    throw new Error("The site could not be reached. Check your connection.");
  }
  const data = await resp.json().catch(() => null);
  return { resp, data };
}

async function api(action, body) {
  const { resp, data } = await send("/api/" + action, body);
  if (resp.status === 401) {
    S.me = null;
    go("/", true);
    throw new Halt();
  }
  if (/^admin_(set|cancel|move|add|edit|merge|remove)_/.test(action)) S.kept = null;
  if (!resp.ok || !data) throw new Error((data && data.error) || "That could not be done. Try again later.");
  return data;
}

async function loadMe() {
  let resp;
  let data;
  if (BASE) {
    if (!window.studentBabysittersDemo) await loadScript("/demo.js").catch(() => {});
    if (window.studentBabysittersDemo) ({ resp, data } = await send("/auth/me"));
  } else {
    resp = await fetch("/auth/me", { credentials: "same-origin" }).catch(() => null);
    data = resp ? await resp.json().catch(() => null) : null;
  }
  S.me = null;
  S.down = "";
  if (resp && resp.ok && data) {
    S.me = data.me || null;
    S.admin = !!data.admin;
    S.turnstile = data.turnstile || null;
    S.google = !!data.google;
  } else {
    S.down = (data && data.error) || "The site could not be reached. Try again in a minute.";
  }
}

function toast(text) {
  toastBox.textContent = text;
  clearTimeout(toast.t);
  toast.t = setTimeout(() => { toastBox.textContent = ""; }, 5000);
}

// ---- forms and dialogs ----

/** The values of a form. A lone checkbox is true or false, checkboxes that share a name are a list. */
function values(form) {
  const out = {};
  for (const el of form.elements) {
    if (!el.name || el.disabled) continue;
    if (el.type === "checkbox") {
      if (el.dataset.many !== undefined) { (out[el.name] = out[el.name] || []); if (el.checked) out[el.name].push(el.value); }
      else out[el.name] = el.checked;
    } else if (el.type === "radio") {
      if (el.checked) out[el.name] = el.value;
    } else out[el.name] = el.value.trim();
  }
  return out;
}

function busy(form, on) {
  for (const b of $$("button", form)) b.disabled = on;
}

function showError(line, x) {
  line.textContent = x.message;
  line.hidden = false;
  line.focus();
}
/** Runs a form's work, showing what went wrong in its .error line. */
function onSubmit(form, work) {
  const err = $(".error", form);
  // Gives back whether it went well, for whoever sends the form without its button.
  form.send = async () => {
    if (err) err.hidden = true;
    busy(form, true);
    try {
      await work(values(form));
      if (form.clean) form.clean();
      return true;
    } catch (x) {
      if (!(x instanceof Halt) && err) {
        showError(err, x);
      }
      return false;
    } finally {
      busy(form, false);
    }
  };
  form.addEventListener("submit", (e) => { e.preventDefault(); form.send(); });
}

/**
 * Watches a form for changes that are not saved, says so beside its button,
 * and has mayLeave() ask before they are lost. Called once the form is filled.
 */
function watch(form, note = true) {
  let was = "";
  const says = document.createElement("span");
  says.setAttribute("role", "status");
  if (note) $("button[type=submit]", form).after(says);
  const look = () => {
    const on = JSON.stringify(values(form)) !== was;
    if (on === form.hasAttribute("data-unsaved")) return;
    form.toggleAttribute("data-unsaved", on);
    says.innerHTML = on ? '<span class="mark wait">Unsaved changes</span>' : "";
  };
  form.clean = () => { was = JSON.stringify(values(form)); look(); };
  form.clean();
  // After whatever else the change sets off, such as an address filling the city.
  for (const e of ["input", "change", "click"]) form.addEventListener(e, () => setTimeout(look, 0));
}
const unsaved = () => $("form[data-unsaved]", main);

/** Asks what to do with changes that are not saved. Gives back whether to go on. */
function mayLeave() {
  const form = unsaved();
  if (!form) return true;
  return new Promise((resolve) => {
    let then = "stay";
    const d = dialog({ title: "Save your changes?", body: "", submit: "Save", no: "Keep editing",
      left: '<button type="button" class="btn left" id="lose">Don\'t save</button>', work: async () => { then = "save"; } });
    $("#lose", d).addEventListener("click", () => { then = "lose"; d.close(); });
    d.addEventListener("close", async () => {
      if (then === "lose") form.clean();
      resolve(then === "lose" || (then === "save" && await form.send()));
    });
  });
}

function dialog({ title, body, submit, no = "Cancel", left = "", work }) {
  const d = document.createElement("dialog");
  d.className = "dlg";
  d.setAttribute("aria-labelledby", "dlg-title");
  d.innerHTML = '<form method="dialog" novalidate><h2 id="dlg-title">' + esc(title) + "</h2>" + body +
    '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions">' + left +
    '<button type="button" class="btn" data-close>' + esc(no) + '</button><button type="submit" class="btn primary">' + esc(submit) + "</button></div></form>";
  document.body.append(d);
  d.addEventListener("close", () => d.remove());
  $("[data-close]", d).addEventListener("click", () => d.close());
  onSubmit($("form", d), async (v) => {
    await work(v);
    d.close();
  });
  d.showModal();
  return d;
}

/** Asks before something that cannot be undone. title is the short question, in bold, and says is anything more. */
function confirmFirst(title, says, label, no = "Cancel") {
  return new Promise((resolve) => {
    let yes = false;
    const d = dialog({ title, body: says ? "<p>" + esc(says) + "</p>" : "", submit: label, no, work: async () => { yes = true; } });
    d.addEventListener("close", () => resolve(yes));
  });
}

/** One of the things to do with what a page shows: a picture and a word. */
const tool = (pic, label, attrs, cls = "") => '<button type="button" class="btn tool' + cls + '" ' + attrs + ">" + icon(pic) + label + "</button>";
/** A line of a dl.facts. One with nothing to say is left out. value is HTML. */
const fact = (label, value) => (value ? "<dt>" + label + "</dt><dd>" + value + "</dd>" : "");
const field = (label, control, hint) => '<label class="field"><span>' + esc(label) + (hint ? "<small>" + esc(hint) + "</small>" : "") + "</span>" + control + "</label>";
const options = (pairs, chosen) => pairs.map(([v, l]) => '<option value="' + esc(v) + '"' + (String(v) === String(chosen) ? " selected" : "") + ">" + esc(l) + "</option>").join("");
const checks = (legend, name, labels, chosen, cls = "") => '<fieldset class="checks ' + cls + '"><legend>' + esc(legend) + "</legend>" +
  Object.entries(labels).map(([v, l]) => '<label class="check"><input type="checkbox" data-many name="' + name + '" value="' + v + '"' +
    ((chosen || []).includes(v) ? " checked" : "") + "><span>" + esc(l) + "</span></label>").join("") + "</fieldset>";

// ---- pieces shared by several pages ----

const person = (p) => (p ? '<a href="/members/' + esc(p.id) + '">' + esc(p.name || "A parent") + "</a>" : "");
// Two parents may use one browser, so each one's picture has an address of its own to be kept under.
const faceKey = (login) => [...String(login || "")].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7).toString(36);
const gradeOf = (s) => (s.grade > 12 ? "" : s.grade + "th Grade");
const gradeLine = (s) => esc([gradeOf(s), PRONOUNS[s.pronouns], LEVEL_TILE[s.level]].filter(Boolean).join(" \u00b7 "));

// ---- how two families are connected ----

const ordinal = (n) => n + (n % 10 === 1 && n !== 11 ? "st" : n % 10 === 2 && n !== 12 ? "nd" : n % 10 === 3 && n !== 13 ? "rd" : "th");
const gradeName = (g) => (g < 0 ? "Pre-K" : g === 0 ? "Kindergarten" : ordinal(g) + " grade");
/** How many parents at the reader's own school know a family: 10 parents at Cedar Elementary know them. */
const parentsSay = (tie, at = (x) => x) => (tie.parents ? plural(tie.parents.count, "parent", "parents") + " at " + at(tie.parents.school) + (tie.parents.count === 1 ? " knows them" : " know them") : "");
/** Cedar Hill Middle, for Cedar Hill Middle School, and at its shortest Cedar Hill. */
const briefly = (school) => school.replace(/^(\S+ .+) School$/, "$1");
const shortest = (school) => briefly(school).replace(/^(.+) (Elementary|Middle|High)$/, "$1");
const graderOf = (g) => (g < 0 ? "a kid in Pre-K" : g === 0 ? "a kindergartner" : (g === 8 || g === 11 ? "an " : "a ") + ordinal(g) + " grader");
const classSay = (tie) => tie.class.map((c) => "They also have " + graderOf(c.grade) + " at " + c.school);
/** A tile is about the sitter, so there the grade is their sibling's, or their own. */
function siblingSay(s) {
  const sibling = s.tie.class.find((c) => c.grade !== s.grade);
  const c = sibling || s.tie.class[0];
  if (!c) return null;
  // The reader's own kid, by name, and the school, since sitters come from many. Where that does not fit, the school alone.
  const mine = S.me.kids.filter((k) => k.grade === c.grade && k.school && k.school.id === c.school_id).map((k) => k.name);
  const at = shortest(c.school);
  return { long: (sibling ? "Sibling in " : "In ") + (mine.length ? mine.join(" and ") : "your kid") + "'s grade at " + at, short: (sibling ? "Sibling at " : "Goes to ") + at };
}
/** Parents both families know: 2 parents in common. */
const mutualSay = (tie) => (tie.mutual ? plural(tie.mutual, "parent", "parents") + " in common" : "");
/** The ways a family is connected to the reader, the closest first. A grade is only ever what they say. */
const tieLines = (tie, who) => [tie.known ? "You know " + who : tie.says ? who + " says they know you" : "", mutualSay(tie), parentsSay(tie)]
  .concat(classSay(tie)).filter(Boolean);
const knowSays = (on) => (on ? "I know them" : "Know them?");
const knowButton = (p, tie) => '<button type="button" class="btn know" data-know="' + esc(p.id) + '" data-name="' + esc(p.name) + '" aria-pressed="' + tie.known + '" aria-label="' + knowSays(tie.known) + " " + esc(p.name) + '"' + (tie.known && !tie.tapped ? " disabled" : "") + ">" + icon("known_mark") + "<span>" + knowSays(tie.known) + "</span></button>";
const setKnown = (b, on) => { b.setAttribute("aria-pressed", String(on)); b.setAttribute("aria-label", knowSays(on) + " " + b.dataset.name); $("span", b).textContent = knowSays(on); };
// Every button about the same parent changes with it.
const setAll = (key, on) => { for (const b of $$('[data-know="' + key + '"]')) setKnown(b, on); };
// One tap says it and another takes it back. The button changes at once, and changes back if that could not be kept.
document.addEventListener("click", async (e) => {
  const b = e.target.closest && e.target.closest("[data-know]");
  if (!b || b.disabled || b.dataset.busy) return;
  const on = b.getAttribute("aria-pressed") !== "true";
  setAll(b.dataset.know, on);
  b.dataset.busy = "1";
  S.parents = S.found = null;
  try { S.me.unread = (await api("know", { id: b.dataset.know, on })).unread; drawNav(); } catch (x) { setAll(b.dataset.know, !on); if (!(x instanceof Halt)) toast(x.message); }
  delete b.dataset.busy;
  if ($("#mine")) orToast(drawMine());
});

/** How close a family is, from 0 to 5. The closest are listed first. */
const closeness = (s) => (s.tie.known ? 5 : s.tie.mutual ? 4 : s.hired_at ? 3 : s.tie.parents ? 2 : s.tie.class.length ? 1 : 0);
/** How many parents at the reader's own school have hired a sitter: 3 parents at Cedar Hill hired Nora. */
const hiredSay = (s, at = (x) => x) => (s.hired_at ? plural(s.hired_at.count, "parent", "parents") + " at " + at(s.hired_at.school) + " hired " + (s.first_name || "them") : "");
const awaySay = (miles) => (miles < 1 ? "Less than a mile away" : "About " + plural(miles, "mile", "miles") + " away");
/** The one line of a tile that says how the families are connected: how many parents at the reader's school hired the sitter or know the family, or else a grade or how far away. */
function connection(s) {
  if (s.mine) return "";
  // Having hired them says the most. The name on a tile is the student's, and it is their family that is known.
  const n = s.tie.parents;
  const parents = s.hired_at ? { long: hiredSay(s, shortest), short: plural(s.hired_at.count, "parent", "parents") + " hired " + (s.first_name || "them") }
    : n ? { long: plural(n.count, "parent", "parents") + " at " + shortest(n.school) + (n.count === 1 ? " knows" : " know") + " the family", short: plural(n.count, "parent knows", "parents know") + " the family" } : s.tie.mutual && !s.tie.known ? { long: mutualSay(s.tie) } : null;
  const grade = parents || s.tie.known ? null : siblingSay(s);
  // Everyone else is about so far away. A school in common says little more than that.
  const says = parents || grade || (s.away == null ? null : { long: awaySay(s.away) });
  if (!says) return "";
  return '<p class="tile-tie">' + icon(parents ? "handshake" : grade ? "schoolhouse" : "pin") + "<span" + (says.short ? ' data-long="' + esc(says.long) + '" data-short="' + esc(says.short) + '"' : "") + ">" + esc(says.long) + "</span></p>";
}

/** A tile's line that is too long for it is said the short way. */
function fitTies() {
  for (const el of $$(".tile-tie [data-short]")) {
    el.textContent = el.dataset.long;
    if (el.scrollWidth > el.clientWidth) el.textContent = el.dataset.short;
  }
}
window.addEventListener("resize", fitTies);

/** Whether others may see the page, so that sharing it is any use. */
const isShown = (s) => !s.paused && !s.hidden && s.grade <= 12;

function marks(s) {
  const out = [];
  if (s.draft) out.push('<li class="mark wait">Not published yet</li>');
  if (s.grade > 12) out.push('<li class="mark off">Finished 12th grade, so nobody else sees this</li>');
  if (s.paused) out.push('<li class="mark off">Paused</li>');
  if (s.hidden) out.push('<li class="mark off">Hidden by the admin</li>');
  return out.length ? '<ul class="marks">' + out.join("") + "</ul>" : "";
}

/** The heart that saves a sitter. With text it is the button on their page, without it the one on a tile. */
const heart = (s, text) => (s.mine || s.limited ? "" : '<button type="button" class="' + (text ? "btn save" : "heart") + '" data-heart="' + esc(s.id) + '" data-name="' + esc(s.first_name) + '" aria-pressed="' + (s.saved ? "true" : "false") + '"' +
  (text ? ">" + icon("heart") + "<span>" + (s.saved ? "Saved" : "Save") + "</span>" : ' aria-label="Save ' + esc(s.first_name) + '">' + icon("heart")) + "</button>");

/** A student by first name, or as 9th grader to a family with no connection, which is not told whose. */
const calledAs = (s) => (s.limited ? ordinal(s.grade) + " grader" : s.first_name);
/** The other parent in a booking: by first name, or as the 9th grader's parent while they are not named. */
const theirs = (p) => (p.id ? first(p.name) : p.name);

/**
 * A sitter as a tile: the avatar on the left, and beside it the name and
 * grade, what kind of sitter and how many sits, and the price. How the families
 * are connected runs along the bottom. With a search behind it the price is for that many
 * kids, and the total when the search had both times.
 */
function tile(s, { hours = null, kids = 1, day = "" } = {}) {
  const price = s.price != null ? s.price : priceFor(s, kids);
  const kind = s.draft && s.steps && !s.steps.includes("kind") ? "" : LEVEL[s.level];
  return '<li class="tile">' + heart(s) + avatar(s, "small") + '<div class="tile-in">' +
    '<div class="tile-top"><h2><a href="/sitters/' + esc(s.id) + '">' + esc(calledAs(s)) + "</a></h2>" + (s.tie.known ? '<span class="tile-known">' + icon("known_mark") + '<span class="sr">You know this family</span></span>' : "") +
    (gradeOf(s) && !s.limited ? '<span class="tile-grade">' + esc(gradeOf(s)) + "</span>" : "") + "</div>" +
    "<p>" + (kind ? esc(kind) + " \u00b7 " : "") + (s.sits > 0 ? plural(s.sits, "sit", "sits") : '<em class="tile-new">New</em>') + "</p>" +
    '<p class="tile-price">' + (s.rate == null ? "No price yet" : hours ? "$" + esc(s.total) + " total" : "$" + esc(price) + "/hr") + (s.limited && day ? DOT + "Ask if free" : "") + "</p>" +
    marks(s) + "</div>" + connection(s) + "</li>";
}

// One handler for every heart on every page.
document.addEventListener("click", async (e) => {
  const b = e.target.closest && e.target.closest("[data-heart]");
  if (!b || b.disabled) return;
  const on = b.getAttribute("aria-pressed") !== "true";
  b.disabled = true;
  try {
    await api("save", { sitter_id: b.dataset.heart, on });
    b.setAttribute("aria-pressed", on ? "true" : "false");
    if (b.classList.contains("save")) $("span", b).textContent = on ? "Saved" : "Save";
    toast(on ? b.dataset.name + " saved" : b.dataset.name + " removed from Saved");
  } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
  b.disabled = false;
});

/**
 * Offers a list under a field while something is typed. The arrow keys move
 * through it, Enter or a tap takes one, Escape puts it away. The field stays
 * an ordinary one, so whatever is typed can be sent as it is. find(text)
 * gives { list, from }: what to offer, each with its text, and a line of
 * HTML that says where it came from. One that is ruled has a line over it. With min 0 the list opens on its own
 * when the field is entered. taken hears of the one chosen.
 */
let suggestBoxes = 0;
function typeahead(input, { label, words, find, min = 0, wait = 250, taken = () => {} }) {
  const id = "suggest-" + (++suggestBoxes);
  const box = document.createElement("div");
  box.className = "suggest";
  box.innerHTML = '<div class="suggest-in" hidden><ul role="listbox" id="' + id + '" aria-label="' + label + '"></ul><p class="suggest-from"></p></div><p class="sr" role="status"></p>';
  input.closest("label").after(box);
  const pane = $(".suggest-in", box);
  const list = $("ul", box);
  for (const [k, v] of [["role", "combobox"], ["aria-autocomplete", "list"], ["aria-controls", id], ["aria-expanded", "false"]]) input.setAttribute(k, v);
  let found = [];
  let at = -1;
  let timer = 0;
  let asked = 0;
  const shut = () => {
    clearTimeout(timer);
    asked++;
    pane.hidden = true;
    at = -1;
    input.setAttribute("aria-expanded", "false");
    input.removeAttribute("aria-activedescendant");
  };
  const mark = (i) => {
    at = i;
    $$("li", list).forEach((li, n) => { li.setAttribute("aria-selected", n === i ? "true" : "false"); });
    if (i < 0) input.removeAttribute("aria-activedescendant");
    else input.setAttribute("aria-activedescendant", id + "-" + i);
  };
  const take = (i) => {
    const one = found[i];
    input.value = one.text;
    shut();
    taken(one);
    // The page hears of it as typing, and it asks for nothing more.
    input.dispatchEvent(new CustomEvent("input", { bubbles: true, detail: "taken" }));
  };
  const look = (after) => {
    shut();
    const text = input.value.trim();
    if (text.length < min) return;
    const mine = asked;
    timer = setTimeout(async () => {
      const r = await find(text);
      if (mine !== asked || !input.isConnected || document.activeElement !== input) return;
      found = r.list;
      $("[role=status]", box).textContent = found.length ? plural(found.length, ...words) : "";
      if (!found.length || (found.length === 1 && found[0].text === text)) return;
      list.innerHTML = found.map((x, i) => '<li role="option"' + (x.ruled ? ' class="ruled"' : "") + ' id="' + id + "-" + i + '" aria-selected="false">' + esc(x.text) + "</li>").join("");
      $(".suggest-from", box).innerHTML = r.from || "";
      pane.hidden = false;
      input.setAttribute("aria-expanded", "true");
    }, after);
  };
  input.addEventListener("input", (e) => { if (e.detail !== "taken") look(wait); });
  if (!min) {
    input.addEventListener("focus", () => look(0));
    input.addEventListener("click", () => { if (pane.hidden) look(0); });
  }
  input.addEventListener("keydown", (e) => {
    if (pane.hidden) return;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      const n = found.length;
      mark(e.key === "ArrowDown" ? (at + 1) % n : (at <= 0 ? n : at) - 1);
    } else if (e.key === "Enter" && at >= 0) {
      e.preventDefault();
      take(at);
    } else if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      shut();
    }
  });
  // Pressing on the list must not take the focus from the field.
  pane.addEventListener("mousedown", (e) => { if (!e.target.closest("a")) e.preventDefault(); });
  list.addEventListener("click", (e) => { const li = e.target.closest("li"); if (li) take([...list.children].indexOf(li)); });
  // Coming back to the field at once is not leaving it.
  input.addEventListener("blur", () => setTimeout(() => { if (document.activeElement !== input && !box.contains(document.activeElement)) shut(); }, 0));
}

/** Whole addresses, while one is typed. */
const suggestAddresses = (input) => typeahead(input, { label: "Addresses", words: ["address", "addresses"], min: 4, find: async (text) => {
  const r = await send("/api/suggest", { text }).catch(() => null);
  const d = (r && r.resp.ok && r.data) || {};
  return { list: (d.suggestions || []).map((x) => ({ text: x })), from: d.from === "geoapify" ? 'Powered by <a href="https://www.geoapify.com/" target="_blank" rel="noopener">Geoapify</a>'
    : d.from === "osm" ? 'Addresses from <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a>' : "" };
} });

/**
 * A field for a school, with the ones nearby offered as it is typed in. A
 * school that is not listed is added by its city, state and ZIP code, and
 * those are asked for from the start where no school is listed. none is the
 * answers over the list that name no school, which value() gives as {}. With groups it
 * also takes a church, a league and so on, and asks which it is. near is a
 * promise of the ones nearby, and find looks for any by name. value() gives
 * { id }, { school, city, state, school_zip } or {}, or refuses with a sentence.
 */
function schoolField(box, { label = "School", hint = "", chosen = null, zip = "", near = Promise.resolve([]), find = null, skip = [], groups = false, none = [], picked: hears = () => {}, adds = null }) {
  const says = (s) => (s.city ? s.name + ", " + s.city : s.name);
  const key = (s) => s.toLowerCase().replace(/[^a-z0-9]/g, "");
  let picked = chosen;
  let list = [];
  let empty = false;
  let adding = false;
  const thing = groups ? "group" : "school";
  const unlisted = groups ? "Not listed" : "School not listed";
  box.innerHTML = '<label class="field"><span>' + esc(label) + (hint ? "<small>" + esc(hint) + "</small>" : "") + '</span><input type="text" name="school" maxlength="120" autocomplete="off" value="' + (chosen ? esc(says(chosen)) : "") + '"></label>' +
    '<button type="button" class="linkish" data-unlisted hidden></button><fieldset class="checks" data-place hidden><legend class="sr">' + (groups ? "What and where it is" : "Where the school is") + "</legend>" + (groups ? picks("What it is", "what", Object.entries(WHAT), "") : "") + schoolPlace() +
    (adds ? '<div class="actions"><button type="button" class="btn" data-add-school>Add</button></div>' : "") + "</fieldset>";
  const input = $("[name=school]", box);
  const place = $("[data-place]", box);
  const other = $("[data-unlisted]", box);
  if (zip) $("[name=school_zip]", box).value = zip;
  const draw = () => {
    place.hidden = !!picked || !(adding || empty);
    other.hidden = !!picked || empty;
    other.textContent = adding ? "Choose from the list" : unlisted;
  };
  near.then((some) => {
    list = some.filter((x) => !skip.includes(x.id));
    empty = !list.length;
    draw();
  });
  typeahead(input, { label: groups ? "Schools and groups" : "Schools", words: groups ? ["match", "matches"] : none.length ? ["choice", "choices"] : ["school", "schools"],
    find: async (text) => {
      // A school already chosen does not hide the others.
      const typed = picked && text === says(picked) ? "" : text;
      const here = list.filter((x) => key(says(x)).includes(key(typed)));
      const far = find && typed.length > 1 ? await find(typed).catch(() => []) : [];
      const all = new Map(far.concat(here).filter((x) => !skip.includes(x.id)).map((x) => [x.id, { ...x, text: says(x) }]));
      const over = none.filter((x) => key(x).includes(key(typed))).map((x) => ({ id: x, name: x, text: x }));
      const schools = [...all.values()].slice(0, 8);
      if (over.length && schools.length) schools[0] = { ...schools[0], ruled: true };
      return { list: over.concat(schools) };
    },
    taken: (one) => { picked = one; adding = false; draw(); hears(one); } });
  input.addEventListener("input", (e) => { if (e.detail !== "taken" && picked) { picked = null; draw(); } });
  other.addEventListener("click", () => { adding = !adding; draw(); (adding && input.value.trim() ? $("[name=city]", box) : input).focus(); });
  const value = () => {
    const school = input.value.trim();
    if (!school || none.includes(school)) return {};
    const same = picked ? [picked] : list.filter((x) => [key(x.name), key(says(x))].includes(key(school)));
    if (same.length === 1) return { id: same[0].id };
    if (place.hidden) throw new Error("Choose the " + thing + " from the list, or " + unlisted + ".");
    const what = groups ? ($("[name=what]:checked", box) || {}).value : "school";
    if (!what) throw new Error("Choose what it is.");
    const [city, state, school_zip] = ["city", "state", "school_zip"].map((k) => $("[name=" + k + "]", box).value.trim());
    if (!city || !state) throw new Error("Enter the " + thing + "'s city and state.");
    if (!/^\d{5}$/.test(school_zip)) throw new Error("Enter the " + thing + "'s ZIP code.");
    return { school, what, city, state, school_zip };
  };
  if (adds) $("[data-add-school]", box).addEventListener("click", () => orToast((async () => { const v = value(); if (!v.id && !v.school) throw new Error("Enter its name."); return adds(v); })()));
  return { value };
}

// What a place families know each other from may be.
const WHAT = { school: "School", faith: "Place of worship", sports: "Sports", other: "Something else" };

/** The same for a member: their own schools and the ones near them, any by name, and a new one added when it is saved. */
function mySchoolField(box, zip, opts) {
  const only = opts.groups ? {} : { only: "school" };
  const near = (async () => {
    const all = new Map(S.me.schools.filter((x) => opts.groups || x.kind === "school").map((x) => [x.id, x]));
    if (zip) for (const x of (await api("schools", { near: zip, ...only }).catch(() => ({ schools: [] }))).schools) all.set(x.id, x);
    return [...all.values()];
  })();
  const at = schoolField(box, { ...opts, zip, near, find: async (text) => (await api("schools", { find: text, ...only, ...(zip ? { near: zip } : {}) })).schools });
  return { id: async () => idOfSchool(at.value()) };
}
/** The id of a school chosen, or of one just added. */
async function idOfSchool(v) {
  if (!v.school) return v.id || "";
  const r = await api("add_school", v);
  S.me.schools = r.schools;
  return r.school.id;
}

/**
 * Rows of a name, a minus, a count and a plus, for kids by age and animals
 * by kind. items is [key, name, note, plural word]. counts is changed in place.
 */
function stepper(box, items, counts, { max = 9, onChange = () => {} } = {}) {
  box.innerHTML = items.map(([k, name, note, word]) => '<div class="step"><div><strong>' + name + "</strong>" + (note ? "<span>" + note + "</span>" : "") + '</div><div class="step-ctl">' +
    '<button type="button" class="round" data-step="' + k + '" data-by="-1" aria-label="Fewer ' + word + '">' + icon("minus") + "</button>" +
    '<output data-count="' + k + '" aria-live="polite"></output>' +
    '<button type="button" class="round" data-step="' + k + '" data-by="1" aria-label="More ' + word + '">' + icon("plus") + "</button></div></div>").join("");
  const draw = () => {
    const all = total(counts);
    for (const b of $$("[data-step]", box)) b.disabled = b.dataset.by === "-1" ? !counts[b.dataset.step] : all >= max;
    for (const o of $$("[data-count]", box)) o.textContent = counts[o.dataset.count] || 0;
  };
  for (const b of $$("[data-step]", box)) b.addEventListener("click", () => {
    const k = b.dataset.step;
    counts[k] = Math.max(0, (counts[k] || 0) + Number(b.dataset.by));
    draw();
    onChange();
    if (b.disabled) { const other = $('[data-step="' + k + '"]:not([disabled])', box); if (other) other.focus(); }
  });
  draw();
}

const PARENTS = "Parents";
/** The pages behind the member's menu, by section. Each section's pages are tabs of links. */
const SECTIONS = {
  Settings: [["/account", "Profile"], ["/kids", "Kids and schools"], ["/house", "House info"], ["/emails", "Emails"]],
};
const section = (name, on, more = "") => '<div class="head"><h1>' + name + "</h1>" + more + '</div><nav class="tabs" aria-label="' + name + '">' +
  SECTIONS[name].map(([href, label]) => '<a href="' + href + '"' + (href === on ? ' aria-current="page"' : "") + ">" + label + "</a>").join("") + "</nav>";

// ---- a month of days to pick from ----

const dateOf = (s) => { const [y, m, d] = s.split("-").map(Number); return new Date(y, m - 1, d); };
const LONG_DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

/**
 * Draws a calendar into box, a month at a time, from this month to a year
 * out. state(day) says what a day is: open to pick, struck through because
 * the sitter is not free, or dotted because its hours differ from the usual
 * week, with the words a screen reader gets. Days gone by cannot be picked,
 * unless from names an earlier date to begin at, for looking back. shows is
 * the date to open on, and faces puts sitters' avatars under a day. With range
 * a second date after the first picks every day between them, and onPick hears
 * both.
 */
function calendar(box, { picked = "", months = 12, state, onPick, from = "", shows = "", onMonth, range }) {
  let end = picked;
  const now = today();
  const first = dateOf(now);
  const open = from && from < now ? dateOf(from) : first;
  let shown = shows ? dateOf(shows) : picked && picked >= now ? dateOf(picked) : first;
  shown = new Date(shown.getFullYear(), shown.getMonth(), 1);
  const last = new Date(first.getFullYear(), first.getMonth() + months, 1);
  function draw(focusDay) {
    const y = shown.getFullYear();
    const m = shown.getMonth();
    const title = shown.toLocaleString("en-US", { month: "long" }) + " " + y;
    const cells = [];
    for (let i = 0; i < new Date(y, m, 1).getDay(); i++) cells.push("<span></span>");
    for (let d = 1; d <= new Date(y, m + 1, 0).getDate(); d++) {
      const day = y + "-" + pad(m + 1) + "-" + pad(d);
      const st = day < now && !from ? { open: false, struck: false, says: "" } : state(day);
      const says = LONG_DAYS[new Date(y, m, d).getDay()] + ", " + title.split(" ")[0] + " " + d + (st.says ? ", " + st.says : "");
      cells.push('<button type="button" class="day' + (st.struck ? " struck" : "") + (st.dot ? " dot" : "") + (st.faces ? " busy" : day < now ? " gone" : "") + (day > picked && day < end ? " between" : "") + '" data-day="' + day + '" aria-label="' + esc(says) + '"' +
        (day === picked || (range && picked && day > picked && day <= end) ? ' aria-pressed="true"' : "") + (st.open ? "" : " disabled") + ">" + d + (st.faces ? '<span class="day-faces">' + st.faces.slice(0, 3).join("") + "</span>" : "") + "</button>");
    }
    box.innerHTML = '<div class="cal"><div class="cal-head"><button type="button" class="round" data-move="-1" aria-label="Earlier month"' +
      (shown <= new Date(open.getFullYear(), open.getMonth(), 1) ? " disabled" : "") + ">" + icon("left") + "</button>" +
      '<h3 aria-live="polite">' + title + '</h3><button type="button" class="round" data-move="1" aria-label="Later month"' +
      (new Date(y, m + 1, 1) >= last ? " disabled" : "") + ">" + icon("right") + "</button></div>" +
      '<div class="cal-grid" aria-hidden="true">' + ["S", "M", "T", "W", "T", "F", "S"].map((d) => "<span>" + d + "</span>").join("") + "</div>" +
      '<div class="cal-grid">' + cells.join("") + "</div></div>";
    for (const b of $$("[data-move]", box)) b.addEventListener("click", () => {
      shown = new Date(y, m + Number(b.dataset.move), 1);
      picked = onMonth ? "" : picked;
      draw();
      const again = $('[data-move="' + b.dataset.move + '"]', box);
      (again.disabled ? $("[data-move]:not([disabled])", box) : again).focus();
    });
    for (const b of $$("[data-day]", box)) b.addEventListener("click", () => {
      const day = b.dataset.day;
      if (range && picked && picked === end && day > picked) end = day;
      else picked = end = day;
      draw(day);
      onPick(picked, end);
    });
    if (onMonth && !focusDay) onMonth(y + "-" + pad(m + 1), title);
    if (focusDay) { const b = $('[data-day="' + focusDay + '"]', box); if (b) b.focus(); }
  }
  draw();
  // With a last date too, the month of the first is shown.
  return { set(day, to) {
    picked = day;
    end = to || day;
    if (to) shown = new Date(dateOf(day).getFullYear(), dateOf(day).getMonth(), 1);
    draw();
  } };
}

// What a sit may start and end at, as sbs_span_ok() has it.
const startOptions = (chosen) => options(halfHours("06:00", "23:30"), chosen);
const endOptions = (chosen, start) => options(halfHours(start ? clock(minsOf(start) + 30) : "06:30", LATEST), chosen);
// Wherever a start is chosen, the ends offered are the ones after it. One that no longer fits is asked for again, or three hours on.
document.addEventListener("change", (e) => {
  const st = e.target;
  if (!st.matches || !st.matches('select[name="start"], .dayrow select[name^="s"]')) return;
  const en = st.form.elements[st.name === "start" ? "end" : "e" + st.name.slice(1)];
  const any = en.options[0].value === "" ? en.options[0].outerHTML : "";
  const was = en.value;
  en.innerHTML = any + endOptions(was, st.value);
  if (en.value !== was) en.value = any ? "" : en.options[Math.min(5, en.options.length - 1)].value;
  en.dispatchEvent(new Event("change", { bubbles: true }));
});
/** Every half hour between two times, as choices for a select. */
function halfHours(from, to) {
  const last = endOf(from, to);
  const out = [];
  for (let t = minsOf(from); t <= last; t += 30) out.push([clock(t), fmtTime(clock(t))]);
  if (out.length && out[out.length - 1][0] !== to) out.push([to, fmtTime(to)]);
  return out;
}

function reportButton(what) {
  return '<p class="block"><button type="button" class="linkish" data-report=\'' + esc(JSON.stringify(what)) + "'>Report a concern</button></p>";
}
/** Turns a parent away for good, or takes that back. */
function blockButton(who, on) {
  return '<p><button type="button" class="linkish" data-block="' + esc(who.id) + '" data-on="' + (on ? "" : "1") + '">' + (on ? "Unblock " : "Block ") + esc(first(who.name)) + "</button></p>";
}
// A family's links stop when someone who came by one is turned away, for everyone they were sent to.
const NEW_LINK = "Your students' links no longer work. Share makes new ones.";
function bindBlock(root) {
  for (const b of $$("[data-block]", root)) b.addEventListener("click", async () => {
    const on = !!b.dataset.on;
    const name = b.textContent.replace(/^(Block|Unblock) /, "");
    if (on && !(await confirmFirst("Block " + name + "?", "Neither of you will see the other's students or be able to write. Any booking coming up between you is canceled.", "Block"))) return;
    try {
      const d = await api("block", { id: b.dataset.block, on });
      S.me = { ...S.me, ...d.me };
      S.parents = S.found = null;
      toast(name + (on ? " blocked" : " unblocked") + (d.new_link ? ". " + NEW_LINK : ""));
    } catch (x) { if (x instanceof Halt) return; toast(x.message); }
    drawNav();
    render();
  });
}
function bindReport(root) {
  for (const b of $$("[data-report]", root)) {
    b.addEventListener("click", () => dialog({
      title: "Report a concern",
      body: field("What happened", '<textarea name="reason" maxlength="1000" required></textarea>', "Only the site's admin reads this."),
      submit: "Send report",
      work: async (v) => {
        await api("report", { ...JSON.parse(b.dataset.report), reason: v.reason, from: here() });
        toast("Report sent to the admin");
      },
    }));
  }
}

// ---- signed out: the sign-in beside a photograph ----

const hero = (card, pic = "home", alt = "A sitter and a child laugh over a book in a play tent.") => '<div class="hero' + (pic === "home" ? "" : " " + pic) + '"><div class="hero-card">' + card + "</div>" +
  '<img src="/' + pic + '.jpg" srcset="/' + pic + "-small.jpg 900w, /" + pic + '.jpg 1600w" sizes="(max-width: 759px) 100vw, 640px" alt="' + alt + '" width="1600" height="1067"></div>';

let botBox = null;
/**
 * Cloudflare's check that a person is sending a form, over its button. It
 * shows itself only when it wants something. token() waits for it. A token
 * is good for one try, so again() starts it over after one that failed.
 */
function botCheck(form, action) {
  if (!S.turnstile) return { token: async () => undefined, again: () => {} };
  const box = document.createElement("div");
  box.className = "bot";
  $(".actions", form).before(box);
  let ready = "";
  let waiting = null;
  let broken = "";
  const settle = () => { if (waiting && (ready || broken)) { const w = waiting; waiting = null; if (ready) { const t = ready; ready = ""; w.yes(t); } else w.no(new Error(broken)); } };
  const failed = "The check that you are a person did not load. Turn off any blocker for this page, or try another browser.";
  (window.turnstile ? Promise.resolve() : loadScript("https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit", failed)).then(() => {
    if (!box.isConnected) return;
    botBox = window.turnstile.render(box, { sitekey: S.turnstile, action, appearance: "interaction-only", size: "flexible", theme: "light",
      callback: (t) => { ready = t; broken = ""; settle(); }, "expired-callback": () => { ready = ""; },
      "error-callback": () => { broken = failed; settle(); return true; } });
  }).catch((x) => { broken = x.message; settle(); });
  return {
    token: () => new Promise((yes, no) => {
      waiting = { yes, no };
      settle();
      setTimeout(() => { if (waiting) { waiting = null; no(new Error("Finish the check that you are a person, then try again.")); } }, 30000);
    }),
    again: () => { ready = ""; if (botBox != null && window.turnstile) window.turnstile.reset(botBox); },
  };
}

// What someone agrees to by pressing the button under it. The two pages open
// in a new tab, so a form half filled in is not lost.
const agree = (doing) => '<p class="agree">By ' + doing + ', you confirm that you are 18 or older and agree to the <a href="/terms" target="_blank">Terms of Service<span class="sr">, opens in a new tab</span></a> and <a href="/privacy" target="_blank">Privacy Policy<span class="sr">, opens in a new tab</span></a>.</p>';

// An invitation's link ends in the address it went to, so the form is already filled in. It is taken out of the address bar.
let invited = "";
if (location.hash.startsWith("#email=")) {
  try { invited = decodeURIComponent(location.hash.slice(7)).slice(0, 320); } catch { /* not an address */ }
  history.replaceState(null, "", location.pathname + location.search);
}
const loginForm = () => '<form id="start" novalidate>' + field("Email", '<input type="email" name="email" autocomplete="email" autocapitalize="none" spellcheck="false" enterkeyhint="send" required value="' + esc(invited) + '">') +
  '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Continue</button></div></form>';
/**
 * The way in: a form with an email, then the code sent to it. link is the
 * token of a student's link, ask is where the form goes, and late is
 * said under the form and under the code. token goes along to Google, for
 * a school's link as well as a student's. The page never
 * says whether an address is a member's.
 */
function signInCard(top, { link, form = loginForm(), late = "", token = link, ask = (v) => ["/auth/start", { email: v.email, link }], action = "login" } = {}) {
  const step = S.signin;
  const google = !step && S.google && action === "login" ? '<a class="btn google" id="google" href="/auth/google' + (token ? "?link=" + esc(token) : "") + '"><img src="/google.png" alt="" width="20" height="20">Continue with Google</a><p class="or">or</p>' : "";
  return {
    html: top + google + (step
      ? '<form id="code" novalidate><p>Use the link, or enter the code.</p><div class="block-s">' + field("Code", '<input type="text" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="12" required>') + "</div>" +
        '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Sign in</button>' +
        '<button type="button" class="linkish" id="again">Use a different email</button></div>' + late + "</form>"
      // Someone sent here by an email may join already.
      : form + (invited || !late ? "" : '<div class="block-s">' + late + "</div>")),
    bind() {
      if (!step) {
        if (google && link) $("#google").addEventListener("click", () => keepAfter("/s/" + link));
        const check = botCheck($("#start"), action);
        onSubmit($("#start"), async (v) => {
          if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v.email)) throw new Error("Enter your email address.");
          const [to, body] = ask(v);
          body.bot = await check.token();
          const { resp, data } = await send(to, body);
          if (!resp.ok) check.again();
          if (!resp.ok) throw new Error((data && data.error) || "That did not work. Try again in a minute.");
          if (link) keepAfter("/s/" + link);
          S.signin = { email: v.email };
          render();
        });
        return;
      }
      $("#again").addEventListener("click", () => { S.signin = null; invited = ""; render(); });
      onSubmit($("#code"), async (v) => {
        const { resp, data } = await send("/auth/verify", { email: step.email, code: v.code });
        if (!resp.ok) throw new Error((data && data.error) || "That did not work. Try again in a minute.");
        await signedIn();
      });
      $("#code input").focus();
    },
  };
}

// Under the hero: how it works.
const homeMore = () => {
  const card = (key, color, title, text) => '<li><span class="choice-pic bg-' + color + '">' + pic(key) + "</span><h3>" + title + "</h3><p>" + text + "</p></li>";
  return '<section class="about"><h2>How it works</h2><ol class="cards">' +
    card("known", "pink", "1. Join", "Add your kids and schools, and say which parents you know.") +
    card("search", "sky", "2. Search", "See students near you, with the families you know first.") +
    card("ask", "butter", "3. Ask", "The student's parent answers. You pay the student directly.") + "</ol></section>";
};

// ---- help and contact, for anyone, signed in or out ----

/** The questions under Help, their pages, and find(), which matches what someone types to them. See help.js. */
const HELP = globalThis.studentBabysittersHelp;
/** Looks once the question is written and sent, never while it is typed. The answers are on /help, from wherever it was asked. */
function bindSeek() {
  const form = $(".seek");
  const box = form.elements.ask;
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const text = box.value.trim();
    if (!text) return box.focus();
    S.helping = text;
    if (here() !== "/help") history.pushState(null, "", BASE + "/help");
    render().then(() => { const said = $("#found"); if (said) said.focus({ preventScroll: true }); });
  });
  // Emptied, the page is as it was.
  box.addEventListener("input", () => { if (!box.value && S.helping) { S.helping = ""; render().then(() => $(".seek").elements.ask.focus()); } });
}

/** Help, laid out as on ForOurSchool.org: a wide search over a photo for each side, and a page for every question. */
function helpPage(id) {
  const page = HELP.page(id, icon, !S.me);
  if (!page) return notFound();
  const text = id ? "" : S.helping;
  const found = text ? HELP.find(text) : [];
  const answers = () => '<section id="found" tabindex="-1" aria-label="Answers">' + (found.length ? HELP.listOf(found) + '<p class="block">Not what you were looking for? <button type="button" class="linkish" id="ask-us">Ask us</button></p>'
    : "<h2>We could not find an answer to that</h2><p>Send us your question and we will reply by email.</p>" + '<div class="actions block-s"><button type="button" class="btn primary" id="ask-us">Ask us</button></div>') + "</section>";
  return {
    title: page.title,
    html: HELP.around(id, text ? answers() : page.html + (!id ? '<p class="block">New here? <button type="button" class="linkish" id="take-tour">Take the tour</button></p>' : ""), esc(text), icon),
    bind() {
      bindSeek();
      if ($("#take-tour")) $("#take-tour").addEventListener("click", () => { planTour(); if (S.me && S.me.welcomed) go("/sitters"); else location.assign("/demo/sitters"); });
      // What was typed goes along, so nobody writes it twice.
      if ($("#ask-us")) $("#ask-us").addEventListener("click", () => { S.asking = { v: { text } }; go("/contact"); });
    },
  };
}

// What a question may be about. TOPICS in _mail.js says the same.
const TOPICS = { hiring: "Finding a babysitter", student: "My student babysits", account: "Joining or my account", safety: "A safety concern", press: "Schools, press or partnerships", other: "Something else" };

/**
 * One form. The first press looks for an answer, and what it finds is listed
 * over the button, which then sends. With nothing found it sends at once.
 */
function contactPage() {
  const now = S.asking || { v: {} };
  const { v } = now;
  // Admin and members are known by their account.
  const page = (title, html, bind) => ({ title: "Contact us", html: '<div class="help article"><h1>' + title + "</h1>" + html + "</div>", bind });
  if (now.sent) return page("We got your question", '<p class="block-s">We will reply to <strong>' + esc(S.me ? S.me.login : v.email) + '</strong>.</p><div class="actions block-s"><a class="btn" href="/help">Back to Help</a></div>');
  return page("Contact us", '<form id="write" class="block" novalidate>' + (S.me ? "" :
      field("Your name", '<input type="text" name="name" maxlength="80" autocomplete="name" value="' + esc(v.name) + '">') +
      field("Email", '<input type="email" name="email" maxlength="320" autocomplete="email" autocapitalize="none" spellcheck="false" value="' + esc(v.email) + '">')) +
      field("What is it about?", '<select name="topic">' + options([["", "Choose"], ...Object.entries(TOPICS)], v.topic || "") + "</select>") +
      field("Your question", '<textarea name="text" rows="6" maxlength="2000">' + esc(v.text) + "</textarea>") +
      '<p class="note" id="danger" hidden>If a child is in danger, call 911 first.</p><section id="maybe" tabindex="-1" hidden></section>' +
      '<div class="trap" aria-hidden="true"><label>Website <input type="text" name="website" tabindex="-1" autocomplete="off"></label></div>' +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Send my question</button></div></form>', () => {
    const form = $("#write");
    const bot = botCheck(form, "contact");
    // What was found stays there when someone has read an answer and comes back.
    let found = now.found || [];
    const draw = () => {
      const safety = form.elements.topic.value === "safety";
      $("#danger").hidden = !safety;
      $("#maybe").hidden = safety || !found.length;
      $("#maybe").innerHTML = "<h2>Do any of these answer your question?</h2>" + HELP.listOf(found);
      $("[type=submit]", form).textContent = $("#maybe").hidden ? "Send my question" : "Still need help? Send my question";
    };
    const keep = () => { S.asking = { v: values(form), found }; };
    form.elements.topic.addEventListener("change", draw);
    form.addEventListener("input", keep);
    draw();
    onSubmit(form, async (w) => {
      if (!S.me && !w.name) throw new Error("Enter your name.");
      if (!S.me && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(w.email)) throw new Error("Enter your email address.");
      if (!w.topic) throw new Error("Choose what it is about.");
      if (!w.text) throw new Error("Write your question.");
      // Nobody with a safety concern is asked to read something first.
      if (!found.length && w.topic !== "safety") {
        found = HELP.find(w.text);
        if (found.length) { keep(); draw(); $("#maybe").focus(); return; }
      }
      const { resp, data } = await send("/auth/ask", { ...w, bot: await bot.token() });
      if (!resp.ok) { bot.again(); throw new Error((data && data.error) || "Your question was not sent. Try again later."); }
      S.asking = { v: { email: w.email }, sent: true };
      render();
    });
  });
}

function homePage() {
  return {
    title: "",
    html: hero('<h1>Book a babysitter, parent to parent</h1><p class="say">Students in 6th to 12th grade near you. Their parents answer every request.</p><a class="btn primary" href="/join">Join the waitlist</a><a class="btn" href="/demo">See a demo</a>') + homeMore(),
  };
}

// Why someone is back from Google and not signed in.
const GOOGLE_SAY = { uninvited: "That Google account's email cannot join yet. If you were invited, use the address the invitation went to.", suspended: "This account is suspended.",
  unsure: "Google could not confirm that address for us. Enter it below and we will email you a link.", failed: "Signing in with Google did not work. Try again, or enter your email." };

function logInPage(why) {
  const card = signInCard("<h1>" + (S.signin ? "Check your email" : invited ? "Join" : "Log in") + "</h1>" + (Object.hasOwn(GOOGLE_SAY, why) ? '<p class="error" role="alert">' + GOOGLE_SAY[why] + "</p>" : ""), { late: '<p class="sub">Don\'t have an account? <a href="/join">Join the waitlist</a></p>' });
  return { title: "Log in", html: hero(card.html), bind: card.bind };
}

// What brings someone here, asked once: on the waitlist's page, or at sign-up for whoever did not come by it.
const WANTS = [["family", "Find a babysitter"], ["sitter", "Help my student babysit"], ["both", "Both"]];

/** Asks to join. Whoever may sign in already gets a link to, and the page says the same to everyone. */
function joinPage() {
  const shown = (card) => hero(card, "join", "A student kneels on a playground, playing a hand game with a younger girl.");
  if (S.signin) return { title: "Join the Waitlist", html: shown('<h1>You are on the list</h1><p class="say">We will email you when you can join.</p><a class="btn" href="/demo">See the demo for now</a>') };
  const form = '<form id="start" novalidate>' +
    field("Your name", '<input type="text" name="name" maxlength="80" autocomplete="name" required>') +
    field("Email", '<input type="email" name="email" autocomplete="email" autocapitalize="none" spellcheck="false" required>') +
    field("ZIP code", '<input type="text" name="zip" inputmode="numeric" maxlength="5" autocomplete="postal-code" required>') + picks("I want to", "wants", WANTS, "") +
    '<div class="trap" aria-hidden="true"><label>Website <input type="text" name="website" tabindex="-1" autocomplete="off"></label></div>' +
    '<label class="check"><input type="checkbox" name="agree"><span>I am 18 or older and agree to the <a href="/privacy" target="_blank">privacy policy<span class="sr">, opens in a new tab</span></a> &amp; <a href="/terms" target="_blank">terms<span class="sr">, opens in a new tab</span></a></span></label>' +
    '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit" disabled>Request to join</button></div></form>';
  const card = signInCard("<h1>Join the Waitlist</h1>", { form, action: "join",
    ask: (v) => {
      if (!v.name) throw new Error("Enter your name.");
      if (!/^\d{5}$/.test(v.zip)) throw new Error("Enter your ZIP code.");
      if (!v.wants) throw new Error("Choose what you want to do.");
      return ["/auth/join", v];
    } });
  return { title: "Join the Waitlist", html: shown(card.html), bind() {
    card.bind();
    // Nothing can be sent before the box is checked.
    const { agree: box } = $("#start").elements;
    box.addEventListener("change", () => { $("#start [type=submit]").disabled = !box.checked; });
  } };
}

/** What a shared link is for, asked while signed out: the student's or the school's. */
async function linkFor(kind, token) {
  const resp = await fetch("/auth/" + kind + "?token=" + token, { credentials: "same-origin" }).catch(() => null);
  if (!resp || !resp.ok) throw new Error("The site cannot be reached right now. Try again in a minute.");
  return (await resp.json())[kind === "link" ? "sitter" : "school"];
}

// Someone signed out who opened a school's link.
async function schoolLinkPage(token) {
  const s = await linkFor("school", token);
  if (!s) return lost("This link is not in use", "You can still ask to join from the homepage.");
  const card = signInCard("<h1>" + (S.signin ? "Check your email" : "Join other parents at " + esc(s.name)) + "</h1>", { token, ask: (v) => ["/auth/start", { email: v.email, link: token }] });
  return { title: "Join", html: hero(card.html), bind: card.bind };
}

// Someone signed out who opened a link a family shared.
async function linkPage(token) {
  const s = await linkFor("link", token);
  if (!s) return lost("This link is not in use", "Check with the family who sent it.");
  const card = signInCard(avatar(s, "small") + "<h1>Hire " + esc(s.first_name) + " to babysit</h1>", { link: token });
  return {
    title: s.first_name,
    html: hero(card.html),
    bind: card.bind,
  };
}

// The same link for someone signed in goes straight to the sitter.
async function openLinkPage(token) {
  return moveTo("/sitters/" + (await api("open_link", { token })).id);
}

async function signedIn() {
  // Whoever was signed in here before may be another family.
  Object.assign(S, nothingKept(), { signin: null });
  await loadMe();
  // A link may have been someone else's, so it is said whose account this is.
  if (S.me && S.me.welcomed) toast("Signed in as " + (S.me.login || S.me.email));
  go(S.me && S.me.welcomed ? takeAfter() || "/" : "/", true);
}

// The page someone was on their way to when asked to sign in. It is kept
// for an hour, and in localStorage, because the link in the email opens a
// new tab. A new member fills in their profile first.
function keepAfter(path) {
  try { localStorage.setItem("sbs_after", JSON.stringify([Date.now(), path])); } catch { /* private mode */ }
}
function takeAfter() {
  try {
    const [at, path] = JSON.parse(localStorage.getItem("sbs_after")) || [];
    localStorage.removeItem("sbs_after");
    return Date.now() - at < 36e5 && /^\/(?!\/)/.test(path) ? path : "";
  } catch { return ""; }
}

// The link in the email lands here. A button finishes it, because mail scanners open links.
function loginPage() {
  const asked = new URLSearchParams(location.search);
  const hash = asked.get("token_hash") || "";
  history.replaceState(null, "", "/login");
  if (!hash) return logInPage(asked.get("google"));
  return {
    title: "Finish signing in",
    html: hero('<h1>Finish signing in</h1><form id="finish"><p class="error" role="alert" tabindex="-1" hidden></p>' +
      '<div class="actions"><button class="btn primary" type="submit">Sign in</button></div></form>'),
    bind() {
      onSubmit($("#finish"), async () => {
        const { resp, data } = await send("/auth/verify", { token_hash: hash });
        if (!resp.ok) throw new Error((data && data.error) || "That did not work. Ask for a new email.");
        await signedIn();
      });
    },
  };
}

const STATES = "AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA PR RI SC SD TN TX UT VT VA WA WV WI WY".split(" ");
const schoolFields = (zip = "", is = {}) => field("Type", '<select name="what">' + options(Object.entries(WHAT), is.kind) + "</select>") + field("Name", '<input type="text" name="name" maxlength="120" required value="' + esc(is.name) + '">') + schoolPlace(zip, is);
const schoolPlace = (zip = "", is = {}) => field("City", '<input type="text" name="city" maxlength="80" required value="' + esc(is.city) + '">') + '<div class="row">' +
  field("State", '<select name="state" required><option value=""></option>' + options(STATES.map((s) => [s, s]), is.state) + "</select>") +
  field("ZIP code", '<input type="text" name="school_zip" inputmode="numeric" maxlength="5" required value="' + esc(zip) + '">') + "</div>";

// ---- finding a sitter: where, when and who ----

const total = (counts) => Object.values(counts).reduce((a, b) => a + b, 0);
const WHO_ONE = { infant: ["baby", "babies"], toddler: ["toddler", "toddlers"], preschool: ["preschooler", "preschoolers"], school: ["kid 5 to 7", "kids 5 to 7"], older: ["kid 8 or older", "kids 8 or older"] };
const PETS = { small_dog: ["Small dogs", "Under 20 pounds", "small dog", "small dogs"], medium_dog: ["Medium dogs", "20 to 50 pounds", "medium dog", "medium dogs"],
  large_dog: ["Large dogs", "Over 50 pounds", "large dog", "large dogs"], cat: ["Cats", "", "cat", "cats"], other: ["Other animals", "Say which in your message", "other animal", "other animals"] };
// The kids a family has saved. An age is worked out for the day of the sit, the way the database does it.
const monthsOld = (born, day) => (Number(day.slice(0, 4)) - Number(born.slice(0, 4))) * 12 + Number(day.slice(5, 7)) - Number(born.slice(5, 7));
const groupOf = (kid, day) => { const m = monthsOld(kid.born, day || today()); return m < 12 ? "infant" : m < 36 ? "toddler" : m < 60 ? "preschool" : m < 96 ? "school" : "older"; };
const ageOf = (kid) => { const m = Math.max(0, monthsOld(kid.born, today())); return m < 24 ? plural(m, "month", "months") : String(Math.floor(m / 12)); };
/** Until it is changed, who a sit is for is counted from the ages of the kids who usually need a sitter. */
function usualKids(q) {
  if (q.touched) return;
  for (const k of Object.keys(q.who)) q.who[k] = 0;
  for (const k of S.me.kids.filter((x) => x.usual).slice(0, 6)) q.who[groupOf(k, q.day)]++;
}
/** Counts in words: 1 preschooler, 2 kids 5 to 7. */
const inWords = (counts, words) => Object.keys(words).filter((k) => counts[k]).map((k) => plural(counts[k], ...words[k].slice(-2))).join(", ");
const whoItems = (keys) => keys.map((k) => [k, WHO[k][0], WHO[k][1], WHO_WORD[k]]);
const WHO_WORD = { infant: "babies", toddler: "toddlers", preschool: "preschoolers", school: "kids 5 to 7", older: "kids 8 and up" };
const kidsOf = (q) => total(q.who);
const agesOf = (q) => Object.keys(q.who).filter((k) => q.who[k] > 0);
const isHome = (where) => !!where && !!S.me.address && where.trim().toLowerCase() === S.me.address.toLowerCase();
const saysWhere = (q) => (!q.where ? "Add an address" : isHome(q.where) ? "Home" : q.where);
const saysWhen = (q) => (q.day ? fmtSpan(q.start && q.end ? q : { day: q.day }) : "Any day");
const saysWho = (q) => (kidsOf(q) ? plural(kidsOf(q), "kid", "kids") : "Add kids");

function queryString(q) {
  const p = new URLSearchParams();
  for (const k of ["where", "day", "start", "end"]) if (q[k]) p.set(k, q[k]);
  for (const k of Object.keys(q.who)) if (q.who[k]) p.set(k, q.who[k]);
  if (q.touched && !kidsOf(q)) p.set("kids", "0");
  const s = p.toString();
  return s ? "?" + s : "";
}
function readQuery(q, url) {
  const get = (k, re) => (re.test(url.get(k) || "") ? url.get(k) : "");
  q.where = (url.get("where") || "").trim().slice(0, 200);
  q.day = get("day", /^\d{4}-\d\d-\d\d$/);
  q.start = get("start", /^\d\d:\d\d$/);
  q.end = get("end", /^\d\d:\d\d$/);
  for (const k of Object.keys(q.who)) q.who[k] = Math.min(6, Math.max(0, parseInt(url.get(k), 10) || 0));
  q.touched = url.has("kids") || total(q.who) > 0;
  usualKids(q);
}

/** The search bar: three parts that each open a panel, and a button. It edits S.q and goes to the results. */
function searchBar() {
  const q = S.q;
  const searched = queryString(q);
  const done = '<button type="submit" class="btn primary">Done</button>';
  const seg = (key, label) => '<button type="button" class="seg" data-seg="' + key + '" aria-expanded="false" aria-controls="pop-' + key + '"><span>' + label + '</span><strong id="say-' + key + '"></strong></button>';
  const html = '<form class="bar" id="bar" role="search" aria-label="Find a sitter" novalidate>' +
    '<button type="button" class="bar-sum" id="bar-sum" aria-expanded="false" aria-controls="bar-in">' + icon("sitters") + '<span><strong id="sum-where"></strong><span id="sum-rest"></span></span></button>' +
    '<div class="bar-in" id="bar-in">' +
    seg("where", "Where") + seg("when", "When") + seg("who", "Who") +
    '<button type="submit" class="go">' + icon("sitters") + "<span>Search</span></button></div>" +
    '<div class="pop pop-where" id="pop-where" role="group" aria-label="Where" hidden>' +
    field("Street address", '<input type="text" name="where" maxlength="200" autocomplete="off" enterkeyhint="search" value="' + esc(q.where) + '">', "With a city and state, or a ZIP code.") +
    '<div class="actions">' + (S.me.located ? '<button type="button" class="btn" id="w-home">Home</button>' : "") + done + "</div></div>" +
    '<div class="pop pop-when" id="pop-when" role="group" aria-label="When" hidden><div id="when-cal"></div><div class="row">' +
    field("Start", '<select name="start"><option value="">Any time</option>' + startOptions(q.start) + "</select>") +
    field("End", '<select name="end"><option value="">Any time</option>' + endOptions(q.end, q.start) + "</select>") +
    '</div><div class="actions"><button type="button" class="linkish" id="when-clear">Clear</button>' + done + "</div></div>" +
    '<div class="pop pop-who" id="pop-who" role="group" aria-label="Who" hidden><div id="who-steps"></div><div class="actions">' + done + "</div></div></form>";
  return {
    html,
    bind() {
      const bar = $("#bar");
      const say = () => {
        for (const [k, fn, on] of [["where", saysWhere, q.where], ["when", saysWhen, q.day], ["who", saysWho, kidsOf(q)]]) {
          const el = $("#say-" + k);
          el.textContent = fn(q);
          el.classList.toggle("set", !!on);
        }
        $("#sum-where").textContent = saysWhere(q);
        $("#sum-rest").textContent = saysWhen(q) + ", " + (kidsOf(q) ? saysWho(q) : "any number of kids");
      };
      // On a phone the bar is one line until it is tapped.
      $("#bar-sum").addEventListener("click", () => {
        const open = bar.classList.toggle("open");
        $("#bar-sum").setAttribute("aria-expanded", open ? "true" : "false");
        if (!open) leave();
      });
      const shut = (refocus) => {
        for (const b of $$(".seg", bar)) {
          if (refocus && b.getAttribute("aria-expanded") === "true") b.focus();
          b.setAttribute("aria-expanded", "false");
        }
        for (const p of $$(".pop", bar)) p.hidden = true;
      };
      const search = () => {
        if (!!q.start !== !!q.end) return toast("Choose a start and an end.");
        if (q.start && !hoursBetween(q.start, q.end)) return toast("The end has to be after the start.");
        if (q.start && !q.day) return toast("Choose a date for those hours.");
        shut();
        go("/sitters" + queryString(q));
      };
      // Leaving an open panel searches for what was changed in it, as Done does.
      const leave = () => {
        if (!$(".seg[aria-expanded=true]", bar)) return;
        shut();
        if (queryString(q) !== searched) search();
      };
      searchBar.shut = shut;
      searchBar.leave = leave;
      searchBar.bar = bar;
      for (const b of $$(".seg", bar)) b.addEventListener("click", () => {
        const was = b.getAttribute("aria-expanded") === "true";
        if (was) return leave();
        shut();
        b.setAttribute("aria-expanded", "true");
        const pop = $("#pop-" + b.dataset.seg);
        pop.hidden = false;
        const ctl = $("input, select, button:not([disabled])", pop);
        if (ctl) ctl.focus();
      });
      bar.addEventListener("keydown", (e) => { if (e.key === "Escape" && $(".seg[aria-expanded=true]", bar)) { e.preventDefault(); shut(true); } });

      const where = bar.elements.where;
      where.addEventListener("input", () => { q.where = where.value.trim(); say(); });
      suggestAddresses(where);
      const setWhere = (v) => { where.value = v; q.where = v; say(); where.focus(); };
      if ($("#w-home")) $("#w-home").addEventListener("click", () => setWhere(S.me.address));

      const cal = calendar($("#when-cal"), { picked: q.day, state: () => ({ open: true }), onPick: (day) => { q.day = day; say(); } });
      bar.elements.start.addEventListener("change", (e) => { q.start = e.target.value; say(); });
      bar.elements.end.addEventListener("change", (e) => { q.end = e.target.value; say(); });
      $("#when-clear").addEventListener("click", () => {
        q.day = q.start = q.end = "";
        bar.elements.start.value = bar.elements.end.value = "";
        cal.set("");
        say();
      });

      stepper($("#who-steps"), whoItems(Object.keys(WHO)), q.who, { max: 6, onChange: () => { q.touched = true; say(); } });

      bar.addEventListener("submit", (e) => {
        e.preventDefault();
        search();
      });
      say();
    },
  };
}
// A click anywhere else closes the open panel, and searches unless it was on a link to somewhere else.
document.addEventListener("click", (e) => {
  if (searchBar.bar && searchBar.bar.isConnected && !e.composedPath().includes(searchBar.bar)) searchBar[e.target.closest && e.target.closest("a[href]") ? "shut" : "leave"]();
});

function noFilters() { return { helper: false, grade: "", max: "", training: [], helps: [], school: "", known: false }; }
/** How many are on behind Filters. What a chip turns on shows on the chip. */
const filterCount = (f) => [f.grade, f.max, f.school].filter(Boolean).length + f.training.length + f.helps.length;

function filtersDialog(done) {
  const f = S.f;
  const d = dialog({
    title: "Filters",
    body: '<div class="row">' + field("Minimum grade", '<select name="grade">' + options([["", "Any grade"]].concat([7, 8, 9, 10, 11, 12].map((n) => [String(n), n + "th grade"])), f.grade) + "</select>") +
      field("Max price", '<select name="max">' + options([["", "Any price"]].concat(["12", "15", "18", "20", "25"].map((n) => [n, "$" + n + "/hr"])), f.max) + "</select>") + "</div>" +
      checks("Training", "training", TRAINING, f.training, "inline") +
      checks("Can help with", "helps", HELPS, f.helps, "inline") +
      (S.me.schools.length ? field("Family's school or group", '<select name="school"><option value="">Any</option>' + options(S.me.schools.map((x) => [x.id, x.name]), f.school) + "</select>") : ""),
    submit: "Show sitters",
    left: '<button type="button" class="btn left" id="f-clear">Clear all</button>',
    work: async (v) => { Object.assign(f, v); done(); },
  });
  $("#f-clear", d).addEventListener("click", () => { Object.assign(f, noFilters(), { known: f.known, helper: f.helper }); d.close(); done(); });
}

async function sittersPage() {
  const q = S.q;
  readQuery(q, new URLSearchParams(location.search));
  // A search with no address is from home.
  if (!q.where && S.me.located) {
    q.where = S.me.address;
    history.replaceState(null, "", BASE + "/sitters" + queryString(q));
  }
  const kids = kidsOf(q) || 1;
  let d;
  let problem = "";
  try {
    d = await api("sitters", { where: q.where, day: q.day, start: q.start, end: q.end, kids, ages: agesOf(q) });
  } catch (x) {
    if (x instanceof Halt) throw x;
    problem = x.message;
    d = { sitters: [], hours: null };
  }
  if (d.unread) {
    S.me.unread = d.unread;
    drawNav();
  }
  const all = d.sitters;
  const f = S.f;
  // One of the member's own that is no longer theirs.
  if (f.school && !S.me.schools.some((x) => x.id === f.school)) f.school = "";
  const bar = searchBar();
  // The chips are the filters people reach for most. The rest are behind Filters.
  const CHIPS = [[LEVEL.helper, () => f.helper, () => { f.helper = !f.helper; }],
    ["Families I know", () => f.known, () => { f.known = !f.known; }]];

  function pick() {
    return all.filter((s) => (!f.school || (s.schools || []).some((x) => x.id === f.school)) &&
      (!f.grade || s.grade >= Number(f.grade)) && (!f.helper || s.level === "helper") &&
      (!f.max || s.price <= Number(f.max)) && f.training.every((t) => s.training.includes(t)) && f.helps.every((h) => s.helps.includes(h)) &&
      (!f.known || s.known))
      .sort((a, b) => (closeness(b) - closeness(a)) || ((b.hired_at || { count: 0 }).count - (a.hired_at || { count: 0 }).count) || ((b.tie.parents || { count: 0 }).count - (a.tie.parents || { count: 0 }).count) || ((a.away ?? 99) - (b.away ?? 99)) || (b.sits - a.sits) || calledAs(a).localeCompare(calledAs(b)));
  }
  function draw(focus) {
    const rows = pick();
    const n = filterCount(f);
    $("#chips").innerHTML = '<button type="button" class="chip" id="more">' + icon("filters") + "Filters" + (n ? '<span class="count">' + n + '<span class="sr"> on</span></span>' : "") + "</button>" +
      CHIPS.map(([label, on], i) => '<button type="button" class="chip" data-chip="' + i + '" aria-pressed="' + (on() ? "true" : "false") + '">' + label + "</button>").join("");
    $("#more").addEventListener("click", () => filtersDialog(() => draw("#more")));
    for (const b of $$("[data-chip]")) b.addEventListener("click", () => { CHIPS[b.dataset.chip][2](); draw('[data-chip="' + b.dataset.chip + '"]'); });
    // Heard and not seen: a screen reader has no other way to know that the list changed.
    $("#tally").textContent = plural(rows.length, "sitter", "sitters");
    $("#rows").innerHTML = rows.map((s) => tile(s, { hours: d.hours, kids, day: q.day })).join("");
    fitTies();
    $("#none").hidden = rows.length > 0 || !!problem;
    $("#none").innerHTML = all.length ? "No sitters match these filters."
      : q.day || q.where ? "Nobody fits that. Try another day, other hours or another address."
      : 'No sitters are listed yet. <a href="/parents/invitations">Invite a family you know</a>';
    if (focus && $(focus)) $(focus).focus();
  }
  return {
    title: "Find a sitter",
    html: '<h1 class="sr">Find a sitter</h1>' + bar.html + '<div class="chips" id="chips"></div>' +
      (problem ? '<p class="error" role="alert">' + esc(problem) + "</p>" : "") +
      '<p class="sr" id="tally" role="status"></p><ul class="tiles" id="rows"></ul><p class="empty" id="none" hidden></p>',
    bind() {
      bar.bind();
      draw();
      // Once the page is at its top, so that each thing is where it is pointed at.
      if (tourPlanned()) setTimeout(() => { if (here() === "/sitters" && !$("dialog[open]")) tour(); }, 0);
    },
  };
}

/** A calendar in a dialog, for choosing one date. */
function dayDialog(title, opts) {
  const d = document.createElement("dialog");
  d.className = "dlg";
  d.setAttribute("aria-labelledby", "dlg-title");
  d.innerHTML = '<div class="dlg-in"><h2 id="dlg-title">' + esc(title) + '</h2><div class="cal-box"></div><div class="actions"><button type="button" class="btn" data-close>Close</button></div></div>';
  document.body.append(d);
  d.addEventListener("close", () => d.remove());
  $("[data-close]", d).addEventListener("click", () => d.close());
  calendar($(".cal-box", d), { ...opts, onPick: (day) => { d.close(); opts.onPick(day); } });
  d.showModal();
}

/** The last step of asking: the kids' ages and a note, then it goes to the sitter's parent to approve. */
function requestDialog(s, pick) {
  const who = s.limited ? "their parent" : first(s.parent.name);
  const pets = {};
  const line = (label, value, cls = "") => '<div class="' + cls + '"><dt>' + label + "</dt><dd>" + esc(value) + "</dd></div>";
  const bill = () => {
    const hours = hoursBetween(pick.start, pick.end);
    const price = priceFor(s, kidsOf(pick));
    return line("Date", fmtDate(pick.day)) + line("Time", fmtHoursOf(pick.start, pick.end)) + line("Kids", inWords(pick.who, WHO_ONE)) + (s.level === "helper" ? line("Parent at home", "Yes") : "") +
      line("Price", "$" + price + "/hr, " + fmtHours(hours)) + line("Total", "$" + Math.round(price * hours), "sum");
  };
  const comes = s.limited && s.level !== "with_adult";
  const d = dialog({
    title: "Request " + calledAs(s),
    body: (comes ? '<p class="note before">Their parent may come along, at least for the first time.</p>' : "") +
      '<dl class="bill">' + bill() + "</dl>" +
      field("Address", '<input type="text" name="address" maxlength="200" autocomplete="street-address" required value="' + esc([S.q.where, S.me.address].find((x) => /^\d+\S*\s+\S/.test(x || "")) || "") + '">', capital(who) + " sees the town and ZIP code now, and the rest once they accept.") +
      field("Message to " + (s.limited ? who : parentOf(s.first_name, s.parent_is) + ", " + who), '<textarea name="note" maxlength="1000"></textarea>', s.limited ? "Say who you are and who is in your family. You see their name once they reply." : "") +
      (s.level === "helper" ? "" : picks("Will a parent be home?", "parent_home", [["false", "No"], ["true", "Yes"]], "false")) +
      picks("Will animals be home?", "animals", [["no", "No"], ["yes", "Yes"]], null) + '<div id="pets" role="group" aria-label="Animals" hidden></div>',
    submit: "Send request",
    work: async (v) => {
      if (!v.address) throw new Error("Enter the address of the booking.");
      if (s.limited && !v.note) throw new Error("Write a message, so they know who is asking.");
      if (!v.animals) throw new Error("Say whether animals will be home.");
      if (v.animals === "yes" && !total(pets)) throw new Error("Add the animals that will be home.");
      const r = await api("send_request", { note: v.note, address: v.address, parent_home: s.level === "helper" || v.parent_home === "true", sitter_id: s.id, day: pick.day, start: pick.start, end: pick.end, who: pick.who, pets: v.animals === "yes" ? pets : {} });
      toast("Request sent to " + who);
      go("/bookings/" + r.id);
    },
  });
  // Open at the date and the price, not at the message box.
  const top = $("h2", d);
  top.tabIndex = -1;
  top.focus();
  stepper($("#pets", d), Object.entries(PETS).map(([k, x]) => [k, x[0], x[1], x[3]]), pets);
  for (const x of $$('input[name="animals"]', d)) x.addEventListener("change", () => { $("#pets", d).hidden = x.value !== "yes"; });
}

/** Writes to another parent with no date asked for. what names a sitter of theirs, or their account. */
function messageDialog(what, parent, called) {
  const who = called || first(parent.name);
  dialog({
    title: "Message " + who,
    body: field("Message", '<textarea name="body" maxlength="2000" required></textarea>', parent ? "" : "You see their name once they reply."),
    submit: "Send",
    work: async (v) => {
      if (!v.body) throw new Error("Write a message first.");
      const r = await api("message_parent", { ...what, body: v.body });
      go("/messages/" + r.with);
    },
  });
}

function recommendDialog(s, mine, asked) {
  dialog({
    title: "Referral for " + s.first_name,
    body: field("How you know " + s.first_name, '<select name="relation">' + options(Object.entries(RELATION), mine ? mine.relation : "hired") + "</select>") +
      field("A few words", '<textarea name="note" maxlength="300">' + esc(mine ? mine.note : "") + "</textarea>", "Optional. Your name is shown with it, so leave out your kids' names."),
    submit: "Save",
    left: mine ? '<button type="button" class="btn danger left" id="unrec">Remove</button>' : asked ? '<button type="button" class="btn left" id="not-now">No thanks</button>' : "",
    work: async (v) => {
      await api("recommend", { ...v, sitter_id: s.id });
      toast("Referral saved");
      await loadMe();
      drawNav();
      render();
    },
  });
  const no = $("#not-now");
  if (no) no.addEventListener("click", async () => {
    try { S.me.unread = (await api("decline_ask", { id: s.id })).unread; } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
    no.closest("dialog").close();
    drawNav();
  });
  const un = $("#unrec");
  if (un) un.addEventListener("click", async () => {
    try { await api("unrecommend", { sitter_id: s.id }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
    un.closest("dialog").close();
    render();
  });
}

const relationSays = (r, name) => ({ hired: "hired " + name, friend: "family friend", neighbor: "neighbor", coach: "coach or teacher", other: "knows the family" }[r] || "");

/** One referral, for a student or a family. how is what follows its writer's name, and mine whether the reader may remove it. */
const recRow = (r, how, mine) => '<li class="rec"><p><span class="names">' + person(r.author) + "</span>" + esc(how) + "</p>" + (r.note ? "<p>" + esc(r.note) + "</p>" : "") + '<p class="sub small">' + esc(fmtStamp(r.at)) + "</p>" +
  (mine ? '<button type="button" class="linkish" data-drop-rec="' + esc(r.id) + '">Remove<span class="sr"> the referral from ' + esc(r.author.name) + "</span></button>" : "") + "</li>";

/** What sitters' parents wrote about a family: for a sitter's parent the family asked, and for the family itself. Nothing when there is nothing. See ADR 81. */
const familyRecs = (refs, mine) => (!refs || (!refs.list.length && !refs.dropped) ? "" : "<h2>Referrals</h2>" + '<p class="sub small">' + (mine ? "From parents of students who babysat for you. Only you and the sitters' parents you send a request to see them." : "From parents of students who babysat for them") + "</p>" +
  (refs.list.length ? '<ul class="block-s">' + refs.list.map((r) => recRow(r, "", mine)).join("") + "</ul>" : "") + (refs.dropped ? '<p class="sub small block-s">' + plural(refs.dropped, "referral", "referrals") + " removed by " + (mine ? "you" : "this family") + "</p>" : ""));

/** A sitter's parent writes one about a family, on a booking that is over. */
function familyReferralDialog(r, who) {
  let asked = null;
  dialog({
    title: "Referral for " + who,
    body: field("What is it like to babysit for them?", '<textarea name="note" maxlength="300" required>' + esc(r.my_referral || "") + "</textarea>", esc(capital(who)) + " and the sitters' parents they send a request to see this, with your name. Leave out kids' names. Say \"our daughter\" or \"their son\" instead."),
    submit: "Save",
    left: r.my_referral ? '<button type="button" class="btn danger left" id="unrec">Remove</button>' : "",
    work: async (v) => {
      if (!v.note) throw new Error("Write a few words first.");
      // A kid's name is asked about once. Saved again as it is, it is meant.
      if ((await api("refer_family", { id: r.id, note: v.note, sure: v.note === asked })).named) {
        asked = v.note;
        throw new Error("This may include a kid's name. Change it, or select Save again to keep it.");
      }
      toast("Referral saved");
      render();
    },
  });
  const un = $("#unrec");
  if (un) un.addEventListener("click", async () => {
    try { await api("refer_family", { id: r.id, note: "" }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
    un.closest("dialog").close();
    render();
  });
}

/** Asks people for a referral: any number the parent knows here, and one more by email. */
async function askReferralDialog(s) {
  const { people } = await api("referral_people", { id: s.id });
  const open = people.filter((p) => !p.state);
  const been = people.filter((p) => p.state);
  dialog({
    title: "Ask for a referral for " + s.first_name,
    body: (open.length ? checks("People you know here", "who", Object.fromEntries(open.map((p) => [p.id, p.name])), []) : "") +
      '<fieldset class="checks"><legend>Someone else</legend><div class="row">' + field("Name", '<input type="text" name="name" maxlength="80" autocomplete="off">') +
      field("Email", '<input type="email" name="email" autocomplete="off" autocapitalize="none" spellcheck="false">') + "</div></fieldset>" +
      (been.length ? '<ul class="people block-s">' + been.map((p) => "<li><span>" + esc(p.name) + '</span><span class="mark ' + (p.state === "done" ? "accepted" : "wait") + '">' + (p.state === "done" ? "Written" : "Asked") + "</span></li>").join("") + "</ul>" : ""),
    submit: "Ask",
    work: async (v) => {
      const asks = (v.who || []).map((account_id) => ({ account_id }));
      if (v.name || v.email) {
        if (!v.name || !v.email) throw new Error("Enter their name and their email.");
        asks.push({ name: v.name, email: v.email });
      }
      if (!asks.length) throw new Error("Choose someone, or enter a name and an email.");
      // One already asked is not asked twice, so trying again after an error is safe.
      for (const a of asks) await api("ask_referral", { id: s.id, ...a });
      toast(asks.length === 1 ? "Asked" : plural(asks.length, "person", "people") + " asked");
    },
  });
}

/** The link a family shares for one sitter, to copy or send. */
async function shareDialog(s) {
  const { token } = await api("sitter_link", { id: s.id });
  const send = !!navigator.share && window.matchMedia("(pointer: coarse)").matches;
  const d = dialog({
    title: "Share " + s.first_name + "'s page",
    body: '<p class="sub">Families you send this to can see the page and ask to book.</p>' + field("Link", '<input type="text" readonly id="link" value="' + esc(location.origin + "/s/" + token) + '">'),
    submit: send ? "Share" : "Copy link",
    work: async () => {
      const url = $("#link", d).value;
      if (send) return navigator.share({ title: s.first_name + " on Student Babysitters", url }).catch(() => {});
      try { await navigator.clipboard.writeText(url); } catch { $("#link", d).select(); throw new Error("Copy the link from the field."); }
      toast("Link copied");
    },
  });
  $("#link", d).addEventListener("focus", (e) => e.target.select());
}
const bindShare = (some) => { for (const b of $$("[data-share]")) b.addEventListener("click", () => orToast(shareDialog(some.find((s) => s.id === b.dataset.share)))); };
const orToast = (p) => p.catch((x) => { if (!(x instanceof Halt)) toast(x.message); });

/** Training with a date reads "CPR, May 2026". */
const trained = (name, on) => esc(name) + (on ? '<span class="when">, ' + MONTHS[Number(on.slice(5, 7)) - 1] + " " + esc(on.slice(0, 4)) + "</span>" : "");

/**
 * The box beside a student's page: a date, times, kids and the price, then a request or a message to their parent.
 * free gives the hours open on a date, state how the calendar shows it. bind takes the calendar on the page, if
 * there is one, and gives what choosing a date in it does.
 */
function bookBox(s, { free, state, title, months }) {
  const q = S.q;
  const parent = s.limited ? "their parent" : parentOf(s.first_name, s.parent_is);
  const pick = { day: free(q.day) ? q.day : "", start: "", end: "", who: {} };
  // The kids searched for, as far as this sitter watches them.
  const ages = Object.keys(WHO).filter((k) => !s.ages.length || s.ages.includes(k));
  usualKids(q);
  for (const k of ages) pick.who[k] = Math.min(q.who[k], s.max_kids - total(pick.who));
  if (pick.day && q.start && q.end) {
    const c = free(pick.day);
    if (c.spans.some(([a, b]) => q.start >= a && endOf(q.start, q.end) <= endOf(a, b)) && hoursBetween(q.start, q.end) <= s.max_hours && !isGone(pick.day, q.start)) { pick.start = q.start; pick.end = q.end; }
  }
  const place = isHome(q.where) ? "your home" : "that address";
  // Coming there is what is expected, so only the other case is said.
  const area = s.limited || s.in_area !== false ? "" : '<p class="note">' + esc(s.first_name) + " does not come to " + place + ".</p>";
  return {
    pick,
    html: '<p class="price"><strong id="b-price"></strong><span id="b-unit"></span></p>' +
      '<div class="book-grid"><button type="button" class="book-cell wide" id="b-day"><span>Date</span><strong></strong></button>' +
      '<label class="book-cell"><span>Start</span><select id="b-start"></select></label>' +
      '<label class="book-cell"><span>End</span><select id="b-end"></select></label>' +
      '<button type="button" class="book-cell wide" id="b-kids" aria-expanded="false" aria-controls="b-who"><span>Kids</span><strong></strong></button></div>' +
      '<div class="book-who" id="b-who" role="group" aria-label="Kids" hidden><div></div><p class="sub small max">Max ' + esc(s.max_kids) + "</p></div>" +
      (s.level === "helper" ? '<label class="check"><input type="checkbox" id="b-home"><span>A parent will be home the whole time</span></label>' : "") +
      area + (s.limited && s.my_request ? "" : '<button type="button" class="btn primary" id="ask"' + (s.in_area === false ? " disabled" : "") + ">Request</button>") +
      '<button type="button" class="btn" id="msg">Message ' + esc(parent) + "</button>" +
      '<p class="sub small center">' + (s.limited ? "Their parent says whether they are free" : esc(parent) + ", " + esc(first(s.parent.name)) + ", answers messages") + "</p>",
    bind(cal) {
      const st = $("#b-start");
      const en = $("#b-end");
      const draw = () => {
        const c = pick.day ? free(pick.day) : null;
        $("#b-day strong").textContent = pick.day ? fmtDay(pick.day) : "Add a date";
        $("#b-day strong").classList.toggle("set", !!pick.day);
        st.disabled = en.disabled = !c;
        st.innerHTML = '<option value="">' + (c ? "Time" : "") + "</option>" + options(c ? c.spans.flatMap(([a, b]) => halfHours(a, b).slice(0, -1).filter(([v]) => v >= a && !isGone(pick.day, v))) : [], pick.start);
        let ends = [];
        if (c && pick.start) {
          const [a, b] = c.spans.find(([x, y]) => pick.start >= x && minsOf(pick.start) < endOf(x, y));
          ends = halfHours(pick.start, clock(Math.min(endOf(a, b), minsOf(pick.start) + s.max_hours * 60))).slice(1);
        }
        if (!ends.some(([v]) => v === pick.end)) pick.end = "";
        en.disabled = !ends.length;
        en.innerHTML = '<option value="">' + (ends.length ? "Time" : "") + "</option>" + options(ends, pick.end);
        const kids = kidsOf(pick);
        $("#b-kids strong").textContent = kids ? inWords(pick.who, WHO_ONE) : "Add kids";
        $("#b-kids strong").classList.toggle("set", !!kids);
        const price = priceFor(s, kids);
        const hours = hoursBetween(pick.start, pick.end);
        const many = kids > 1 ? " for " + kids + " kids" : "";
        $("#b-price").textContent = "$" + (hours ? Math.round(price * hours) : price);
        $("#b-unit").textContent = hours ? " total" : "/hr" + many;
      };
      function setDay(day, fromPage) {
        pick.day = day;
        pick.start = pick.end = "";
        if (!fromPage && cal) cal.set(day);
        draw();
        if (fromPage && window.matchMedia("(max-width: 899px)").matches) $(".book").scrollIntoView({ block: "center" });
        st.focus({ preventScroll: true });
      }
      const chooseDay = () => dayDialog(title, { picked: pick.day, months, state, onPick: (day) => setDay(day) });
      $("#b-day").addEventListener("click", chooseDay);
      st.addEventListener("change", () => { pick.start = st.value; draw(); });
      en.addEventListener("change", () => { pick.end = en.value; draw(); });
      const openKids = (open) => {
        $("#b-who").hidden = !open;
        $("#b-kids").setAttribute("aria-expanded", open ? "true" : "false");
      };
      stepper($("#b-who > div"), whoItems(ages), pick.who, { max: s.max_kids, onChange: draw });
      $("#b-kids").addEventListener("click", () => openKids($("#b-who").hidden));
      // One request at a time goes to a family not known, so there is none to send while one waits.
      if ($("#ask")) $("#ask").addEventListener("click", () => {
        if (!pick.day) return chooseDay();
        if (!pick.start || !pick.end) { toast("Choose a start and an end."); (pick.start ? en : st).focus(); return; }
        if (!kidsOf(pick)) { openKids(true); toast("Add the kids."); $("#b-who button:not([disabled])").focus(); return; }
        const home = $("#b-home");
        if (home && !home.checked) { toast("A Mother's Helper needs a parent at home."); home.focus(); return; }
        requestDialog(s, pick);
      });
      $("#msg").addEventListener("click", () => messageDialog({ sitter_id: s.id }, s.parent || null, parent));
      draw();
      return (day) => setDay(day, true);
    },
  };
}

/** What a family with no connection sees of a student, and how to ask. Whether they are free is for their parent to say, so every date can be asked for. */
function limitedPage(s, ahead) {
  const last = addDays(today(), 365);
  const box = bookBox(s, { free: (day) => (day && day >= today() && day <= last ? { spans: [["06:00", LATEST]] } : undefined), state: (day) => ({ open: day <= last, says: "" }), title: "Choose a date", months: 12 });
  const comes = s.level !== "with_adult";
  return {
    title: calledAs(s),
    html: '<div class="profile"><div class="profile-head"><div class="head"><div class="who">' + backTo("/sitters" + queryString(S.q), "Find a sitter") + avatar(s, "small") + "<div><h1>" + esc(calledAs(s)) + '</h1><p class="lead">' + esc(LEVEL[s.level]) + "</p>" + (s.sits ? '<p class="record">' + plural(s.sits, "sit", "sits") + "</p>" : "") + "</div></div></div>" +
      '<p class="note block-s">Their name and full page are hidden until you connect with their parent or someone you know knows them. <a href="/parents">Find parents you know</a></p>' + ahead + '</div>' +
      '<div class="profile-side"><div class="sticky"><div class="book">' + box.html + "</div></div></div>" +
      '<div class="profile-body">' + trainingTags(s.training.map((k) => TRAINING[k])) +
      '<ul class="rows boxed block-s">' + sitterRow(LEVEL_ICON[s.level], "Up to " + plural(s.max_kids, "kid", "kids") + " at once", LEVEL_SAYS[s.level].trim()) + sitterRow("clock", "Up to " + fmtHours(s.max_hours) + " at a time", "") +
      (comes ? sitterRow("people", "Their parent may come along", "At least for the first time") : "") +
      (s.away == null ? "" : sitterRow("pin", esc(awaySay(s.away)), "")) + (s.hired_at ? sitterRow("handshake", esc(hiredSay(s)), "") : "") + "</ul>" + agesBlock(s) + reportButton({ sitter_id: s.id }) + "</div></div>",
    bind() {
      box.bind();
      bindReport(main);
    },
  };
}
const sitterRow = (ic, strong, sub, more = "") => "<li>" + icon(ic) + "<div><strong>" + strong + "</strong>" + (sub ? "<span>" + sub + "</span>" : "") + "</div>" + more + "</li>";
const trainingTags = (some) => (some.length ? '<ul class="tags block" aria-label="Training">' + some.map((x) => "<li>" + icon("check") + "<span>" + x + "</span></li>").join("") + "</ul>" : "");
const agesBlock = (s) => (s.ages.length ? '<section class="block"><h2>Ages</h2><ul class="ages">' + Object.keys(WHO).filter((k) => s.ages.includes(k)).map((k) =>
  '<li class="age-' + k + '">' + pic(k) + "<strong>" + WHO[k][0] + "</strong><span>" + WHO[k][1] + "</span></li>").join("") + "</ul></section>" : "");
/** One line for what this member has ahead with a sitter and waits to hear about. One booking opens itself, and more open Bookings with only those of the sitter. */
async function aheadWith(s) {
  if (!s.my_request) return "";
  const some = (await api("requests")).requests.filter((r) => r.asked && r.sitter_id === s.id && ["sent", "accepted"].includes(r.status) && !isOver(r)).sort((a, b) => (a.day + a.start).localeCompare(b.day + b.start));
  if (!some.length) return "";
  // Dates asked for together are one of them.
  const count = (status) => some.filter((r) => r.status === status).reduce((n, r) => n + 1 + (r.more || 0), 0);
  const [booked, waits] = [count("accepted"), count("sent")];
  const next = some.find((r) => r.status === (booked ? "accepted" : "sent"));
  const one = booked + waits === 1;
  const says = !booked ? "You sent " + (waits > 1 ? waits + " requests" : "a request") + " for " : "You have " + (booked > 1 ? booked + " upcoming bookings" : "an upcoming booking") + " with ";
  return '<a class="ahead" href="/bookings' + (one ? "/" + esc(next.id) : "?with=" + esc(s.id)) + '">' + icon("bookings") + "<span><strong>" + says + esc(next.sitter) + "</strong><span>" +
    (booked + waits > 1 && (booked || waits) > 1 ? "Next is " : "") + whenOf(next) + (one ? (booked && !next.change ? "" : wordOf(next)) : booked && waits ? DOT + plural(waits, "request", "requests") + " waiting" : "") + "</span></span>" + icon("right") + "</a>";
}
async function sitterPage(id, then) {
  const q = S.q;
  if (!q.where && S.me.located) q.where = S.me.address;
  let got;
  try {
    got = await api("sitter", { id, where: q.where });
  } catch (x) {
    // An address that could not be found should not hide the sitter.
    if (x instanceof Halt || !q.where || /no longer here/.test(x.message)) throw x;
    got = await api("sitter", { id });
  }
  const s = got.sitter;
  const ahead = await aheadWith(s);
  if (s.limited) return limitedPage(s, ahead);
  const who = first(s.parent.name);
  const mineRec = s.recommendations.find((r) => r.mine);
  const free = new Map(s.calendar.map((c) => [c.day, c]));
  const hoursOn = (c) => c.spans.map(([a, b]) => fmtHoursOf(a, b)).join(" and ");
  const state = (day) => (free.has(day) ? { open: true, says: hoursOn(free.get(day)) } : { open: false, struck: true, says: "not free" });
  const box = s.mine ? null : bookBox(s, { free: (day) => free.get(day), state, title: "When " + s.first_name + " is free", months: 4 });
  const book = s.mine
    ? '<p class="price"><strong>$' + esc(s.rate) + '</strong><span>/hr</span></p><a class="btn primary" href="/family/' + esc(s.id) + '">Availability</a><a class="btn" href="/family/' + esc(s.id) + '/edit/name">Edit</a>' + (s.draft || !isShown(s) ? "" : '<button type="button" class="btn" id="share">Share link</button>')
    : box.html;
  const trainings = s.training.map((k) => trained(TRAINING[k], s.training_on[k])).concat(s.training_other.map((x) => trained(x.name, x.on)));
  const more = [["Can help with", esc(capital(s.helps.map((h) => HELPS[h].toLowerCase()).join(", ")))], ["Skills", esc(s.skills)], ["Family's schools and groups", s.schools.map((x) => esc(x.name)).join("<br>")]].filter(([, v]) => v);
  // How much others have asked for them, in one line under the name. The referrals are further down.
  const record = [s.sits ? plural(s.sits, "sit", "sits") : "", s.recommendations.length ? '<button type="button" class="linkish" id="to-refs">' + plural(s.recommendations.length, "referral", "referrals") + "</button>" : ""].filter(Boolean).join(DOT);
  return {
    title: s.first_name,
    html: '<div class="profile"><div class="profile-head">' +
      '<div class="head"><div class="who">' + backTo("/sitters" + queryString(q), "Find a sitter") + avatar(s, "small") + "<div><h1>" + esc(s.first_name) + '</h1><p class="lead">' + gradeLine(s) + "</p>" + (record ? '<p class="record">' + record + "</p>" : "") + "</div></div>" + '<div class="head-side">' + (s.sits ? "" : '<span class="mark known">New</span>') + heart(s, true) + "</div></div>" +
      marks(s) + ahead + "</div>" +
      '<div class="profile-side"><div class="sticky"><div class="book">' + book + "</div></div></div>" +
      '<div class="profile-body">' + (s.about ? '<section class="block"><h2>About ' + esc(s.first_name) + '</h2><p class="prose block-s">' + esc(s.about) + "</p></section>" : "") +
      trainingTags(trainings) +
      '<ul class="rows boxed ' + (trainings.length ? "block-s" : "block") + '">' +
      (s.level === "sitter" ? sitterRow("one", "Up to " + plural(s.max_kids, "kid", "kids") + " at once", "")
        : sitterRow(LEVEL_ICON[s.level], esc(LEVEL[s.level]), LEVEL_SAYS[s.level] + "Up to " + plural(s.max_kids, "kid", "kids") + " at once")) +
      sitterRow("clock", "Up to " + fmtHours(s.max_hours) + " at a time", getsHome(s)) +
      (keptSay(s.sits, s.canceled) ? sitterRow("check", keptSay(s.sits, s.canceled), s.canceled ? s.canceled + " canceled by " + esc(parentOf(s.first_name, s.parent_is)) : "") : "") +
      sitterRow("one", '<span class="names">' + person(s.parent) + "</span> is " + esc(parentOf(s.first_name, s.parent_is)),
        (s.mine ? [] : tieLines({ ...s.tie, known: false }, who)).concat(s.second ? "With " + s.second : []).map(esc).join("<br>"), s.mine ? "" : knowButton(s.parent, s.tie)) +
      (s.hired_at ? sitterRow("handshake", esc(hiredSay(s)), "") : "") +
      (s.hired ? sitterRow("clock", '<span class="names"><a href="/hired/' + esc(s.id) + '">You hired ' + esc(s.first_name) + "</a></span> " + plural(s.hired, "time", "times"), "") : "") +
      "</ul>" +
      agesBlock(s) +
      (more.length ? '<section class="block"><h2>More</h2><dl class="boxed table">' + more.map(([k, v]) => "<div><dt>" + k + "</dt><dd>" + v + "</dd></div>").join("") + "</dl></section>" : "") +
      '<section class="block"><h2>When ' + esc(s.first_name) + ' is free</h2><div id="cal"></div></section>' +
      '<section class="block" id="refs"><h2 tabindex="-1">Referrals</h2>' +
      (s.recommendations.length ? "<ul>" + s.recommendations.map((r) => recRow(r, ", " + relationSays(r.relation, s.first_name), s.mine)).join("") + "</ul>"
        : '<p class="sub">Nobody yet.</p>') +
      (s.dropped ? '<p class="sub small block-s">' + plural(s.dropped, "referral", "referrals") + " removed by " + esc(parentOf(s.first_name, s.parent_is)) + "</p>" : "") +
      (s.mine ? (s.draft || !isShown(s) ? "" : '<p class="block"><button type="button" class="btn" id="ask-ref">Ask for a referral</button></p>')
        : "") + "</section>" +
      (s.mine ? "" : reportButton({ sitter_id: s.id })) + "</div></div>",
    bind() {
      let choose = () => {};
      const cal = calendar($("#cal"), { picked: box ? box.pick.day : "", months: 4, state, onPick: (day) => choose(day) });
      if (box) choose = box.bind(cal);
      if ($("#to-refs")) $("#to-refs").addEventListener("click", () => { $("#refs").scrollIntoView(); $("#refs h2").focus({ preventScroll: true }); });
      const share = $("#share");
      if (share) share.addEventListener("click", () => orToast(shareDialog(s)));
      const askRef = $("#ask-ref");
      if (askRef) askRef.addEventListener("click", () => orToast(askReferralDialog(s)));
      // Someone asked for a referral arrives with it open.
      if (then === "refer") {
        history.replaceState(null, "", BASE + "/sitters/" + id);
        if (s.may_refer) recommendDialog(s, mineRec, true);
      }
      bindReport(main);
      for (const b of $$("[data-drop-rec]")) b.addEventListener("click", async () => {
        if (!(await confirmFirst("Remove this referral?", "They will not be able to write another for " + s.first_name + ". This page will say that a referral was removed, not whose.", "Remove"))) return;
        await orToast(api("drop_referral", { id: b.dataset.dropRec }));
        render();
      });
    },
  };
}

// ---- bookings ----

/** Whether a sit is over, by the reader's own clock. */
function isOver(r) {
  if (!r.day) return false;
  const d = new Date();
  const now = today() + " " + pad(d.getHours()) + ":" + pad(d.getMinutes());
  return (r.end && r.start && endOf(r.start, r.end) >= 1440 ? addDays(r.day, 1) : r.day) + " " + (r.end || "24:00") <= now;
}
/** What a request's state is called, as its reader sees it. */
const stateOf = (r) => (r.change === "theirs" && !isOver(r) ? ["sent", "Change asked"] : r.status === "accepted" && isOver(r) ? ["done", ""] : r.status === "sent" && isOver(r) ? ["declined", "Expired"]
  : r.status === "sent" ? ["sent", "Waiting"] : [r.status, STATUS[r.status]]);
/** The same in a line, after a dot. One that is over and went as booked says nothing. */
const wordOf = (r) => { const [k, says] = stateOf(r); return says ? DOT + '<span class="word ' + k + '">' + says + "</span>" : ""; };
/** Whose booking it is: the sitter this member hires, or the parent who hires with the member's own student in the corner. */
const bookingFace = (r) => (!r.avatar ? '<span class="ava small all">' + icon("one") + "</span>" : r.asked ? avatar(r, "small") : '<span class="duo">' + initialOf(r.other.id ? r.other.name : "?") + avatar(r, "tiny") + "</span>");

// Bookings, Messages and Notifications are a list at the left and one of its lines open at the right. On a phone they are two pages.
const WIDE = window.matchMedia("(min-width: 900px)");
const isWide = () => WIDE.matches;
WIDE.addEventListener("change", () => { if ($(".panes")) render(); });
/** A line of the list. The whole of it is a link. */
const paneRow = ({ href, on, unread, face, text, at }) => '<li class="thread' + (unread ? " unread" : "") + '"><a href="' + esc(href) + '"' + (on ? ' aria-current="page"' : "") + ">" + face + '<span class="thread-text">' + (at ? '<span class="small thread-at">' + esc(fmtSent(at)) + "</span>" : "") + text + unreadSay(unread) + "</span></a></li>";
/** The arrow before a title, to the page this one came from. In the panes, what a wide screen shows beside its list has it on a phone alone. */
const backTo = (href, says, on = "") => '<a class="back ' + on + '" href="' + href + '" aria-label="Back to ' + says + '">' + icon("back") + "</a>";
/** find is { says, run }: what the search box says, and what gives the list, as HTML, for what was typed. */
function panes(name, { view, list, more = "", find, empty, bind, key = name }) {
  const h = view ? "h2" : "h1";
  const top = '<div class="head pane-head"><' + h + ' class="pane-name">' + name + "</" + h + ">" + more;
  const head = top + "</div>";
  const glass = () => '<button type="button" class="find" aria-expanded="false" aria-label="' + find.says + '">' + icon("sitters") + "</button>";
  if (!list && !view) return { title: name, html: head + '<p class="empty">' + empty + "</p>", bind };
  return {
    title: view ? view.title : name,
    paned: true,
    html: '<div class="panes' + (view ? " open" : "") + '"><section class="pane-list" aria-label="' + name + '">' + (find && list ? top + '<input type="search" class="pane-find" maxlength="80" autocomplete="off" placeholder="' + find.says + '" aria-label="' + find.says + '">' + glass() + "</div>" : head) +
      '<div class="pane-rows">' + (list || '<p class="empty">' + empty + "</p>") + '</div><div class="pane-found" hidden></div><p class="sr" role="status"></p>' + '</section><div class="pane-main">' + (view ? view.html : "") + "</div></div>",
    bind() {
      if (bind) bind();
      if (view && view.bind) view.bind();
      // The list stays where it was while its lines are opened.
      const box = $(".pane-list");
      if (find && list) bindFind(key, find, box);
      box.scrollTop = S.scrolled[key] || 0;
      box.addEventListener("scroll", () => { S.scrolled[key] = box.scrollTop; });
      const on = $('.thread [aria-current="page"]', box);
      if (on && isWide() && (on.offsetTop < box.scrollTop || on.offsetTop + on.offsetHeight > box.scrollTop + box.clientHeight)) box.scrollTop = on.offsetTop - 80;
    },
  };
}
/** The search over a list. It opens from the magnifying glass, lists what matches as it is typed, and stays open while what it found is read. */
function bindFind(name, { says, run }, box) {
  const [head, input, button, rows, found, status] = [".pane-head", ".pane-find", ".find[aria-expanded]", ".pane-rows", ".pane-found", "[role=status]"].map((x) => $(x, box));
  let asked = 0;
  let timer;
  const draw = async (typed) => {
    const mine = ++asked;
    const text = S.find ? S.find.text.trim() : "";
    let html = "";
    const put = () => {
      rows.hidden = !!text;
      found.hidden = !text;
      found.innerHTML = text ? html || '<p class="empty">Nothing found</p>' : "";
      status.textContent = text ? plural($$(".thread", found).length, "result", "results") : "";
    };
    if (text) {
      try { html = await run(text, (some) => { if (mine === asked) { html = some; put(); } }); } catch (x) { if (x instanceof Halt) return; html = '<p class="empty">' + esc(x.message) + "</p>"; }
      if (mine !== asked) return;
    }
    put();
    if (typed) box.scrollTop = 0; else box.scrollTop = S.scrolled[name] || 0;
  };
  const open = (on) => {
    head.classList.toggle("finding", on);
    button.setAttribute("aria-expanded", on);
    button.setAttribute("aria-label", on ? "Close search" : says);
    button.innerHTML = icon(on ? "close" : "sitters");
  };
  const shut = () => {
    if (!S.find) return;
    clearTimeout(timer);
    S.find = null;
    input.value = "";
    open(false);
    draw(true);
    button.focus();
  };
  button.addEventListener("click", () => {
    if (S.find) return shut();
    S.find = { name, text: "" };
    open(true);
    input.focus();
  });
  input.addEventListener("input", () => {
    if (!S.find) return;
    S.find.text = input.value;
    clearTimeout(timer);
    timer = setTimeout(() => draw(true), 150);
  });
  S.unfind = shut;
  if (S.find && S.find.name === name) { input.value = S.find.text; open(true); draw(); } else S.find = null;
}
document.addEventListener("keydown", (e) => { if (e.key === "Escape" && S.unfind && !$("dialog[open]")) S.unfind(); });
/** Whether each word typed begins a word of the text. */
const onlyWords = (text) => text.toLowerCase().replace(/['’]/g, "").replace(/[^\p{L}\p{N}]+/gu, " ").trim();
const hasWords = (text, typed) => !!onlyWords(typed) && onlyWords(typed).split(" ").every((w) => (" " + onlyWords(text)).includes(" " + w));
const unreadSay = (is) => (is ? '<span class="sr"> (' + (is === true ? "unread" : is) + ")</span>" : "");
const boxOf = (r) => (r.status === "declined" || r.status === "canceled" || isOver(r) ? "past" : r.status === "sent" || r.change === "theirs" ? "waiting" : "upcoming");

// Every sit asked for, sorted by what it needs. A member who both
// hires and has sitters, or has several sitters, can look at one at a time.
/** Bookings beside their calendar, or one of them in its place. On a phone the calendar is a page of its own, at /bookings/calendar. */
async function bookingsPage(id) {
  if (id === "calendar" && isWide()) return moveTo("/bookings");
  const view = id && id !== "calendar" ? await bookingPage(id) : null;
  if (view && view.to) return view;
  // The calendar is beside the list with no booking open, and on a phone it is a page of its own.
  const dates = !view && (id || isWide());
  const [{ requests }, { sits }] = await Promise.all([api("requests"), dates ? api("sits") : { sits: [] }]);
  const mine = new Map();
  for (const r of requests) if (!r.asked && r.sitter_id) mine.set(r.sitter_id, r);
  const hires = requests.some((r) => r.asked);
  // A sitter's page leads here to the bookings with that sitter alone.
  const link = new URLSearchParams(location.search).get("with");
  if (link) { S.who = link; history.replaceState(null, "", BASE + here()); }
  const seen = (r) => !S.who || (S.who === "hire" ? r.asked : r.sitter_id === S.who);
  // Dates asked for together are one line, whichever of them is open.
  const opened = view && (requests.find((r) => r.id === view.id) || requests.find((r) => view.dates.includes(r.id)));
  // One opened from somewhere else may not be among those last looked at. The list changes to the ones it is among.
  if (opened && !seen(opened)) S.who = opened.asked ? "hire" : opened.sitter_id;
  const hired = requests.find((r) => r.asked && r.sitter_id === S.who);
  const views = [["", "All", ""]].concat(hires ? [["hire", "My babysitters", ""]] : [], (hired ? [hired] : []).concat([...mine.values()]).map((r) => [r.sitter_id, capital(r.sitter), avatar(r, "tiny")]));
  if (!views.some(([k]) => k === S.who)) S.who = "";
  // What the number at the top counts: what this member has to answer, and what changed since they looked.
  const counts = (r) => r.unread || (boxOf(r) === "waiting" && (!r.asked || r.change === "theirs"));
  // What waits for an answer first, then what is ahead, the soonest first, then what is over, the newest first.
  const inOrder = (some) => {
    const of = (k) => some.filter((r) => boxOf(r) === k);
    return of("waiting").concat(of("upcoming").sort((a, b) => (a.day + a.start).localeCompare(b.day + b.start)), of("past").sort((a, b) => b.day.localeCompare(a.day)));
  };
  const row = (r) => paneRow({ href: "/bookings/" + r.id, on: r === opened, unread: r.unread || (counts(r) ? "needs your answer" : false), face: bookingFace(r),
    text: '<span><span class="thread-title">' + esc(capital(r.asked ? r.sitter : r.other.name)) + "</span>" + (r.asked ? "" : '<span class="sr"> for ' + esc(r.sitter) + "</span>") + wordOf(r) + "</span>" + (r.day ? "<span>" + whenOf(r) + (r.more ? " and " + r.more + " more" : "") + "</span>" : "") });
  const listOf = (some) => (some.length ? '<ul class="threads">' + inOrder(some).map(row).join("") + "</ul>" : "");
  const list = () => (views.length > 2 ? '<div class="chips">' + views.map(([k, label, pic]) => '<button type="button" class="chip" data-view="' + esc(k) + '" aria-pressed="' + (k === S.who) + '">' + pic + esc(label) + "</button>").join("") + "</div>" : "") + listOf(requests.filter(seen));
  // A search goes through all of them, by the names, the date in words and how it stands.
  const words = (r) => [r.sitter, r.other.name, dateOf(r.day).toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric", year: "numeric" }), stateOf(r)[1]].join(" ");
  const cal = !dates || !requests.length ? null : { title: "Bookings", html: '<div class="pane-top">' + backTo("/bookings", "bookings", "phone-only") + '<h1>Calendar</h1></div><div id="booked"></div>', bind: () => drawCal() };
  const drawCal = () => {
    const dated = sits.filter(seen);
    $("#booked").innerHTML = dated.length ? '<div id="cal" class="cal-wide"></div><ul class="people block" id="month"></ul>' : '<p class="empty">Nothing booked yet.</p>';
    if (dated.length) sitsCalendar($("#cal"), $("#month"), dated);
  };
  return panes("Bookings", { view: view || cal, find: { says: "Search past bookings", run: (text) => listOf(requests.filter((r) => hasWords(words(r), text))) },
    more: requests.length ? '<a class="find phone-only" href="/bookings/calendar" aria-label="Calendar">' + icon("bookings") + "</a>" : "",
    list: requests.length ? '<div id="boxes">' + list() + "</div>" : "", empty: 'Nothing yet. <a href="/sitters">Find a sitter</a>',
    bind() {
      const draw = (focus) => {
        $("#boxes").innerHTML = list();
        for (const b of $$("[data-view]")) b.addEventListener("click", () => { S.who = b.dataset.view; if (cal) drawCal(); draw(S.who); });
        if (focus !== undefined) $('[data-view="' + focus + '"]').focus();
      };
      if (requests.length) draw();
    } });
}

// The sitter's parent confirms someone who joined from their link, or turns them away.
const confirmButtons = (who) => '<div class="actions"><button type="button" class="btn primary" data-confirm="' + esc(who.id) + '">Confirm<span class="sr"> ' + esc(who.name) + '</span></button><button type="button" class="btn" data-turn-away="' + esc(who.id) + '">Decline<span class="sr"> ' + esc(who.name) + "</span></button></div>";
function bindConfirm(people) {
  const act = async (id, yes) => {
    const name = first((people.find((p) => p.id === id) || {}).name);
    if (!(await confirmFirst((yes ? "Confirm " : "Decline ") + name + "?", !yes ? "Your conversation with them is closed, and they cannot open your students' pages." : "Do this only if you know them. Parents you know see your full name and your students' pages.", yes ? "Confirm" : "Decline"))) return;
    try {
      const d = await api("confirm", { id, yes });
      S.me.unread = d.unread;
      S.parents = S.found = null;
      toast(name + (yes ? " confirmed" : " declined") + (d.new_link ? ". " + NEW_LINK : ""));
    } catch (x) { if (x instanceof Halt) return; toast(x.message); }
    drawNav();
    render();
  };
  for (const b of $$("[data-confirm]")) b.addEventListener("click", () => act(b.dataset.confirm, true));
  for (const b of $$("[data-turn-away]")) b.addEventListener("click", () => act(b.dataset.turnAway, false));
}

// House info: what each part is called, a hint, and how much it holds. One line is a single line field.
const HOUSE = { contact: ["Emergency contacts", "Names and phone numbers.", 600], wifi: ["Wifi network", "", 80], wifi_password: ["Wifi password", "", 80],
  health: ["Allergies and medicines", "", 600], routine: ["Food and bedtime", "", 600], other: ["Anything else", "", 1000] };

// A home is whole or not there, and schools are looked for near a whole one.
const myZip = () => (S.me.home ? S.me.home.zip : "");
/** The parts of an address on one line, or null when it is not whole. The ZIP code may be missing. */
const partsOf = (text) => {
  const m = String(text).trim().match(/^(.*[^\s,]),\s*([^,\d]+),\s*([A-Za-z]{2}),?(?:\s+(\d{5})(?:-\d{4})?)?$/);
  return m && STATES.includes(m[3].toUpperCase()) ? { street: m[1], city: m[2].trim(), state: m[3].toUpperCase(), zip: m[4] || "" } : null;
};
const GRADES = Array.from({ length: 14 }, (_, i) => [i - 1, gradeName(i - 1)]);

// What may be said in place of a kid's school. Which it is changes nothing, so it is not kept.
const NO_SCHOOL = ["Homeschool or prefer not to say", "Not in school"];
const NO_SCHOOL_KEYS = ["private", "none"];

/** A kid's grade and school, such as 7th grade, MS 51. */
// The choice not to say a kid's grade, which is kept as none.
const UNSAID = "unsaid";
const schoolLine = (k) => [k.grade === null ? "" : gradeName(k.grade), k.school ? k.school.name : ""].filter(Boolean).join(", ");
const mayBabysit = (k) => k.grade >= 6 && k.grade <= 12;

/**
 * A form in the page for one of the family's kids, new or not. babysits when
 * it is to make them a page. Gives done a new one, and stop leaves it. With
 * plain its fields are the page's own, with no box around them, and are sent from under them.
 */
function kidForm(box, kid, zip, { done, stop = null, babysits = false, plain = false }) {
  const is = kid || { name: "", born: "", usual: false, babysits, school: null, grade: null };
  // Someone with a page others see babysits until the page is removed.
  const asks = !babysits && !(is.sitter && !is.draft);
  const now = new Date().getFullYear();
  box.innerHTML = '<form class="' + (plain ? "" : "panel ") + 'kid-form" novalidate>' + (plain && (kid || !stop) ? "" : "<h3>" + (kid ? "Edit " + esc(kid.name) : babysits ? "Add a student" : plain ? "Another kid" : "Add a kid") + "</h3>") + '<div class="block-s">' +
    field("First name", '<input type="text" name="name" maxlength="40" autocomplete="off" required value="' + esc(is.name) + '">') +
    '<div class="row">' + field("Birth month", '<select name="month"><option value=""></option>' + options(LONG_MONTHS.map((m, i) => [pad(i + 1), m]), is.born.slice(5)) + "</select>") +
    field("Birth year", '<select name="year"><option value=""></option>' + options(Array.from({ length: 19 }, (_, i) => [now - i, now - i]), is.born.slice(0, 4)) + "</select>") + "</div>" +
    '<div id="kid-school" class="field"></div>' +
    '<div class="field" id="kid-grade">' + field("Grade", '<select name="grade"><option value=""></option>' + options([...(asks ? [[UNSAID, "Prefer not to say"]] : []), ...GRADES], is.grade !== null ? is.grade : kid && (is.school || is.no_school) && asks ? UNSAID : "") + "</select>") + "</div>" +
    (asks ? picks("Babysitting", "does", [["needs", "Needs a babysitter"], ["babysits", "Babysits"], ["neither", "Neither"]], !kid ? "" : is.babysits ? "babysits" : is.usual ? "needs" : "neither") + '<p class="sub" id="too-young">Babysitters are in 6th to 12th grade.</p>' : "") + "</div>" +
    '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions">' + (plain ? "" : '<button type="submit" class="btn">' + (kid ? "Save" : "Add") + "</button>") + (stop && !(plain && kid) ? '<button type="button" class="linkish" id="kid-stop">Cancel</button>' : "") + "</div></form>";
  const form = $("form", box);
  const school = mySchoolField($("#kid-school", form), zip, { chosen: is.school || (is.no_school ? { name: NO_SCHOOL[NO_SCHOOL_KEYS.indexOf(is.no_school)] } : null), none: asks ? NO_SCHOOL : NO_SCHOOL.slice(0, 1) });
  // Someone not in school has no grade, and so does not babysit. A homeschooled one may have both.
  const noGrade = () => asks && form.elements.school.value.trim() === NO_SCHOOL[1];
  if (asks) {
    const sits = $('[name=does][value="babysits"]', form);
    const drawGrade = () => {
      const grade = form.elements.grade;
      // Who would rather not say a school is taken not to want to say a grade either, until they choose one.
      if (grade.value === "" && form.elements.school.value.trim() === NO_SCHOOL[0]) grade.value = UNSAID;
      const g = noGrade() ? "" : grade.value;
      sits.disabled = !(g >= 6);
      if (sits.disabled) sits.checked = false;
      $("#too-young", form).hidden = !sits.disabled;
      $("#kid-grade", form).hidden = noGrade();
    };
    form.addEventListener("input", drawGrade);
    drawGrade();
  }
  onSubmit(form, async (v) => {
    if (!v.name) throw new Error("Enter a first name.");
    if (!v.month || !v.year) throw new Error("Choose the month and year.");
    if (noGrade()) v.grade = "";
    const sits = babysits || v.does === "babysits";
    if (((v.school && !NO_SCHOOL.includes(v.school)) || sits) && v.grade === "") throw new Error("Choose a grade.");
    if (sits && !(v.grade >= 6)) throw new Error("Babysitters are in 6th to 12th grade.");
    if (asks && !v.does) throw new Error("Choose whether they need a babysitter, babysit, or neither.");
    const saved = await api("save_kids", { ...(kid ? { id: kid.id } : {}), name: v.name, born: v.year + "-" + v.month, school_id: await school.id(), no_school: NO_SCHOOL_KEYS[NO_SCHOOL.indexOf(v.school)] || null, grade: v.grade === UNSAID ? "" : v.grade, ...(asks ? { usual: v.does === "needs", babysits: v.does === "babysits" } : { usual: is.usual, babysits: true }) });
    const had = S.me.kids.map((k) => k.id);
    keepKids(saved);
    toast("Saved");
    form.clean();
    done(saved.kids.find((k) => !had.includes(k.id)));
  });
  watch(form, false);
  if ($("#kid-stop", form)) $("#kid-stop", form).addEventListener("click", () => { form.clean(); stop(); });
  return form;
}
function keepKids(d) {
  S.me.kids = d.kids;
  S.me.schools = d.schools;
  S.q.touched = false;
}

/**
 * The family's kids in a box, to add, change and remove, one form at a time.
 * Without any, the form is there from the start. While signing up, its fields
 * are the step's own, and the button beside Continue keeps one kid and asks for the next.
 */
function kidsBox(box, changed = () => {}) {
  // Where a kid's page as a babysitter is, or where to make one.
  const page = (k) => (S.joining ? "" : k.sitter ? '<a href="/sitters/' + esc(k.sitter) + '">Babysitter page<span class="sr"> of ' + esc(k.name) + "</span></a>" : k.babysits && mayBabysit(k) ? '<a href="/family/new?kid=' + esc(k.id) + '">Set up babysitter page<span class="sr">, ' + esc(k.name) + "</span></a>" : "");
  const line = (k) => [schoolLine(k), !S.joining ? "" : k.babysits ? "Babysits" : k.usual ? "Needs a babysitter" : ""].filter(Boolean);
  // on is the kid being changed, or "new".
  const draw = (on = S.me.kids.length ? "" : "new") => {
    const kids = S.me.kids;
    box.innerHTML = (kids.length ? '<ul class="people">' + kids.map((k) => (k.id === on ? '<li class="kid-on" id="kid-form"></li>' : "<li><span><strong>" + esc(k.name) + "</strong>, " + esc(ageOf(k)) + line(k).map((x) => '<span class="sub block-line">' + esc(x) + "</span>").join("") +
      '</span><span class="kid-does">' + page(k) + '<button type="button" class="linkish" data-kid="' + esc(k.id) + '">Edit<span class="sr"> ' + esc(k.name) + '</span></button><button type="button" class="linkish" data-drop-kid="' + esc(k.id) + '">Remove<span class="sr"> ' + esc(k.name) + "</span></button></span></li>")).join("") + "</ul>" : "") +
      (on === "new" ? (S.me.home ? '<div class="block-s" id="kid-form"></div>' : '<p class="note"><a href="/account">Add your home address</a> first, to see the schools near you.</p>') : !on && !S.joining && kids.length < 8 ? '<div class="actions block-s"><button type="button" class="btn" id="add-kid">Add a kid</button></div>' : "");
    // While signing up, a kid being changed has no button to save, so going to another saves it.
    const left = () => (S.joining && on && on !== "new" ? !unsaved() || unsaved().send() : mayLeave());
    const turn = async (to) => { if (await left()) { draw(to); if ($("[name=name]", box)) $("[name=name]", box).focus(); } };
    if ($("#kid-form", box)) kidForm($("#kid-form", box), kids.find((k) => k.id === on), myZip(), { plain: S.joining, done: () => { if (S.joining && on === "new" && S.me.kids.length < 8) { draw(on); $("[name=name]", box).focus(); } else draw(""); changed(); }, stop: kids.length ? () => draw("") : null });
    const add = $("#add-kid");
    if (add) {
      add.hidden = S.joining && kids.length > 7;
      add.onclick = () => (on === "new" ? $(".kid-form", box).requestSubmit() : turn("new"));
    }
    for (const b of $$("[data-kid]", box)) b.addEventListener("click", () => turn(b.dataset.kid));
    for (const b of $$("[data-drop-kid]", box)) b.addEventListener("click", async () => {
      if (!(await left())) return;
      const kid = S.me.kids.find((k) => k.id === b.dataset.dropKid);
      if (!(await confirmFirst("Remove " + kid.name + "?", "", "Remove"))) return;
      await orToast(api("save_kids", { id: kid.id, remove: true }).then(keepKids));
      draw();
      changed();
    });
  };
  draw();
}

/** The other schools and groups a family is known at, and a field to add one. Gives back what adds one still in the field. */
function groupsBox(box) {
  box.innerHTML = '<ul class="people" id="other-schools"></ul><div class="block-s" id="add-school"></div>';
  let at = null;
  const save = async (what) => { S.me.schools = (await api("save_school", what)).schools; draw(); };
  // One just added to the site is the family's already.
  const adds = async (id) => (S.me.schools.some((x) => x.id === id) ? draw() : save({ id }));
  const draw = () => {
    const err = $(".wizard-body > .error");
    if (err) err.hidden = true;
    const others = S.me.schools.filter((x) => !x.by_kid);
    $("#other-schools").hidden = !others.length;
    $("#other-schools").innerHTML = others.map((x) => "<li><span>" + esc(x.name) + '<span class="sub">, ' + esc(x.city) + '</span></span><button type="button" class="linkish" data-drop-school="' + esc(x.id) + '">Remove<span class="sr"> ' + esc(x.name) + "</span></button></li>").join("");
    for (const b of $$("[data-drop-school]")) b.addEventListener("click", () => orToast(save({ id: b.dataset.dropSchool, remove: true })));
    at = mySchoolField($("#add-school"), myZip(), { label: "Add a school or group", groups: true, skip: S.me.schools.map((x) => x.id), picked: (x) => orToast(save({ id: x.id })), adds: async (v) => adds(await idOfSchool(v)) });
  };
  draw();
  return async () => { const id = await at.id(); if (id) await adds(id); };
}

// What is said of kids and of groups, joining and later.
const KIDS_SAY = "Other parents do not see a kid's name unless you list them as a babysitter or book a sitter for them.";
const GROUPS_SAY = "Schools your kids used to go to, a place of worship, a soccer league. Other parents see a group only if they are in it too.";

/** The kids, where they go to school, and where else families know them. */
function kidsPage() {
  return {
    title: "Kids and schools",
    html: section("Settings", "/kids") + '<div class="narrow">' +
      (S.me.new_year && S.me.kids.some((k) => k.grade !== null) ? '<div class="note" id="new-year"><p>Every grade went up by one on July 1. Are the schools and grades still right?</p><div class="actions block-s"><button type="button" class="btn" id="year-ok">Yes, they are right</button></div></div>' : "") +
      '<section class="block"><h2>Kids</h2><p class="sub">' + KIDS_SAY + ' Grades go up on July 1.</p><div id="kids" class="block-s"></div></section>' +
      (S.me.home ? '<section class="block"><h2>Other schools and groups</h2><p class="sub">' + GROUPS_SAY + '</p><div id="groups" class="block-s"></div></section>' : "") + "</div>",
    bind() {
      const groups = () => S.me.home && groupsBox($("#groups"));
      kidsBox($("#kids"), groups);
      groups();
      if ($("#year-ok")) $("#year-ok").addEventListener("click", () => orToast(api("save_kids", { checked: true }).then((d) => { keepKids(d); S.me.new_year = false; $("#new-year").remove(); })));
    },
  };
}

/** What every sitter needs to know, kept once and shown with each booking. */
async function housePage() {
  const { house } = await api("house");
  return {
    title: "House info",
    html: section("Settings", "/house") + '<div class="narrow"><p class="sub">A sitter\'s parent sees this from when they accept until the day after the booking.</p><form id="house" class="block" novalidate>' +
      Object.entries(HOUSE).map(([k, [label, hint, size]]) => field(label, size > 80 ? '<textarea name="' + k + '" maxlength="' + size + '">' + esc(house[k]) + "</textarea>"
        : '<input type="text" name="' + k + '" maxlength="' + size + '" autocomplete="off" autocapitalize="none" spellcheck="false" value="' + esc(house[k]) + '">', hint)).join("") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Save</button></div></form></div>',
    bind() {
      onSubmit($("#house"), async (v) => {
      // Only what was changed is sent, so that two parents do not undo each other.
      await api("save_house", Object.fromEntries(Object.keys(HOUSE).filter((k) => v[k] !== house[k]).map((k) => [k, v[k]])));
      Object.assign(house, v);
      toast("Saved");
    });
      watch($("#house"));
    },
  };
}

// The emails a member may turn off, and the admin's own.
const MAILS = [["requests", "Requests", "New requests, and answers to yours."], ["reminders", "Reminders", "The day before a booking."], ["after", "How it went", "After the first booking with a sitter or a family."]];
const PARENT_MAILS = [["messages", "Messages", "When a parent writes to you."], ["referrals", "Referral requests", "When a parent asks you to write one."], ["links", "New from your link", "When someone joins from your student's link."]];
const ADMIN_MAILS = [["admin_join", "Waitlist", "When someone asks to join."], ["admin_school", "Schools", "When a parent adds one."], ["admin_report", "Concerns", "When a parent reports one."], ["admin_looks", "Unusual activity", "When a parent opens 200 pages in a day, or a new one adds several schools."]];
const DIGESTS = [["daily", "Daily", "Only when there is something new."], ["weekly", "Weekly", "Mondays."], ["monthly", "Monthly", "The first of the month."]];

// What goes to everyone, whatever they stopped.
const ALWAYS_SENT = "sign-in codes, date changes to answer, cancellations, and messages from us";

/** Where the link at the foot of an email leads. It works signed in or out, and opening it changes nothing. */
function unsubscribePage(token, done) {
  return {
    title: "Unsubscribe",
    html: '<section class="narrow"><h1>' + (done ? "You are unsubscribed" : "Unsubscribe from all emails?") + '</h1><p class="block-s">' + (done ? "You will still get " : "Except ") + ALWAYS_SENT + '.</p><p class="error" role="alert" tabindex="-1" hidden></p>' +
      '<div class="actions block-s"><button type="button" class="btn' + (done ? "" : " primary") + '" id="stop-mail">' + (done ? "Turn emails back on" : "Unsubscribe") + '</button><a class="btn" href="/emails">Email settings</a></div></section>',
    bind() {
      $("#stop-mail").addEventListener("click", async (e) => {
        e.target.disabled = true;
        try {
          const { resp, data } = await send("/unsubscribe/" + token, { on: !!done });
          if (!resp.ok) throw new Error((data && data.error) || "That did not go through. Try again in a minute.");
          S.unsubscribed = done ? "" : token;
          if (done) toast("Emails are on");
          render();
        } catch (x) { e.target.disabled = false; const p = $(".error"); p.textContent = x.message; p.hidden = false; p.focus(); }
      });
    },
  };
}

/** What is new that is not a booking or a message, with one of them open beside the list. Opening the page is having seen it. */
async function noticesPage(open) {
  const { notices, unread } = await api("notices");
  S.me.unread = unread;
  drawNav();
  const keyOf = (n) => [n.kind, n.person && n.person.id, n.sitter && n.sitter.id].filter(Boolean).join("-");
  // The page has been seen, and each line still says it is new until it is opened.
  for (const n of notices) if (n.new) S.fresh.add(keyOf(n));
  if (!open && notices.length && isWide()) return moveTo("/notifications/" + keyOf(notices[0]));
  const one = open && notices.find((n) => keyOf(n) === open);
  // One that was answered is not there any more.
  if (open && !one) return moveTo("/notifications");
  S.fresh.delete(open);
  // What each kind says after the parent's name.
  const says = (n) => ({ says: "says they know you", too: "knows you too", here: "joined from your invitation", family: "wrote a referral for your family", grades: "Parents with kids in your kids' grades joined", year: "Grades went up on July 1. Are your kids' schools and grades still right?" }[n.kind]
    || { joined: "joined from " + n.sitter.name + "'s link", ask: "asked you for a referral for " + n.sitter.name, referral: "wrote a referral for " + n.sitter.name }[n.kind]);
  const row = (n) => paneRow({ href: "/notifications/" + keyOf(n), on: n === one, unread: S.fresh.has(keyOf(n)), at: n.at, face: n.person ? initialOf(n.person.name) : '<span class="ava small all">' + icon("schoolhouse") + "</span>",
    text: "<span>" + (n.person ? "<strong>" + esc(n.person.name) + "</strong> " : "") + esc(says(n)) + "</span>" });
  return panes("Notifications", { view: one && await noticeView(one, says(one)), more: '<a href="/emails">Email settings</a>', list: notices.length ? '<ul class="threads">' + notices.map(row).join("") + "</ul>" : "", empty: "Nothing yet." });
}

/** What one notification is about, and what can be done about it. */
async function noticeView(n, says) {
  const back = backTo("/notifications", "notifications", "phone-only");
  const lead = '<p class="sub">' + (n.person ? esc(n.person.name) + " " : "") + esc(says) + (/\?$/.test(says) ? "" : ". " + esc(fmtSent(n.at))) + "</p>";
  const page = (title, body, bind) => ({ title, html: '<div class="pane-top">' + back + "<h1>" + esc(title) + "</h1></div>" + body, bind });
  if (n.kind === "ask") return page("Referral for " + n.sitter.name, lead + '<div class="actions block-s"><a class="btn primary" href="/sitters/' + esc(n.sitter.id) + '/refer">Write it</a><button type="button" class="btn" id="not-now">No thanks</button></div>', () => {
    $("#not-now").addEventListener("click", async () => {
      try { await api("decline_ask", { id: n.sitter.id }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
      go("/notifications", true);
    });
  });
  if (n.kind === "referral") {
    const { sitter: s } = await api("sitter", { id: n.sitter.id });
    const r = s.recommendations.find((x) => x.author.id === n.person.id);
    return page("Referral for " + n.sitter.name, lead + (r && r.note ? '<p class="rec-note">' + esc(r.note) + "</p>" : "") + '<div class="actions block-s"><a class="btn" href="/sitters/' + esc(n.sitter.id) + '">See ' + esc(n.sitter.name) + "'s page</a></div>");
  }
  if (n.kind === "family") {
    const r = (await api("member", { id: S.me.id })).member.referrals.list.find((x) => x.author.id === n.person.id);
    return page("Referral for your family", lead + (r ? '<p class="rec-note">' + esc(r.note) + "</p>" : "") + '<div class="actions block-s"><a class="btn" href="/members/' + esc(S.me.id) + '">See your referrals</a></div>');
  }
  if (n.kind === "year") return page("A new school year", lead + '<div class="actions block-s"><a class="btn primary" href="/kids">Check</a></div>');
  if (n.kind === "grades") {
    const some = (await mayKnow()).people.filter((p) => p.why === "class");
    return page("Parents you may know", lead + '<ul class="people block-s">' + some.map((p) => knowRow(p, whyKnow(p))).join("") + '</ul><p class="block-s"><a href="/parents">See everyone you may know</a></p>');
  }
  return memberPage(n.person.id, back);
}

/** Which emails to get. Each is saved as it is ticked. */
async function mailPage() {
  const { stopped } = await api("mail");
  const list = (legend, rows, on) => '<fieldset class="switches"><legend><h2>' + legend + "</h2></legend>" + rows.map(([k, label, says]) =>
    '<label class="switch"><span>' + label + "<small>" + says + '</small></span><input type="checkbox" role="switch" data-mail="' + k + '"' + (on(k) ? " checked" : "") + "></label>").join("") + "</fieldset>";
  // Unsubscribed from all is every switch off. The choices are kept for turning them back on.
  let off = stopped;
  const wants = (k) => !off && (DIGESTS.some(([d]) => d === k) ? S.me.digest.includes(k) : !S.me.mail_off.includes(k));
  const allSays = () => (off ? "Turn emails back on" : "Unsubscribe from all other emails");
  return {
    title: "Emails",
    html: section("Settings", "/emails") + '<div class="split">' + list("Bookings", MAILS, wants) + list("Other parents", PARENT_MAILS, wants) + "</div>" +
        (S.admin ? '<div class="split block">' + list("Admin summaries", DIGESTS, wants) + list("Admin alerts", ADMIN_MAILS, wants) + "</div>" : "") +
      '<section class="block"><h2>Always sent</h2><p class="sub block-s">' + capital(ALWAYS_SENT) + ".</p>" +
      '<div class="actions block-s"><button type="button" class="btn" id="all-mail">' + allSays() + "</button></div></section>",
    bind() {
      const show = () => {
        for (const x of $$("[data-mail]")) x.checked = wants(x.dataset.mail);
        $("#all-mail").textContent = allSays();
      };
      $("#all-mail").addEventListener("click", async (e) => {
        e.target.disabled = true;
        try {
          await api("save_mail", { key: "all", on: off });
          off = !off;
          show();
          toast(off ? "Unsubscribed" : "Emails are on");
        } catch (y) { if (!(y instanceof Halt)) toast(y.message); }
        e.target.disabled = false;
      });
      for (const x of $$("[data-mail]")) x.addEventListener("change", async () => {
        x.disabled = true;
        try {
          const { mail_off, digest } = await api("save_mail", { key: x.dataset.mail, on: x.checked });
          Object.assign(S.me, { mail_off, digest });
          if (x.checked) off = false;
          show();
          toast("Saved");
        } catch (e) { x.checked = !x.checked; if (!(e instanceof Halt)) toast(e.message); }
        x.disabled = false;
      });
    },
  };
}

/** Asks for another date or time for a booking. says is what comes of it, and send gets the three once they make sense. */
function whenDialog(r, { says, submit, send }) {
  dialog({
    title: "Change date or time",
    body: field("Date", '<input type="date" name="day" min="' + today() + '" max="' + addDays(today(), 365) + '" required value="' + esc(r.day) + '">') +
      '<div class="row">' + field("Start", '<select name="start">' + startOptions(r.start) + "</select>") +
      field("End", '<select name="end">' + endOptions(r.end, r.start) + "</select>") + "</div>" +
      (says ? '<p class="sub small block-s">' + esc(says) + "</p>" : ""),
    submit,
    work: async (v) => {
      if (!v.day) throw new Error("Choose a date.");
      if (!hoursBetween(v.start, v.end)) throw new Error("The end has to be after the start.");
      if (isGone(v.day, v.start) && (v.day !== r.day || v.start !== r.start)) throw new Error("That time has passed.");
      toast(await send(v));
      render();
    },
  });
}
/** Once a booking is accepted the other parent has to agree to a change. */
const moveDialog = (r, who) => whenDialog(r, { says: r.status === "accepted" ? who + " has up to a day to accept. If they do not, the booking is canceled." : "", submit: r.status === "accepted" ? "Ask " + who : "Save",
  send: async (v) => ((await api("change_request", { id: r.id, ...v })).asked ? "Sent to " + who : "Changed") });

/** The numbers of a booking's other family, one for each parent who gave one. */
const phonesOf = (r) => [r.phone && { name: r.other.name, phone: r.phone }, r.second].filter(Boolean);
const phoneLine = (r, name) => [r.phone ? name + ", " + r.phone : name, r.second && r.second.name + ", " + r.second.phone].filter(Boolean).join(", ");

/** Hands over a calendar file, which every calendar opens. The times are the clock's where the sit is. */
function toCalendar(r, sits) {
  const text = (t) => String(t).replace(/\\/g, "\\\\").replace(/([,;])/g, "\\$1").replace(/\r?\n/g, "\\n");
  const at = (day, t) => day.replace(/-/g, "") + "T" + t.replace(":", "") + "00";
  const stamp = new Date().toISOString().replace(/[-:]|\.\d+/g, "");
  const lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Student Babysitters//EN"].concat(sits.flatMap((x) => ["BEGIN:VEVENT", "UID:" + x.id + "@studentbabysitters.com", "DTSTAMP:" + stamp,
    "DTSTART:" + at(x.day, x.start), "DTEND:" + at(endOf(x.start, x.end) >= 1440 ? addDays(x.day, 1) : x.day, x.end),
    "SUMMARY:" + text(r.sitter + (r.asked ? " babysits" : " babysits for " + r.other.name))].concat(r.sit && r.sit.address ? ["LOCATION:" + text(r.sit.address)] : [],
    ["DESCRIPTION:" + text(phoneLine(r, r.other.name) + "\n" + location.origin + BASE + "/bookings/" + x.id), "END:VEVENT"])), ["END:VCALENDAR"]);
  // A line of a calendar file holds 75 bytes, and a longer one goes on after a space.
  const fold = (l) => { const out = []; let line = ""; for (const c of l) { if (new TextEncoder().encode(line + c).length > 73) { out.push(line); line = " "; } line += c; } return out.concat(line).join("\r\n"); };
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([lines.map(fold).join("\r\n") + "\r\n"], { type: "text/calendar" }));
  a.download = r.sitter + (sits.length > 1 ? " bookings" : " " + r.day) + ".ics";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
}

/** Before accepting a family for the first time: whether the parent goes along. Each answer is a button, and accepts. */
function goingDialog(r, who, decide) {
  const d = document.createElement("dialog");
  d.className = "dlg";
  d.setAttribute("aria-labelledby", "dlg-title");
  d.innerHTML = '<div class="dlg-in"><div class="dlg-top"><h2 id="dlg-title">Will you go along?</h2><button type="button" class="find" data-close aria-label="Close">' + icon("close") + "</button></div>" +
    '<p class="sub">' + (r.tie.known ? "This is " + esc(r.sitter) + "'s first time babysitting for " + esc(who) + ". You know each other, so it's up to you. We'll tell " + esc(who) + " your answer." :
      "We recommend it, since this is " + esc(r.sitter) + "'s first time babysitting for " + esc(who) + ". " + (r.stranger ? esc(who) + " knows you might come, and we'll pass on your answer." : "We'll tell " + esc(who) + " your answer.")) + '</p><div class="two-ways"><button type="button" class="btn" data-going="1">I will go along</button><button type="button" class="btn" data-going="">' + esc(capital(r.sitter)) + " can go without me</button></div></div>";
  document.body.append(d);
  d.addEventListener("close", () => d.remove());
  $("[data-close]", d).addEventListener("click", () => d.close());
  for (const b of $$("[data-going]", d)) b.addEventListener("click", async () => {
    for (const x of $$("[data-going]", d)) x.disabled = true;
    try { await decide(true, { with_adult: !!b.dataset.going }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
    d.close();
  });
  d.showModal();
}

/** How much of what was booked happened, once there is enough of it to say. */
const ENOUGH = 5;
const keptSay = (done, off) => (done + off < ENOUGH ? "" : Math.round((100 * done) / (done + off)) + "% of bookings completed");

/** What a family has booked here: 5 bookings with 3 sitters, 0 canceled. See ADR 80. */
const familySay = (a) => (!a.hired && !a.canceled ? "New here" : plural(a.hired, "booking", "bookings") + (a.sitters ? " with " + plural(a.sitters, "sitter", "sitters") : "") + ", " + a.canceled + " canceled");

const AGED = { infant: "under 1", toddler: "1-2", preschool: "3-4", school: "5-7", older: "8 and up" };
/** How many kids and how old: 1 (5-7 years old), or 3 (1 aged 3-4, 2 aged 5-7). */
function kidsSay(r) {
  const some = Object.keys(AGED).filter((k) => r.who && r.who[k]);
  const ages = some.length === 1 ? AGED[some[0]] + (some[0] === "infant" ? " year old" : " years old") : some.map((k) => '<span class="whole">' + r.who[k] + " " + (k === "infant" ? "" : "aged ") + AGED[k] + "</span>").join(", ");
  return esc(r.kids) + (ages ? ' <span class="sub">(' + ages + ")</span>" : "");
}
async function bookingPage(asked) {
  const d = await api("request", { id: asked });
  const r = d.request;
  // The answer may be for a later date of the same request.
  const id = r.id;
  // A conversation with no date has a page of its own.
  if (!r.day) return moveTo("/messages/" + (r.other.id || r.other.key));
  S.me.unread = d.unread;
  drawNav();
  const who = theirs(r.other);
  const over = isOver(r);
  const role = r.parent_is ? parentOf(r.sitter, r.parent_is) : "";
  const answer = r.status === "sent" && !r.asked && !over;
  const booked = r.status === "accepted";
  // What this is, in one line.
  const says = booked ? r.sitter + (over ? " babysat for " : " babysits for ") + (r.asked ? "you" : who) : r.asked ? "You asked for " + r.sitter : who + (answer ? " would like " + r.sitter + " to babysit" : " asked for " + r.sitter);
  const done = booked && (over || r.day <= today());
  const rates = done && r.asked;
  const tools = (r.writable ? '<a class="btn tool" href="/messages/' + esc(r.other.id || r.other.key) + '">' + icon("messages") + 'Message<span class="sr"> ' + esc(who) + "</span></a>" : "");
  // A change not agreed to in time calls the booking off, since the time it had no longer works for one of them.
  const until = r.change && r.change.until ? fmtStamp(r.change.until, true) : "";
  const move = r.change ? '<div class="status sent"><h2>' + (r.change.mine ? "You asked " + esc(who) + " to move this to " : esc(who) + " asked to move this to ") + esc(fmtSpan(r.change)) + "</h2>" +
    (until ? "<p>" + (r.change.mine ? esc(who) + " has until " + esc(until) + " to accept, or the booking is canceled." : "Accept by " + esc(until) + ", or the booking is canceled.") + "</p>" : "") + '<div class="actions">' +
    (r.change.mine ? '<button type="button" class="btn" data-change="">Take it back</button>' : '<button type="button" class="btn primary" data-change="1">Accept</button><button type="button" class="btn danger" data-change="">Cancel booking</button>') + "</div></div>" : "";
  const ahead = r.dates.filter((x) => x.status === r.status && !isOver(x));
  // The first time a family books a student who may go alone, and each time while the parent does not know them.
  const goes = answer && !r.with_adult && r.level !== "with_adult" && (r.first || (r.stranger && !r.tie.known));
  const act = over ? "" : move ? move : answer
    ? '<div class="status sent"><h2>Can ' + esc(r.sitter) + " babysit?</h2>" + (r.note ? '<p class="rec-note">' + esc(r.note) + "</p>" : "") + '<div class="actions"><button type="button" class="btn primary" data-do="accept">Accept</button><button type="button" class="btn" data-do="decline">Decline</button></div></div>'
    : r.status === "sent" ? '<div class="status sent"><h2>Waiting for ' + esc(role || who) + " to answer</h2></div>" : "";
  const hours = hoursBetween(r.start, r.end);
  const total = r.rate == null || !hours ? "" : "$" + Math.round(r.rate * hours);
  // Once accepted, the kids are named, when the saved ones are those asked for. Until then they are a count.
  const names = booked && r.sit && r.sit.house.kids;
  const info = r.sit ? Object.entries(HOUSE).map(([k, [label]]) => [label, r.sit.house[k]]).filter(([, v]) => v) : [];
  const map = r.sit && r.sit.address ? '<a href="https://www.google.com/maps/search/?api=1&amp;query=' + encodeURIComponent(r.sit.address) + '" target="_blank" rel="noopener">' + esc(r.sit.address) + '<span class="sr">, opens a map in a new tab</span></a>' : "";
  const phones = phonesOf(r);
  const details = '<h2>Details</h2><dl class="facts">' + fact("Sitter", r.sitter_id ? '<a href="/sitters/' + esc(r.sitter_id) + '">' + esc(capital(r.sitter)) + "</a>" : esc(capital(r.sitter))) +
    fact("Parent", r.other.id ? '<span class="names">' + person(r.other) + "</span>" : "You see their name once they reply or accept") +
    fact("Phone", phones.length ? phones.map((p) => (phones.length > 1 ? esc(first(p.name)) + ": " : "") + '<a href="tel:' + esc(p.phone.replace(/[^0-9+]/g, "")) + '">' + esc(p.phone) + "</a>").join("<br>") : booked && !over ? "None on file" : "") +
    (r.asked ? "" : fact("Connection", tieLines(r.tie, who).concat(answer && !r.tie.known && r.about.schools.length ? "Also at " + r.about.schools.join(" and ") : []).map(esc).join("<br>") || (answer ? "None yet" : ""))) +
    // For the parent answering, how it has gone with other sitters.
    (answer ? fact("History", familySay(r.about)) : "") +
    fact("Date", esc(fmtDate(r.day))) + fact("Time", r.start && r.end ? esc(fmtHoursOf(r.start, r.end)) + (answer && r.usual === false ? ' <span class="sub">(outside ' + esc(r.sitter) + "'s usual hours)</span>" : "") : "") +
    fact("Price", total || (r.rate == null ? "" : "$" + esc(r.rate) + "/hr")) + fact("Kids", names ? esc(names) : kidsSay(r)) +
    fact("Location", map || (r.area ? esc(r.area) + (answer ? ' <span class="sub">(exact location hidden until you\'ve accepted)</span>' : "") : answer ? "Hidden until you've accepted. The town is not known." : "")) +
    fact("Getting home", r.level ? getsHome(r) : "") +
    fact("Comes along", booked && r.said_along && !r.with_adult ? "Nobody" : r.with_adult ? (r.asked ? (role ? "Their " + esc(role.slice(r.sitter.length + 3)) : "Their parent") : "You") : "") +
    fact("Parent at home", r.parent_home ? "Yes" : "No") + fact("Animals", r.pets ? esc(inWords(r.pets, PETS)) || "None" : "") + "</dl>" +
    (r.dates.length > 1 ? '<h3 class="block">All the dates</h3><ul class="people">' + r.dates.map((x) => "<li>" + (x.id === r.id ? "<strong>" + esc(fmtSpan(x)) + "</strong>" : '<a href="/bookings/' + esc(x.id) + '">' + esc(fmtSpan(x)) + "</a>") + "<span>" + wordOf({ ...x, asked: r.asked }).replace(DOT, "") + "</span></li>").join("") + "</ul>" : "") +
    "";
  // A parent who hired says what others read about the student here, not on the student's page.
  const doing = tools + (rates && (r.review || r.may_review) ? tool("pencil", r.review ? "Change your referral" : "Write a referral", 'id="review"') : "") +
      (done && !r.asked && (r.my_referral || r.may_refer) ? tool("pencil", r.my_referral ? "Change your referral" : "Write a referral", 'id="refer"') : "") + (!over && (booked || (r.status === "sent" && r.asked)) ? (booked ? tool("bookings", "Add to calendar", 'id="ics"') : "") +
      (r.sitter_id && (booked || r.dates.length < 2) ? tool("clock", "Change", 'id="move"') : "") +
      (r.change && !r.change.mine ? "" : tool("close", "Cancel", 'data-do="cancel"', " danger")) +
      (ahead.length > 1 && booked ? tool("close", "Cancel all " + ahead.length, 'data-do="cancel_all"', " danger") : "") : "");
  // The other box is the hiring parent's house info, the same for all their bookings. Anything for one date goes in a message.
  const editing = r.sit && r.asked && !over && (r.status === "sent" || booked);
  const knows = info.map(([label, v]) => fact(label, '<span class="prose">' + esc(v) + "</span>")).join("");
  const sit = !r.sit || (r.asked && !editing) || (!knows && over) ? "" : '<h2>House info</h2>' +
    (knows ? '<dl class="facts">' + knows + "</dl>" : '<p class="sub block-s">' + (r.asked ? "Emergency contacts, wifi and bedtime." : esc(who) + " has not added anything yet.") + "</p>") +
    (editing ? '<div class="actions block-s"><a class="btn" href="/house">' + (knows ? "Change" : "Add") + " house info</a></div>"
      : (knows || names) && booked ? '<div class="actions block-s"><button type="button" class="btn" id="share-sit">Share with ' + esc(r.sitter) + "</button></div>" : "");
  const recs = familyRecs(r.referrals, false);
  // Each parent has a question of their own, answered with a tap: to hire the sitter again, or to babysit for the family again.
  const mineIs = r.asked ? "hire_again" : "sit_again";
  const theirsIs = r.asked ? r.sit_again : r.hire_again;
  const thumb = (value, pic, label) => '<label><input type="radio" name="' + mineIs + '" value="' + value + '"' + (r[mineIs] === value ? " checked" : "") + "><span>" + icon(pic) + label + "</span></label>";
  // For a month they can also say how it went, in their own words. It is a message like any other.
  const tells = done && r.writable && r.day >= addDays(today(), -30);
  const went = (done ? '<section class="boxed gone"><form id="feedback" class="went" novalidate><div><h2 id="went">' + (rates ? "Would you hire " + esc(r.sitter) : "Would " + esc(r.sitter) + " babysit for " + esc(who)) + ' again?</h2><p class="sub small">Only ' + esc(who) + " sees your answer</p></div>" +
      '<div class="picks" role="radiogroup" aria-labelledby="went">' + thumb(true, "up", "Yes") + thumb(false, "down", "No") + "</div>" +
      '<p class="error" role="alert" tabindex="-1" hidden></p></form>' +
      (tells ? '<form id="how" novalidate>' + field("How did it go?", '<textarea name="body" maxlength="2000" rows="3"></textarea>', "Only " + esc(who) + " sees this, in your messages.") +
        '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Send to ' + esc(who) + "</button></div></form>" : "") + "</section>" : "") +
    // What the other parent answered.
    (theirsIs === null ? "" : '<p class="went boxed">' + icon(theirsIs ? "up" : "down") + "<strong>" + (r.asked ? esc(capital(r.sitter)) + (theirsIs ? " would babysit" : " would not babysit") + " for you again" : esc(who) + (theirsIs ? " would hire " : " would not hire ") + esc(r.sitter) + " again") + "</strong></p>");
  return {
    id: r.id, dates: r.dates.map((x) => x.id),
    title: says,
    html: '<div class="pane-top">' + backTo("/bookings", isWide() ? "the calendar" : "bookings") + bookingFace(r) + '<div><h1 class="names">' + (r.asked ? (r.sitter_id ? '<a href="/sitters/' + esc(r.sitter_id) + '">' + esc(capital(r.sitter)) + "</a>" : esc(capital(r.sitter))) : (r.other.id ? person(r.other) : esc(capital(r.other.name))) + ' <span class="for">for ' + esc(r.sitter) + "</span>") + '</h1><p class="sub">' + whenOf(r) + wordOf(r) + "</p></div></div>" +
      act + (doing ? '<div class="actions tools">' + doing + "</div>" : "") + went +
      '<div class="pair"><section class="boxed">' + details + "</section>" + (sit ? '<section class="boxed">' + sit + "</section>" : "") + (recs ? '<section class="boxed">' + recs + "</section>" : "") + "</div>" +
      '<div class="member-foot">' + reportButton({ request_id: r.id, account_id: r.other.id }) + (r.other.id ? blockButton(r.other, r.blocked) : "") + "</div>",
    bind() {
      const decide = async (accept, more) => {
        const done = await api("decide_request", { id, accept, day: r.day, start: r.start, end: r.end, ...more });
        toast(accept ? r.sitter + " is booked" : "Declined");
        // Of several dates, the one shown may be one that could not be had.
        if (done.id && done.id !== id) go("/bookings/" + done.id, true); else render();
      };
      for (const b of $$("[data-do]")) {
        b.addEventListener("click", async () => {
          const what = b.dataset.do;
          if (what === "accept" && goes) return goingDialog(r, who, decide);
          if (what === "cancel_all" && !(await confirmFirst("Cancel all " + ahead.length + " bookings?", "", "Cancel them all", "Keep them"))) return;
          if (what === "cancel" && !(await confirmFirst(booked ? "Cancel this booking?" : "Cancel this request?", "", booked ? "Cancel booking" : "Cancel request", "Keep it"))) return;
          b.disabled = true;
          try {
            if (what === "accept" || what === "decline") return await decide(what === "accept");
            await api("cancel_request", { id, all: what === "cancel_all" });
            toast("Canceled");
          } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
          render();
        });
      }
      bindBlock(main);
      for (const b of $$("[data-change]")) b.addEventListener("click", async () => {
        if (!b.dataset.change && !r.change.mine && !(await confirmFirst("Cancel this booking?", "", "Cancel booking", "Keep it"))) return;
        b.disabled = true;
        try { await api("answer_change", { id, accept: !!b.dataset.change, day: r.change.day, start: r.change.start, end: r.change.end }); toast(b.dataset.change ? "Moved" : r.change.mine ? "Taken back" : "Canceled"); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
        render();
      });
      if ($("#move")) $("#move").addEventListener("click", () => moveDialog(r, who));
      if ($("#ics")) $("#ics").addEventListener("click", () => toCalendar(r, ahead.length > 1 ? ahead : [r]));
      // The student is the one who needs it, and has no account.
      if ($("#share-sit")) $("#share-sit").addEventListener("click", async () => {
        const text = [fmtSpan(r), r.sit.address, phoneLine(r, who)].concat(names ? "Kids: " + names : "", info.map(([label, v]) => label + ": " + v)).filter(Boolean).join("\n");
        try {
          if (navigator.share) await navigator.share({ title: says, text });
          else { await navigator.clipboard.writeText(text); toast("Copied"); }
        } catch (x) { if (!x || x.name !== "AbortError") toast("That could not be shared."); }
      });
      const about = { id: r.sitter_id, first_name: r.sitter };
      if ($("#refer")) $("#refer").addEventListener("click", () => familyReferralDialog(r, who));
      if ($("#review")) $("#review").addEventListener("click", () => recommendDialog(about, r.review));
      const fb = $("#feedback");
      if (fb) {
        fb.addEventListener("change", () => fb.requestSubmit());
        onSubmit(fb, async (v) => {
          await api("feedback", { id, [mineIs]: v[mineIs] === "true" });
          toast("Saved");
        });
      }
      const how = $("#how");
      if (how) onSubmit(how, async (v) => {
        if (!v.body) throw new Error("Write a few words first.");
        await api("send_message", { ...(r.other.id ? { account_id: r.other.id } : { thread: r.other.key }), body: v.body });
        toast("Sent to " + who);
        go("/messages/" + (r.other.id || r.other.key));
      });
      // The email that asks how it went leads to the box.
      if (new URLSearchParams(location.search).has("how")) {
        history.replaceState(null, "", location.pathname);
        if (how) setTimeout(() => { how.scrollIntoView({ block: "center" }); how.elements.body.focus({ preventScroll: true }); });
      }
      bindReport(main);
    },
  };
}

// ---- messages ----

const initialOf = (name) => '<span class="ava small all" aria-hidden="true"><span class="initial">' + esc(String(name || "?").trim().charAt(0).toUpperCase()) + "</span></span>";

/** Conversations, one line for each family, with one of them open beside the list. */
async function messagesPage(id) {
  const view = id && await (id === "support" ? supportPage() : talkPage(id));
  // The site's own conversation is a line like the others, in its place by when it was last written in.
  const all = (d) => d.talks.concat(d.support ? { ...d.support, other: { key: "support", name: SITE } } : []).sort((a, b) => b.at.localeCompare(a.at));
  const talks = all(await api("talks"));
  const keyOf = (t) => t.other.id || t.other.key;
  if (!id && talks.length && isWide()) return moveTo("/messages/" + keyOf(talks[0]));
  const row = (t) => paneRow({ href: "/messages/" + keyOf(t), on: view && keyOf(t) === view.id, unread: t.unread, at: t.at, face: t.other.key === "support" ? siteFace() : initialOf(t.other.id ? t.other.name : "?"),
    text: '<span class="thread-title">' + esc(capital(t.other.name)) + '</span><span class="thread-preview">' + (t.mine ? "You: " : "") + esc(t.preview) + "</span>" });
  // The names are here already. The words of the messages are looked up.
  const run = async (text) => {
    const found = new Map(all(await api("talks", { q: text })).map((x) => [keyOf(x), x]));
    return talks.filter((x) => found.has(keyOf(x)) || hasWords(x.other.name, text)).map((x) => row(found.get(keyOf(x)) || x)).join("").replace(/^(.+)$/s, '<ul class="threads">$1</ul>');
  };
  return panes("Messages", { view, find: { says: "Search messages", run }, list: talks.length ? '<ul class="threads">' + talks.map(row).join("") + "</ul>" : "", empty: "No messages yet." });
}
/** One message, with who wrote it and when over it. */
const said = (m, at, who) => '<div class="said' + (m.mine ? " mine" : "") + '"><p class="said-by"><strong>' + esc(m.signed || (m.mine ? "You" : capital(who))) + "</strong> " + esc(fmtTime(at.getHours() + ":" + at.getMinutes())) +
  (m.about && !m.about.booking && m.about.sitter ? ", about " + esc(m.about.sitter) : "") + '</p><p class="msg">' + esc(m.body) + "</p></div>";
/** The newest is in view. Beside the list the messages scroll on their own, and on a phone the page does, after render() has put it at its top. */
function toNewest() {
  const talk = $("#talk");
  talk.scrollTop = talk.scrollHeight;
  if (!isWide()) requestAnimationFrame(() => window.scrollTo(0, document.documentElement.scrollHeight));
}
function bindSay(send) {
  const say = $("#say");
  if (say) onSubmit(say, async (v) => {
    if (!v.body) throw new Error("Write a message first.");
    await send(v.body);
    await render();
    const box = $("#say textarea");
    if (box) box.focus();
  });
}
const sayForm = () => '<form id="say" class="say" novalidate><textarea name="body" maxlength="2000" required aria-label="Message" placeholder="Write a message"></textarea><button class="btn primary" type="submit">Send</button><p class="error" role="alert" tabindex="-1" hidden></p></form>';

// What the site is called where it writes to a parent, and the picture beside it.
const SITE = "Student Babysitters";
const siteFace = () => '<span class="ava small all">' + icon("messages") + "</span>";
/** Puts a line with the date before the first of each day. Called with when a message was sent and its HTML, in order. */
function byDay() {
  let day = "";
  return (at, html) => { const on = ymd(at); const head = on === day ? "" : '<p class="day-line">' + esc(fmtSentDay(on)) + "</p>"; day = on; return head + html; };
}
/** All the messages of one conversation. */
const saidAll = (messages, who) => { const dated = byDay(); return messages.length ? messages.map((m) => { const at = new Date(m.at); return dated(at, said(m, at, who)); }).join("") : '<p class="sub">No messages yet.</p>'; };
/** The messages between the site and a parent, for either of them. */
function siteTalk({ title, head, who, messages, open, send }) {
  return {
    title,
    html: '<div class="chat"><div class="pane-top">' + head + '</div><div class="talk" id="talk" tabindex="0" role="region" aria-label="Messages">' + saidAll(messages, who) + '</div><div class="chat-foot">' + (open ? sayForm() : '<p class="sub">This account is suspended.</p>') + "</div></div>",
    bind() { toNewest(); bindSay(send); },
  };
}
/** What the site wrote to this member, and their answers. */
async function supportPage() {
  const d = await api("support");
  S.me.unread = d.unread;
  drawNav();
  return { id: "support", ...siteTalk({ title: "Messages with " + SITE, head: backTo("/messages", "messages", "phone-only") + siteFace() + "<div><h1>" + SITE + "</h1></div>", who: SITE, messages: d.messages, open: true, send: (body) => api("support_send", { body }) }) };
}
/** The same conversation, as an admin sees it, beside the list of them. */
async function adminTalkView(id) {
  const d = await asAdmin("admin_talk", { id });
  return { id, ...siteTalk({ title: "Messages with " + d.person.name, head: backTo("/admin/messages", "messages", "phone-only") + initialOf(d.person.name) + '<div><h1 class="names">' + parentLink(d.person) + '</h1><p class="sub small">They see ' + SITE + ", not your name.</p></div>", who: d.person.name, messages: d.messages, open: d.open, send: (body) => api("admin_message", { id, body }) }) };
}

async function talkPage(id) {
  const d = await api("talk", { id });
  const t = d.talk;
  S.me.unread = d.unread;
  drawNav();
  const who = theirs(t.other);
  // One this member has to answer.
  const due = (b) => !b.over && stateOf(b)[0] === "sent" && (!b.asked || b.change === "theirs");
  // A booking is a small box among the messages, at the time it was asked for and again when it was answered. Dates asked for together are one.
  const lines = t.messages.map((m) => ({ at: m.at, m }));
  const boxes = new Map();
  const put = (at, label, b, key, act) => { const had = boxes.get(key); if (had) had.more += 1; else { const x = { at, label, b, act, more: 0 }; boxes.set(key, x); lines.push(x); } };
  for (const b of [...t.bookings].sort((x, y) => x.day.localeCompare(y.day))) {
    const key = b.series || b.id;
    put(b.at, "Requested", b, key);
    if (b.status !== "sent") put(b.state_at, STATUS[b.status], b, key + b.status);
  }
  // A message comes before the box of what was asked for with it.
  lines.sort((x, y) => new Date(x.at) - new Date(y.at) || (x.m ? 0 : 1) - (y.m ? 0 : 1));
  // What waits for this member is the last thing there, with the button.
  for (const b of t.bookings.filter(due)) {
    const key = (b.series || b.id) + "due";
    const last = lines[lines.length - 1];
    if (last && last.b && !last.act && !b.change && last === boxes.get(b.series || b.id)) { last.act = true; last.label = "Requested"; boxes.set(key, last); }
    else if (!last || boxes.get(key) !== last) put(last ? last.at : b.at, b.change ? "Change asked" : "Needs your answer", b, key, true);
  }
  const box = (x) => '<div class="event' + (x.act ? " due" : "") + '"><a class="event-in" href="/bookings/' + esc(x.b.id) + '"><span><small>' + x.label + "</small><strong>" + esc(capital(x.b.sitter)) + "</strong><span>" + whenOf(x.b) + (x.more ? " and " + x.more + " more" : "") + "</span></span>" + (x.b.avatar ? bookingFace({ ...x.b, other: t.other }) : "") + "</a>" +
    (x.act ? '<a class="btn primary" href="/bookings/' + esc(x.b.id) + '">Answer</a>' : "") + "</div>";
  const dated = byDay();
  const line = (x) => { const at = new Date(x.at); return dated(at, x.m ? said(x.m, at, who) : box(x)); };
  return {
    id: t.other.id || t.other.key,
    title: "Messages with " + t.other.name,
    html: '<div class="chat"><div class="pane-top">' + backTo("/messages", "messages", "phone-only") + initialOf(t.other.id ? t.other.name : "?") + '<div><h1 class="names">' + (t.other.id ? person(t.other) : esc(capital(t.other.name))) + "</h1>" + (t.other.id ? "" : '<p class="sub small">You see their name once they reply.</p>') + "</div></div>" +
      '<div class="talk" id="talk" tabindex="0" role="region" aria-label="Messages">' + (lines.length ? lines.map(line).join("") : '<p class="sub">No messages yet.</p>') +
      (t.unconfirmed ? '<div class="note guest"><p>' + esc(who) + " is new here. Do you know them?</p>" + confirmButtons(t.other) + "</div>" : "") + "</div>" +
      '<div class="chat-foot">' + (t.blocked ? '<p class="note">You blocked ' + esc(who) + ".</p>" : t.open ? sayForm() : '<p class="sub">This conversation is closed.</p>') +
      '<div class="chat-links">' + (t.other.id ? reportButton({ account_id: t.other.id }) + blockButton(t.other, t.blocked) : reportButton(t.bookings.length ? { request_id: t.bookings[0].id } : { sitter_id: t.other.key })) + "</div></div></div>",
    bind() {
      bindConfirm([t.other]);
      toNewest();
      bindBlock(main);
      bindReport(main);
      bindSay((body) => api("send_message", { ...(t.other.id ? { account_id: t.other.id } : { thread: t.other.key }), body }));
    },
  };
}

// ---- my students ----

function accountForm(welcome) {
  const me = S.me;
  const home = me.home || { street: "", apt: "", city: "", state: "", zip: me.zip };
  // Someone asked only for a referral does not have to say where they live.
  const free = welcome && /refer$/.test(me.start || "");
  // Someone invited has not said why they came. Someone who opened a student's link wants a sitter.
  let role = me.role || (welcome && me.start && !/refer$/.test(me.start) ? "family" : "");
  const asks = welcome && !me.role && !me.start;
  return {
    html: '<form id="account" novalidate>' + (welcome ? (me.start ? "" : '<p class="sub" id="step-of"></p>') + '<h1>About you</h1><p class="sub">Signed in as ' + esc(me.login || me.email) + '. <button type="button" class="linkish" id="not-me">Not you?</button></p>' : "") +
      (asks ? picks("I want to", "role", WANTS, "") : "") + (welcome ? '<div class="block-s">' : '<div class="split"><div>') +
      field("Your name", '<input type="text" name="name" maxlength="80" autocomplete="name" required value="' + esc(me.name) + '">') +
      field("Phone", '<input type="tel" name="phone" maxlength="30" autocomplete="tel" value="' + esc(me.phone) + '">') +
      (welcome ? "" : '<div class="field"><span>Email</span><p>' + esc(me.login) + "</p></div>") +
      '<label class="check"><input type="checkbox" name="initial_only"' + (me.initial_only ? " checked" : "") + "><span>Show other parents only my first name and last initial<small>Until you know each other or have a booking. Nobody can search for you.</small></span></label>" + (welcome ? "" : "</div><div>") +
      '<div id="home">' + field("Home address", '<input type="text" name="street" maxlength="100" autocomplete="address-line1" value="' + esc(home.street) + '">', free ? "Optional" : "") +
      '<div class="row">' + field("Apt or suite", '<input type="text" name="apt" maxlength="20" autocomplete="address-line2" value="' + esc(home.apt) + '">') +
      field("City", '<input type="text" name="city" maxlength="60" autocomplete="address-level2" value="' + esc(home.city) + '">') + '</div><div class="row">' +
      field("State", '<select name="state" autocomplete="address-level1"><option value=""></option>' + options(STATES.map((s) => [s, s]), home.state) + "</select>") +
      field("ZIP code", '<input type="text" name="zip" inputmode="numeric" maxlength="5" autocomplete="postal-code" value="' + esc(home.zip) + '">') + "</div></div>" +
      (welcome ? "</div>" + agree("continuing") : "</div></div>") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions' + (welcome ? " wizard-foot" : "") + '"><button class="btn primary" type="submit" id="go">' + (welcome ? "Continue" : "Save") + "</button></div></form>",
    bind() {
      const f = $("#account").elements;
      const typed = () => Object.fromEntries(["street", "apt", "city", "state", "zip"].map((k) => [k, f[k].value.trim()]));
      const whole = (h) => h.street && h.city && h.state && /^\d{5}$/.test(h.zip);
      suggestAddresses(f.street);
      // A whole address taken from the list, or pasted, goes to its fields.
      const spread = () => {
        const parts = partsOf(f.street.value);
        if (parts) for (const [k, v] of Object.entries(parts)) f[k].value = v;
      };
      f.street.addEventListener("input", (e) => { if (e.detail === "taken") { spread(); f[f.zip.value ? "apt" : "zip"].focus(); } });
      f.street.addEventListener("change", spread);
      for (const x of $$('#account input[name="role"]')) x.addEventListener("change", () => { role = x.value === "both" ? "sitter" : x.value; });
      if ($("#not-me")) $("#not-me").addEventListener("click", signOut);
      onSubmit($("#account"), async (v) => {
        if (asks && !v.role) throw new Error("Choose what you want to do.");
        if (!v.name) throw new Error("Enter your name.");
        const h = typed();
        const none = free && !h.street && !h.city;
        if (!none && !whole(h)) throw new Error("Enter your street address, city, state and ZIP code.");
        const start = S.me.start;
        const d = await api("update_account", { name: v.name, phone: v.phone, initial_only: v.initial_only, ...(role ? { role } : {}), ...(none ? {} : { home: h }) });
        S.me = { ...S.me, ...d.me };
        // The next search and request start from the address just saved.
        S.q.where = "";
        S.me.called = S.me.name;
        if (welcome) {
          return start ? go(takeAfter() || start, true) : go("/welcome/kids");
        }
        toast("Saved");
        drawNav();
      });
      if (!welcome) watch($("#account"));
    },
  };
}

// ---- adding a sitter, and changing one: a step at a time ----

// Small pictures for the choices, drawn here like the avatars.
const PIC = {
  search: '<rect x="10" y="16" width="48" height="48" rx="8" fill="#fff"/><path d="M10 30h48v-6a8 8 0 0 0-8-8H18a8 8 0 0 0-8 8z" fill="#e8743b"/><path d="M22 11v10M46 11v10" stroke="#2a2f36" stroke-width="4" stroke-linecap="round"/><path d="M20 40h6M32 40h6M20 51h6" stroke="#77858f" stroke-width="5" stroke-linecap="round"/><circle cx="50" cy="50" r="13" fill="#d6e9fb" stroke="#0b7a6e" stroke-width="5"/><path d="m60 60 10 10" stroke="#0b7a6e" stroke-width="6" stroke-linecap="round"/>',
  ask: '<path d="M16 14h34a8 8 0 0 1 8 8v14a8 8 0 0 1-8 8H30L18 54V44h-2a8 8 0 0 1-8-8V22a8 8 0 0 1 8-8z" fill="#fff"/><path d="M19 25h28M19 34h18" stroke="#77858f" stroke-width="4" stroke-linecap="round"/><path d="M40 40h24a8 8 0 0 1 8 8v12a8 8 0 0 1-8 8h-1v8l-10-8H40a8 8 0 0 1-8-8V48a8 8 0 0 1 8-8z" fill="#0b7a6e"/><path d="m44 54 6 6 11-11" fill="none" stroke="#fff" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"/>',
  helper: '<path d="M8 38 40 12l32 26" fill="none" stroke="#0b7a6e" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/><path d="M16 36v32h48V36L40 17z" fill="#fff"/><circle cx="31" cy="40" r="6" fill="#8a5a3b"/><path d="M21 68c0-12 3-19 10-19s10 7 10 19z" fill="#e8743b"/><circle cx="50" cy="47" r="5" fill="#c98f5e"/><path d="M42 68c0-9 3-14 8-14s8 5 8 14z" fill="#0b7a6e"/>',
  sitter: '<circle cx="34" cy="26" r="9" fill="#8a5a3b"/><path d="M18 70c0-21 5-32 16-32s16 11 16 32z" fill="#0b7a6e"/><circle cx="57" cy="44" r="6.5" fill="#c98f5e"/><path d="M47 70c0-11 3-17 10-17s10 6 10 17z" fill="#f2a03d"/>',
  with_adult: '<circle cx="24" cy="22" r="8.5" fill="#6d4630"/><path d="M9 70c0-24 5-37 15-37s15 13 15 37z" fill="#5b6fb0"/><circle cx="47" cy="30" r="7.5" fill="#8a5a3b"/><path d="M34 70c0-19 4-29 13-29s13 10 13 29z" fill="#0b7a6e"/><circle cx="66" cy="48" r="5.5" fill="#c98f5e"/><path d="M58 70c0-9 2-14 8-14s8 5 8 14z" fill="#f2a03d"/>',
  infant: '<path d="M34 10c0-4 12-4 12 0v8H34z" fill="#e8743b"/><rect x="28" y="18" width="24" height="9" rx="3" fill="#0b7a6e"/><rect x="25" y="27" width="30" height="43" rx="9" fill="#fff"/><path d="M25 44h30v17a9 9 0 0 1-9 9H34a9 9 0 0 1-9-9z" fill="#f6dfb4"/><path d="M47 36h8M49 44h6M47 52h8" stroke="#2a2f36" stroke-width="2"/>',
  toddler: '<rect x="37" y="10" width="6" height="58" rx="3" fill="#c98f5e"/><rect x="14" y="58" width="52" height="12" rx="6" fill="#5b6fb0"/><rect x="19" y="46" width="42" height="12" rx="6" fill="#0b7a6e"/><rect x="24" y="34" width="32" height="12" rx="6" fill="#f2a03d"/><rect x="29" y="22" width="22" height="12" rx="6" fill="#e8743b"/>',
  preschool: '<rect x="12" y="42" width="27" height="27" rx="4" fill="#e8743b"/><rect x="41" y="42" width="27" height="27" rx="4" fill="#0b7a6e"/><rect x="27" y="13" width="27" height="27" rx="4" fill="#f2a03d"/><circle cx="25.5" cy="55.5" r="6" fill="#fff"/><path d="m54.5 48 7 13h-14z" fill="#fff"/><path d="M34 20h13v13H34z" fill="#fff"/>',
  school: '<path d="M30 18c0-11 20-11 20 0" fill="none" stroke="#2a2f36" stroke-width="4"/><rect x="18" y="17" width="44" height="53" rx="14" fill="#e8743b"/><rect x="26" y="42" width="28" height="19" rx="5" fill="#f2a03d"/><path d="M26 49h28" stroke="#2a2f36" stroke-width="2"/><rect x="31" y="26" width="18" height="7" rx="3.5" fill="#fff"/>',
  older: '<circle cx="40" cy="40" r="29" fill="#fff" stroke="#2a2f36" stroke-width="3"/><path d="m40 28 11 8-4 13H33l-4-13z" fill="#2a2f36"/><path d="M40 28V12M51 36l15-6M47 49l9 13M33 49l-9 13M29 36l-15-6" stroke="#2a2f36" stroke-width="3"/>',
  course: '<rect x="10" y="14" width="60" height="42" rx="5" fill="#fff"/><path d="M20 26h32M20 35h24" stroke="#77858f" stroke-width="3.5" stroke-linecap="round"/><path d="m49 52-3 20 9-6 9 6-3-20z" fill="#e8743b"/><circle cx="55" cy="46" r="11" fill="#f2a03d"/>',
  cpr: '<path d="M40 70S10 52 10 30a16 16 0 0 1 30-8 16 16 0 0 1 30 8c0 22-30 40-30 40z" fill="#d9465f"/><path d="M14 40h15l6-13 9 25 6-12h16" fill="none" stroke="#fff" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>',
  first_aid: '<path d="M30 24v-7c0-3 2-5 5-5h10c3 0 5 2 5 5v7" fill="none" stroke="#2a2f36" stroke-width="4"/><rect x="9" y="23" width="62" height="45" rx="9" fill="#d9465f"/><path d="M35 33h10v8h8v10h-8v8H35v-8h-8V41h8z" fill="#fff"/>',
  epinephrine: '<g transform="rotate(40 40 40)"><rect x="31" y="6" width="18" height="12" rx="4" fill="#5b6fb0"/><rect x="28" y="16" width="24" height="44" rx="6" fill="#fff"/><path d="M28 28h24v20H28z" fill="#f2a03d"/><path d="M40 32v12M34 38h12" stroke="#fff" stroke-width="4" stroke-linecap="round"/><path d="M32 60h16l-3 12H35z" fill="#e8743b"/></g>',
  homework: '<path d="M40 24c-8-7-18-8-29-6v44c11-2 21-1 29 6 8-7 18-8 29-6V18c-11-2-21-1-29 6z" fill="#fff"/><path d="M40 24v44" stroke="#77858f" stroke-width="3"/><path d="M19 30c5 0 9 1 13 3M19 41c5 0 9 1 13 3" stroke="#77858f" stroke-width="3" fill="none" stroke-linecap="round"/><path d="m50 53 3-10 16-19 7 6-16 19z" fill="#f2a03d"/>',
  bedtime: '<path d="M51 52A26 26 0 0 1 32 11a30 30 0 1 0 37 38 26 26 0 0 1-18 3z" fill="#5b6fb0"/><path d="m55 14 2.5 6.5L64 23l-6.5 2.5L55 32l-2.5-6.5L46 23l6.5-2.5z" fill="#f2a03d"/>',
  dinner: '<path d="M13 36h54v18a14 14 0 0 1-14 14H27a14 14 0 0 1-14-14z" fill="#0b7a6e"/><path d="M5 42h8M67 42h8" stroke="#0b7a6e" stroke-width="6" stroke-linecap="round"/><rect x="10" y="29" width="60" height="7" rx="3.5" fill="#2a2f36"/><path d="M30 22c-4-5 4-7 0-12M42 22c-4-5 4-7 0-12M54 22c-4-5 4-7 0-12" fill="none" stroke="#77858f" stroke-width="3.5" stroke-linecap="round"/>',
  everyone: '<circle cx="40" cy="22" r="8" fill="#8a5a3b"/><path d="M26 52c0-14 4-20 14-20s14 6 14 20z" fill="#0b7a6e"/><circle cx="17" cy="34" r="7" fill="#c98f5e"/><path d="M5 66c0-15 3-23 12-23s12 8 12 23z" fill="#e8743b"/><circle cx="63" cy="34" r="7" fill="#6d4630"/><path d="M51 66c0-15 3-23 12-23s12 8 12 23z" fill="#5b6fb0"/>',
  at_school: '<path d="M40 8v14" stroke="#2a2f36" stroke-width="3"/><path d="M41 8h16l-5 5 5 5H41z" fill="#e8743b"/><path d="M20 36 40 20l20 16v34H20z" fill="#f2a03d"/><path d="M6 44h14v26H6zM60 44h14v26H60z" fill="#f6dfb4"/><path d="M34 54h12v16H34z" fill="#0b7a6e"/><circle cx="40" cy="38" r="6" fill="#fff"/><path d="M40 34v4h3" stroke="#2a2f36" stroke-width="2" fill="none"/>',
  known: '<circle cx="27" cy="26" r="9" fill="#8a5a3b"/><path d="M10 68c0-20 5-30 17-30 8 0 13 5 15 13" fill="#0b7a6e"/><path d="M10 68h32V48z" fill="#0b7a6e"/><circle cx="54" cy="26" r="9" fill="#c98f5e"/><path d="M38 68c0-20 5-30 16-30s16 10 16 30z" fill="#5b6fb0"/><path d="M40 62s-9-5-9-11a5 5 0 0 1 9-3 5 5 0 0 1 9 3c0 6-9 11-9 11z" fill="#fff"/>',
};
const pic = (key) => '<svg viewBox="0 0 80 80" aria-hidden="true" focusable="false">' + PIC[key] + "</svg>";

/** A large button to choose, with a picture, a name and what it means. */
const choice = (type, name, value, on, key, color, title, says) => '<label class="choice"><input type="' + type + '"' + (type === "checkbox" ? " data-many" : "") + ' name="' + name + '" value="' + value + '"' + (on ? " checked" : "") + ">" +
  '<span class="choice-in"><span class="choice-pic bg-' + color + '">' + pic(key) + "</span><span><strong>" + esc(title) + "</strong>" + (says ? "<small>" + esc(says) + "</small>" : "") + "</span></span></label>";
const choices = (legend, html, cls = "") => '<fieldset class="choices ' + cls + '"><legend' + (legend ? "" : ' class="sr"') + ">" + esc(legend || "Choose") + "</legend>" + html + "</fieldset>";
/** Short choices as a row of buttons: a grade, a number, a distance. */
const picks = (legend, name, pairs, chosen) => '<fieldset class="picks"><legend>' + esc(legend) + "</legend>" + pairs.map(([v, l]) =>
  '<label><input type="radio" name="' + name + '" value="' + esc(v) + '"' + (String(v) === String(chosen) ? " checked" : "") + "><span>" + esc(l) + "</span></label>").join("") + "</fieldset>";

// The hours of a usual week, as the Hours step has them.
const weekRow = (s, i) => {
  const h = s.hours[i];
  return '<div class="dayrow"><label class="check"><input type="checkbox" name="on' + i + '"' + (h ? " checked" : "") + "><span>" + LONG_DAYS[i] + "</span></label>" +
    '<select name="s' + i + '" aria-label="' + LONG_DAYS[i] + ' start">' + startOptions(h ? h[0] : "16:00") + "</select>" +
    '<select name="e' + i + '" aria-label="' + LONG_DAYS[i] + ' end">' + endOptions(h ? h[1] : "20:00", h ? h[0] : "16:00") + "</select></div>";
};
const weekFields = (s) => '<div class="block-s">' + [1, 2, 3, 4, 5, 6, 0].map((i) => weekRow(s, i)).join("") + "</div>" +
  field("Longest booking", '<select name="max_hours">' + options(Array.from({ length: 12 }, (_, i) => [i + 1, fmtHours(i + 1)]), s.max_hours) + "</select>");
function readWeek(v) {
  const hours = {};
  for (let i = 0; i < 7; i++) {
    if (!v["on" + i]) continue;
    if (!hoursBetween(v["s" + i], v["e" + i])) throw new Error(LONG_DAYS[i] + " has to end after it starts.");
    hours[i] = [v["s" + i], v["e" + i]];
  }
  return { hours, max_hours: v.max_hours };
}

const dollars = (name, max, value) => '<span class="money"><span aria-hidden="true">$</span><input type="number" name="' + name + '" min="0" max="' + max + '" step="1" inputmode="numeric" value="' + esc(value) + '"></span>';

const dateIn = (name, value) => '<input type="date" name="' + name + '" max="' + today() + '" value="' + esc(value || "") + '">';
const otherRow = (t, i) => '<div class="other">' + field("Name", '<input type="text" name="other' + i + '" maxlength="60" value="' + esc(t.name) + '">') + field("Date", dateIn("when" + i, t.on)) +
  '<button type="button" class="round" data-drop-other aria-label="Remove ' + (esc(t.name) || "this training") + '">' + icon("minus") + "</button></div>";

const NEW_SITTER = { first_name: "", parent_is: "", pronouns: "", avatar: "bear", color: "sky", grade: "", level: "", rate: null, rate_extra: 0, travel_miles: 1, zips: [],
  ages: [], max_kids: 2, training: [], training_on: {}, training_other: [], helps: [], skills: "", needs_ride: false, about: "", paused: false, visible_to: "everyone", hours: {}, max_hours: 4, draft: true, steps: [] };

// Each step: its name in the list, its question, its fields, and what it
// gives back to be saved. ask() may refuse with a sentence.
const STEPS = [
  { key: "name", label: "Student", title: (n) => (n ? "About " + n : "Who is babysitting?"),
    // One of the family's kids, whose name, grade and school are kept with the others.
    html: (v) => (v.kid_id && S.joining ? "" : v.kid_id ? '<div class="kid-card"><p><strong>' + esc(v.first_name) + '</strong><span class="sub block-line">' + esc(schoolLine({ grade: v.grade > 12 ? null : v.grade, school: v.school ? { name: v.school } : null })) + '</span></p><a href="/kids">Edit in Kids and schools</a></div>' : '<div id="who-sits" class="field"></div>') +
      picks("You are their", "parent_is", Object.entries(PARENT_IS).map(([k, l]) => [k, capital(l)]), v.parent_is) +
      picks("Pronouns", "pronouns", [["", "Not shown"]].concat(Object.entries(PRONOUNS)), v.pronouns),
    bind: () => {
      const box = $("#who-sits");
      if (!box) return;
      const could = S.me.kids.filter((k) => mayBabysit(k) && !k.sitter);
      const asked = new URLSearchParams(location.search).get("kid");
      const on = could.some((k) => k.id === asked) ? asked : could.length === 1 ? could[0].id : "";
      box.innerHTML = '<fieldset class="checks"><legend>Student</legend>' + could.map((k) => '<label class="check"><input type="radio" name="kid_id" value="' + esc(k.id) + '"' + (k.id === on ? " checked" : "") + "><span>" + esc(k.name) + "<small>" + esc(schoolLine(k)) + "</small></span></label>").join("") + '</fieldset><p class="sub block-s">Babysitters are in 6th to 12th grade.</p><p class="block-s"><a href="/family/new?kid=new">Someone else</a></p>';
    },
    ask: (f) => {
      if ($("#who-sits") && !f.kid_id) throw new Error("Choose the student.");
      if (!f.parent_is) throw new Error("Choose what you are to them.");
      return f;
    } },
  { key: "kind", label: "Kind of sitter", title: (n) => "How will " + n + " babysit?",
    html: (v) => choices("", choice("radio", "level", "helper", v.level === "helper", "helper", "peach", "Mother's Helper", "A parent is at home the whole time.") +
      choice("radio", "level", "sitter", v.level === "sitter", "sitter", "mint", "Babysitter", "In charge while the parents are out.") +
      choice("radio", "level", "with_adult", v.level === "with_adult", "with_adult", "lilac", "Student + Parent", "You go along and stay.")) +
      '<p class="note" id="may-go"' + (v.level === "sitter" ? "" : " hidden") + ">The first time a family books " + esc(v.first_name) + ", you can say whether you will go along to that booking.</p>",
    bind: (form) => form.addEventListener("change", () => { $("#may-go").hidden = form.elements.level.value !== "sitter"; }),
    ask: (f) => { if (!f.level) throw new Error("Choose one."); return f; } },
  { key: "kids", label: "Ages", title: (n) => "Which kids can " + n + " watch?",
    html: (v) => choices("", Object.keys(WHO).map((k) => choice("checkbox", "ages", k, v.ages.includes(k), k, AGE_COLOR[k], WHO[k][0], WHO[k][1])).join(""), "small") +
      picks("Most kids at once", "max_kids", [1, 2, 3, 4, 5, 6].map((n) => [n, n]), v.max_kids),
    ask: (f) => { if (!f.ages.length) throw new Error("Choose at least one age."); return f; } },
  { key: "price", label: "Price", title: (n) => "What does " + n + " charge?",
    html: (v) => '<div class="row">' + field("Price per hour", dollars("rate", 200, v.rate)) +
      field("Each additional kid adds", dollars("rate_extra", 50, v.rate_extra)) + "</div>" +
      '<div class="block-s" id="price-says" role="status"></div>',
    ask: (f) => { if (f.rate === "") throw new Error("Enter an hourly rate."); return { ...f, rate_extra: f.rate_extra || "0" }; } },
  { key: "area", label: "Area", title: (n) => "How far will " + n + " go?",
    // Either a distance from home, on a slider that stops at the distances in MILES, or ZIP codes.
    // Their box has no inputmode, since the number keys of an iPhone have no comma.
    html: (v) => {
      const near = v.travel_miles != null;
      const stop = near ? MILES.reduce((best, [m], i) => (Math.abs(m - v.travel_miles) < Math.abs(MILES[best][0] - v.travel_miles) ? i : best), 0) : 2;
      return picks("Where they go", "goes", [["near", "A distance from home"], ["zips", "Certain ZIP codes"]], near ? "near" : "zips") +
        '<div id="goes-near" class="block-s"' + (near ? "" : " hidden") + '><label class="field slider"><span>Up to <output id="far"></output></span>' +
        '<input type="range" name="stop" min="0" max="' + (MILES.length - 1) + '" step="1" value="' + stop + '"></label>' +
        (S.me.located ? "" : '<p class="note">Distance is measured from your home. <a href="/account">Add your address</a></p>') + "</div>" +
        '<div id="goes-zips" class="block-s"' + (near ? " hidden" : "") + ">" + field("ZIP codes they can go to", '<input type="text" name="zips" autocomplete="off" value="' + esc(v.zips.join(", ")) + '">', "Separate with commas, such as 11215, 11217") + "</div>" +
        '<label class="check"><input type="checkbox" name="needs_ride"' + (v.needs_ride ? " checked" : "") + "><span>Needs a ride home<small>Parents see about how many miles.</small></span></label>";
    },
    bind: (form) => {
      const slide = form.elements.stop;
      const say = () => { const l = MILES[slide.value][1]; $("#far").textContent = l.toLowerCase(); slide.setAttribute("aria-valuetext", l); };
      slide.addEventListener("input", say);
      say();
      for (const x of $$('input[name="goes"]', form)) x.addEventListener("change", () => {
        $("#goes-near").hidden = x.value !== "near";
        $("#goes-zips").hidden = x.value !== "zips";
      });
    },
    ask: (f) => {
      const { needs_ride } = f;
      if (f.goes === "near") return { needs_ride, travel_miles: MILES[f.stop][0], zips: [] };
      const zips = f.zips.split(/[\s,;]+/).filter(Boolean);
      if (!zips.length) throw new Error("Enter at least one ZIP code.");
      if (zips.some((z) => !/^\d{5}$/.test(z))) throw new Error("Each ZIP code is 5 digits.");
      return { needs_ride, travel_miles: null, zips };
    } },
  { key: "hours", label: "Hours", title: (n) => "When is " + n + " free in a usual week?", html: weekFields, save: (id, f) => api("set_hours", { id, ...readWeek(f) }) },
  { key: "training", label: "Training and help", title: (n) => "What has " + n + " learned?",
    html: (v) => choices("Training", choice("checkbox", "training", "course", v.training.includes("course"), "course", "butter", "Babysitting course", "Red Cross, a hospital, or a school class.") +
      choice("checkbox", "training", "cpr", v.training.includes("cpr"), "cpr", "pink", "CPR", "A certificate that has not run out.") +
      choice("checkbox", "training", "first_aid", v.training.includes("first_aid"), "first_aid", "peach", "First aid", "Cuts, burns, choking.") +
      choice("checkbox", "training", "epinephrine", v.training.includes("epinephrine"), "epinephrine", "sky", "Epinephrine", "For severe allergies. Code Ana or the Red Cross."), "small") +
      '<div class="row block-s" id="when-trained">' + Object.entries(TRAINING).map(([k, l]) => '<div data-on="' + k + '"' + (v.training.includes(k) ? "" : " hidden") + ">" + field(l + " date", dateIn("on_" + k, v.training_on[k])) + "</div>").join("") + "</div>" +
      '<fieldset class="checks others"><legend>Other training</legend><div id="others">' + v.training_other.map(otherRow).join("") + '</div><button type="button" class="btn" id="add-other">Add training</button></fieldset>' +
      choices("Can also help with", choice("checkbox", "helps", "homework", v.helps.includes("homework"), "homework", "sky", "Homework") +
      choice("checkbox", "helps", "bedtime", v.helps.includes("bedtime"), "bedtime", "lilac", "Bedtime") +
      choice("checkbox", "helps", "dinner", v.helps.includes("dinner"), "dinner", "mint", "Making dinner"), "small") +
      field("Skills", '<input type="text" name="skills" maxlength="200" value="' + esc(v.skills) + '">', "Separate with commas, such as lifeguard, plays piano, speaks Spanish"),
    bind: (form) => {
      for (const x of $$('input[name="training"]', form)) x.addEventListener("change", () => { $('[data-on="' + x.value + '"]', form).hidden = !x.checked; });
      const box = $("#others");
      const add = $("#add-other");
      let made = $$(".other", box).length;
      const count = () => { add.hidden = $$(".other", box).length >= 5; };
      add.addEventListener("click", () => {
        box.insertAdjacentHTML("beforeend", otherRow({ name: "", on: "" }, made++));
        $(".other:last-child input", box).focus();
        count();
      });
      box.addEventListener("click", (e) => {
        const b = e.target.closest("[data-drop-other]");
        if (!b) return;
        b.closest(".other").remove();
        count();
        form.dispatchEvent(new Event("input"));
        (add.hidden ? $("input", box) : add).focus();
      });
      count();
    },
    ask: (f) => {
      const out = { training: f.training || [], helps: f.helps || [], skills: f.skills, training_on: {}, training_other: [] };
      const past = (d) => { if (d && d > today()) throw new Error("A training date cannot be in the future."); return d || null; };
      for (const k of out.training) if (past(f["on_" + k])) out.training_on[k] = f["on_" + k];
      for (const k of Object.keys(f).filter((x) => /^other\d+$/.test(x))) {
        const on = past(f["when" + k.slice(5)]);
        if (f[k]) out.training_other.push({ name: f[k], on });
        else if (on) throw new Error("Name the training.");
      }
      return out;
    } },
  { key: "about", label: "About", title: (n) => "Introduce " + n,
    html: (v) => field("About " + esc(v.first_name), '<textarea name="about" maxlength="600">' + esc(v.about) + "</textarea>", "Optional. What they are like, and what they enjoy doing with kids.") +
      '<fieldset class="checks faces" id="faces"><legend>Avatar</legend>' + Object.entries(AVATARS).map(([k, a]) => '<label><input type="radio" name="avatar" value="' + k + '"' + (k === v.avatar ? " checked" : "") + ">" +
        avatar({ avatar: k, color: v.color }) + '<span class="sr">' + a[0] + "</span></label>").join("") + "</fieldset>" +
      '<fieldset class="checks faces swatches"><legend>Background</legend>' + Object.entries(COLORS).map(([k, l]) => '<label><input type="radio" name="color" value="' + k + '"' + (k === v.color ? " checked" : "") + ">" +
        '<span class="ava bg-' + k + '"></span><span class="sr">' + l + "</span></label>").join("") + "</fieldset>" },
  { key: "seen", label: "Who sees it", title: (n) => "Who can see " + n + "'s page?",
    html: (v) => choices("", choice("radio", "visible_to", "everyone", v.visible_to === "everyone", "everyone", "mint", "Every family nearby", "Parents you know, and parents known to someone you know, see the whole page. Others see only the grade, the price and about how far, and no names.") +
      choice("radio", "visible_to", "school", v.visible_to === "school", "at_school", "sky", "Families at our schools or groups", S.me.schools.length ? S.me.schools.map((x) => x.name).join(", ") + "" : "You have not added any yet.") +
      choice("radio", "visible_to", "known", v.visible_to === "known", "known", "pink", "Only families we know", "Those you invited or said you know.")) },
];
// The steps a page cannot go without. The rest may be skipped and filled in later.
const NEEDED = ["name", "kind", "kids", "price"];
/** How far into the steps a page may go: to the first needed one not saved yet. */
const reach = (s) => { const i = STEPS.findIndex((x) => NEEDED.includes(x.key) && !s.steps.includes(x.key)); return !s.draft || i < 0 ? STEPS.length - 1 : i; };
const nextStep = (s) => (STEPS.find((x) => !s.steps.includes(x.key)) || STEPS[STEPS.length - 1]).key;

/** Hides a student from other families for a while, or shows them again. Nothing else about them changes. */
async function setPaused(s, on) {
  try { await api("save_sitter", { id: s.id, paused: on }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
  toast(s.first_name + (on ? " is paused" : " can be seen again"));
  render();
}
async function pauseSitter(s, on) {
  if (!(await mayLeave())) return;
  if (on && !(await confirmFirst("Pause " + s.first_name + "'s account?", "Other families do not see " + s.first_name + " until you turn it back on. Bookings already made stay.", "Pause"))) return;
  await setPaused(s, on);
}
/** Asks before a student is taken off the site. Pausing is offered too, for one who may be back. */
async function dropSitter(s) {
  let then = "";
  await new Promise((done) => {
    const may = !s.draft && !s.paused;
    const d = dialog({ title: "Remove " + s.first_name + "'s account?", body: "<p>Any booking coming up is canceled, and the other parent is told." + (may ? " You can pause it instead, and turn it back on later." : "") + "</p>", submit: "Remove",
      left: may ? '<button type="button" class="btn left" id="pause-instead">Pause instead</button>' : "", work: async () => { then = "drop"; } });
    if (may) $("#pause-instead", d).addEventListener("click", () => { then = "pause"; d.close(); });
    d.addEventListener("close", done);
  });
  if (then === "pause") return setPaused(s, true);
  if (then !== "drop") return;
  try { await api("remove_sitter", { id: s.id }); } catch (x) { if (!(x instanceof Halt)) toast(x.message); return; }
  await loadMe();
  go("/family", true);
}

/** The first step for a student who is not one of the family's kids yet. */
function newStudentPage() {
  return {
    title: "Add a student",
    html: studentHead() + '<div class="wizard">' + stepList(STEPS.map((x, i) => ({ label: x.label, on: i === 0, off: i > 0 }))) + '<div class="wizard-body"><p class="sub">Step 1 of ' + STEPS.length + "</p><h2>Who is babysitting?</h2>" +
      (S.me.home ? '<div class="block-s" id="new-student"></div>' : '<p class="note block-s"><a href="/account">Add your home address</a> first, to see the schools near you.</p>') + "</div></div>",
    bind() {
      if ($("#new-student")) kidForm($("#new-student"), null, myZip(), { babysits: true, done: (k) => go("/family/new?kid=" + k.id, true) });
    },
  };
}

/**
 * The numbered steps beside a form. Each of list is { label, to, done, on, off },
 * with to the address in data-to. One that is under the step before it has no number.
 */
const stepList = (list) => {
  let n = 0;
  return '<nav class="wizard-steps" aria-label="Steps"><ol class="steps">' + list.map((x) => { if (!x.under) n++; return "<li" + (x.under ? ' class="under"' : "") + '><button type="button" data-to="' + esc(x.to || "") + '"' + (x.on ? ' aria-current="step"' : "") + (x.off ? " disabled" : "") + ">" +
    '<span class="step-dot' + (x.done ? " done" : "") + '">' + (x.done ? icon("check") : x.under ? "" : n) + "</span><span>" + esc(x.label) + (x.done && x.says ? '<span class="sr">, done</span>' : "") + "</span></button></li>"; }).join("") + "</ol></nav>";
};

/** On a phone the steps are in a row wider than the screen. */
function showStep() {
  const here = $('[aria-current="step"]');
  here.closest("ol").scrollLeft = here.offsetLeft - 20;
}

/** Over a page about one of the member's students: the way back and the name, which opens the page others see. */
const studentHead = (s, page = "", more = "") => '<div class="head"><div class="who">' + backTo("/family", "My students") + "<h1>" +
  (page ? '<a href="/sitters/' + esc(s.id) + '">' + esc(s.first_name) + "</a> " + page : "Add a student") + "</h1></div>" + more + "</div>";

async function sitterFormPage(id, key) {
  const joining = S.joining;
  const mine = S.me.sitters || S.me.kids.some((k) => k.sitter) ? (await api("family")).sitters : [];
  // What the parent is to one student they most likely are to the next.
  let v = { ...NEW_SITTER, parent_is: (mine.find((s) => s.parent_is) || NEW_SITTER).parent_is };
  if (id) {
    v = mine.find((x) => x.id === id);
    if (!v) return notFound();
  }
  // While someone joins, every kid who babysits has their steps in the one list.
  const all = joining ? babysitters(mine) : [];
  if (joining && id && !v.draft) return moveTo("/family/" + id + "/edit/" + (key || STEPS[0].key));
  if (joining && !id) {
    if (!all.length) return moveTo("/welcome/kids");
    const asked = new URLSearchParams(location.search).get("kid");
    const one = all.find((s) => s.kid.id === asked);
    if (!one || one.v) return moveTo(signUpPath(one || all.find((s) => !ready(s.v)) || all[0]));
    v = { ...v, kid_id: one.kid.id, first_name: one.kid.name, grade: one.kid.grade };
  }
  const here = all.findIndex((s) => s.kid.id === v.kid_id);
  // A student who is not one of the family's kids yet is added first, in a form of their own.
  if (!id && !joining && (new URLSearchParams(location.search).get("kid") === "new" || !S.me.kids.some((k) => mayBabysit(k) && !k.sitter))) return newStudentPage();
  // A draft's kind is not known until it is chosen.
  if (id && v.draft && !v.steps.includes("kind")) v.level = "";
  const at = Math.max(0, STEPS.findIndex((x) => x.key === key));
  const step = STEPS[at];
  const last = at === STEPS.length - 1;
  const link = (i, of = id) => (joining ? "/welcome/student/" + of + "/" : "/family/" + of + "/edit/") + STEPS[i].key;
  if (id && at > reach(v)) return moveTo(link(reach(v)));
  const todo = STEPS.filter((x) => x !== step && !v.steps.includes(x.key));
  const saved = (x) => v.steps.includes(x.key);
  const list = joining ? signUpList(all, WELCOME.length, here, at) : STEPS.map((x, i) => ({ label: x.label, to: id ? link(i) : "", done: saved(x), says: v.draft, on: i === at, off: i > (id ? reach(v) : 0) }));
  // Before the first step comes the end of the student before, or the parent's own last step.
  const before = at ? link(at - 1) : !joining ? "" : here > 0 ? signUpPath(all[here - 1], true) : WELCOME[WELCOME.length - 1][0];
  // The ones still to set up, this one aside. Nothing is published until there are none.
  const rest = all.filter((s, i) => i !== here && !ready(s.v));
  const next = rest.find((s) => all.indexOf(s) > here) || rest[0];
  const count = joining ? v.first_name + ", step " : "Step ";
  return {
    title: v.draft ? "Add a student" : v.first_name + " Edit",
    html: (joining ? "" : studentHead(v, v.draft ? "" : "Edit", v.paused ? '<span class="mark off">Paused</span>' : "")) + '<div class="wizard">' + stepList(list) + (v.draft ? "" : '<div class="wizard-drop"><button type="button" class="btn" id="pause">' + (v.paused ? "Resume " : "Pause ") + esc(v.first_name) + '\'s account</button><button type="button" class="linkish" id="drop">Remove ' + esc(v.first_name) + "'s account</button></div>") +
      '<form id="step" novalidate>' + (v.draft ? '<p class="sub">' + esc(count + (at + 1) + " of " + STEPS.length + (next ? ". " + next.kid.name + " is next." : "")) + "</p>" : "") + (joining ? "<h1>" : "<h2>") + esc(step.title(v.first_name)) + (joining ? "</h1>" : "</h2>") + '<div class="block-s">' + step.html(v) + "</div>" +
      (last && v.draft && todo.length ? '<div class="note block"><strong>Not filled in yet</strong><div class="actions">' + todo.map((x) => '<button type="button" class="btn" data-to="' + link(STEPS.indexOf(x)) + '">' + x.label + "</button>").join("") + "</div></div>" : "") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions wizard-foot">' +
      (v.draft && before ? '<button type="button" class="btn" data-to="' + before + '">Back</button>' : "") +
      (v.draft && id ? (last ? '<a class="btn" href="/family">Finish later</a>' : NEEDED.includes(step.key) ? "" : '<button type="button" class="linkish" id="skip">Skip for now</button>') : "") +
      '<button type="submit" class="btn primary">' + (!v.draft ? "Save" : !last ? "Continue" : next ? "Continue to " + esc(next.kid.name) : joining ? "Finish" : "Publish") + "</button></div></form></div>",
    bind() {
      const form = $("#step");
      let touched = false;
      form.addEventListener("input", () => { touched = true; });
      const save = async (more = {}) => {
        const f = step.ask ? step.ask(values(form)) : values(form);
        if (step.save) { await step.save(id, f); return id; }
        return (await api("save_sitter", { ...f, ...more, step: step.key, ...(id ? { id } : { draft: true, ...(v.kid_id ? { kid_id: v.kid_id } : {}) }) })).id;
      };
      onSubmit(form, async () => {
        const saved = await save(last && v.draft && !next ? { draft: false } : {});
        // The others were left as drafts, to go back to until now.
        if (last && !next) for (const s of all) if (s.kid.id !== v.kid_id) await api("save_sitter", { id: s.v.id, draft: false });
        touched = false;
        await loadMe();
        if (!v.draft) { toast("Saved"); return render(); }
        if (last && next) return go(signUpPath(next));
        if (last) {
          toast(joining ? "You are all set" : v.first_name + "'s page is up");
          if (joining) return doneJoining();
          return go("/sitters/" + saved);
        }
        return go(link(at + 1, saved), !id);
      });
      // Going to another step keeps what was changed on this one.
      for (const b of $$("[data-to]")) b.addEventListener("click", async () => {
        try {
          // Going back from a page not begun yet does not have to be filled in.
          if (touched) await (id ? save() : save().then(loadMe, () => {}));
          form.clean();
          go(b.dataset.to);
        } catch (x) {
          if (x instanceof Halt) return;
          showError($(".error", form), x);
        }
      });
      const skip = $("#skip");
      if (skip) skip.addEventListener("click", () => { form.clean(); go(link(at + 1)); });
      showStep();

      if (step.bind) step.bind(form);
      const says = $("#price-says");
      if (says) {
        const draw = () => {
          const rate = parseInt(form.elements.rate.value, 10);
          const extra = parseInt(form.elements.rate_extra.value, 10) || 0;
          says.hidden = Number.isNaN(rate);
          says.innerHTML = Number.isNaN(rate) ? "" : '<dl class="rates">' + Array.from({ length: Math.min(v.max_kids, 4) }, (_, i) => "<div><dt>" + plural(i + 1, "kid", "kids") + "</dt><dd>$" + (rate + extra * i) + "<span>/hr</span></dd></div>").join("") + "</dl>";
        };
        form.addEventListener("input", draw);
        draw();
      }
      // The avatars are shown on the background that is chosen.
      for (const c of $$('input[name="color"]', form)) c.addEventListener("change", () => {
        for (const a of $$("#faces .ava", form)) a.className = "ava bg-" + c.value;
      });
      const drop = $("#drop");
      if (drop) drop.addEventListener("click", () => dropSitter(v));
      if ($("#pause")) $("#pause").addEventListener("click", () => pauseSitter(v, !v.paused));
      watch(form, !v.draft);
    },
  };
}

async function familyPage() {
  const fam = await api("family");
  const foot = (s) => (s.draft ? '<a class="btn primary" href="/family/' + esc(s.id) + "/edit/" + nextStep(s) + '">Continue<span class="sr"> with ' + esc(s.first_name) + '</span></a><button type="button" class="btn" data-drop-sitter="' + esc(s.id) + '">Remove<span class="sr"> ' + esc(s.first_name) + "</span></button>"
    : '<a class="btn" href="/family/' + esc(s.id) + '/edit/name">Edit<span class="sr"> ' + esc(s.first_name) + "</span></a>" +
      '<a class="btn" href="/family/' + esc(s.id) + '">Availability<span class="sr"> of ' + esc(s.first_name) + "</span></a>" +
      (isShown(s) ? '<button type="button" class="btn" data-share="' + esc(s.id) + '">Share link<span class="sr"> to ' + esc(s.first_name) + "'s page</span></button>" : ""));
  // The same boxes as elsewhere, with the school and what its parent can do along the bottom.
  const student = (s) => '<li class="tile">' + avatar(s, "small") + '<div class="tile-in"><div class="tile-top"><h2><a href="/sitters/' + esc(s.id) + '">' + esc(s.first_name) + "</a></h2></div>" +
    "<p>" + esc(schoolLine({ grade: s.grade > 12 ? null : s.grade, school: s.school ? { name: s.school } : null })) + "</p><p>" + (s.draft && !s.steps.includes("kind") ? "" : esc(LEVEL[s.level]) + " \u00b7 ") + (s.sits > 0 ? plural(s.sits, "sit", "sits") : '<em class="tile-new">New</em>') + "</p>" +
    '<p class="tile-price">' + (s.rate == null ? "No price yet" : "$" + esc(s.rate) + "/hr") + "</p>" + marks(s) + '</div><div class="tile-foot">' + foot(s) + "</div></li>";
  return {
    title: "My students",
    html: '<div class="head"><h1>My students</h1><a class="btn primary" href="/family/new">Add a student</a></div>' +
      (fam.sitters.length ? '<ul class="tiles">' + fam.sitters.map(student).join("") + "</ul>"
        : '<p class="panel">Add a page for a student/child of yours who babysits. You will manage all the messages with the other parents.</p>'),
    bind() {
      bindShare(fam.sitters);
      for (const b of $$("[data-drop-sitter]")) b.addEventListener("click", () => dropSitter(fam.sitters.find((s) => s.id === b.dataset.dropSitter)));
    },
  };
}

/** A calendar of sits in one box and the ones of the month shown, or of the date picked, in another. With one, they are all of the same student, who is not named again. */
function sitsCalendar(box, under, sits, one) {
  const named = (x) => (x.asked ? x.sitter : x.for);
  // The initial is drawn by the stylesheet, so a day is read out by its date and names alone.
  const face = (x) => (!x.avatar ? "" : x.asked ? avatar(x, "tiny") : '<span class="duo"><span class="ava all" data-initial="' + esc(String(x.for || "?").trim().charAt(0).toUpperCase()) + '"></span>' + avatar(x, "tiny") + "</span>");
  const now = today();
  const byDay = new Map();
  for (const x of sits) byDay.set(x.day, (byDay.get(x.day) || []).concat(x));
  const days = [...byDay.keys()].sort();
  const list = (title, some) => {
    under.innerHTML = some.length ? some.map((x) => { const h = hoursBetween(x.start, x.end); return '<li><a class="hire" href="/bookings/' + esc(x.id) + '">' + bookingFace({ ...x, other: { id: true, name: x.for } }) + "<span>" + (one && x.asked ? "" : "<strong>" + esc(named(x)) + (x.asked ? "" : '<span class="sr"> for ' + esc(x.sitter) + "</span>") + "</strong>") + "<span>" + whenOf(x) + "</span></span></a>" +
      (h && x.rate != null ? "<span>$" + Math.round(x.rate * h) + "</span>" : "") + "</li>"; }).join("") : '<li class="sub">No bookings in ' + esc(title) + "</li>";
  };
  const ym = now.slice(0, 7);
  calendar(box, { shows: days.some((d) => d.startsWith(ym)) ? now : days.filter((d) => d < now).pop() || days[0] || now, from: days[0], months: 13,
    state: (day) => { const x = byDay.get(day); return x ? { open: true, says: x.map((y) => named(y) + (y.asked ? "" : " for " + y.sitter) + ", " + fmtHoursOf(y.start, y.end)).join(" and "), faces: x.map(face).filter(Boolean) } : { open: false }; },
    onMonth: (month, title) => list(title, sits.filter((x) => x.day.startsWith(month)).reverse()), onPick: (day) => list(fmtDay(day), byDay.get(day)) });
}

// When the member hired one sitter. The calendar of everyone's sits is on Bookings.
async function hiredPage(id) {
  const sits = (await api("sits")).sits.filter((x) => x.asked && x.sitter_id === id);
  if (!sits.length) return notFound();
  const one = sits[0];
  return {
    title: "When you hired " + one.sitter,
    html: '<div class="head"><div class="who">' + backTo("/sitters/" + esc(id), esc(one.sitter)) + "<h1>When you hired " + esc(one.sitter) + "</h1></div>" + (one.open ? '<a class="btn" href="/sitters/' + esc(id) + '">Hire ' + esc(one.sitter) + " again</a>" : "") + "</div>" +
      '<div class="split"><div id="cal" class="cal-wide"></div><ul class="people" id="month"></ul></div>',
    bind() { sitsCalendar($("#cal"), $("#month"), sits, true); },
  };
}

async function accountPage() {
  const acct = accountForm(false);
  const me = S.me;
  const p = me.partner;
  // Both parents, the primary one first, whose name other families see.
  const parent = (name, email, mark) => "<li><span>" + esc(name) + (email ? '<span class="sub">, ' + esc(email) + "</span>" : "") + "</span>" + mark + "</li>";
  const primary = '<span class="mark accepted">Primary</span>';
  const second = "<section><h2>Parents</h2>" + (!me.owner ? '<ul class="people block-s">' + parent(me.with, "", primary) + parent(me.name, me.login, "") + '</ul><div class="actions block-s"><button type="button" class="btn" data-drop-partner>Leave this account</button></div>'
    : p ? '<ul class="people block-s">' + parent(me.name, me.login, primary) + parent(p.name, p.email, p.joined ? "" : '<span class="mark wait">Not yet</span>') + '</ul><div class="actions block-s">' + (p.joined ? '<button type="button" class="btn" id="make-primary">Make ' + esc(first(p.name)) + " the primary parent</button>" : "") + '<button type="button" class="btn" data-drop-partner>Remove ' + esc(first(p.name)) + "</button></div>"
      : '<p class="block-s">Another parent can sign in with their own email to find sitters and answer messages with you.</p><div class="actions block-s"><button type="button" class="btn" id="add-partner">Add a parent</button></div>') + "</section>";
  const refs = '<section class="block"><h2>Referrals</h2><p class="block-s">What sitters\' parents wrote about your family.</p><div class="actions block-s"><a class="btn" href="/members/' + esc(me.id) + '">See your referrals</a></div></section>';
  const blocked = me.blocked.length ? '<section class="block"><h2>Blocked</h2>' + me.blocked.map((x) => blockButton(x, true)).join("") + "</section>" : "";
  return {
    title: "Profile",
    html: section("Settings", "/account") + acct.html + '<div class="split block"><div>' + second + refs + blocked + "</div>" +
      (me.owner ? '<section><h2>Delete your account</h2><p class="block-s">Your profile, student pages, requests and messages are deleted for good.</p><div class="actions block-s"><button type="button" class="btn danger" id="delete-me">Delete account</button></div></section>' : "") + "</div>",
    bind() {
      acct.bind();
      bindBlock(main);
      const add = $("#add-partner");
      if (add) add.addEventListener("click", () => dialog({
        title: "Add a parent",
        body: field("Name", '<input type="text" name="name" maxlength="80" autocomplete="off" required>') + field("Email", '<input type="email" name="email" autocomplete="off" autocapitalize="none" spellcheck="false" required>') +
          '<p class="sub small block-s">They see and can change everything on this account. They need to be 18 or older.</p>',
        submit: "Send invitation",
        work: async (v) => {
          if (!v.name) throw new Error("Enter their name.");
          S.me = { ...S.me, ...(await api("add_partner", v)).me };
          toast("Invitation sent");
          render();
        },
      }));
      const lead = $("#make-primary");
      if (lead) lead.addEventListener("click", async () => {
        if (!(await confirmFirst("Make " + first(p.name) + " the primary parent?", "Other families see " + first(p.name) + "'s name first and write to them. Only the primary parent can remove the other one, change this or delete the account.", "Make primary"))) return;
        await orToast(api("make_primary").then(async () => { await loadMe(); toast(first(p.name) + " is the primary parent"); render(); }));
      });
      const drop = $("[data-drop-partner]");
      if (drop) drop.addEventListener("click", async () => {
        if (!(await confirmFirst(me.owner ? "Remove " + first(p.name) + "?" : "Leave this account?", me.owner ? "They will not be able to sign in to this account." : "You will be signed out.", me.owner ? "Remove" : "Leave"))) return;
        try {
          const d = await api("remove_partner");
          if (!me.owner) { S.me = null; return go("/", true); }
          S.me = { ...S.me, ...d.me };
          if (d.new_link) toast("Removed. " + NEW_LINK);
          render();
        } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
      });
      const gone = $("#delete-me");
      if (gone) gone.addEventListener("click", () => dialog({
        title: "Delete your account?",
        body: "<p>This cannot be undone. Any booking coming up is canceled, and the other parent is told.</p>" + field("Type delete to confirm", '<input type="text" name="sure" autocomplete="off" autocapitalize="none" required>'),
        submit: "Delete account",
        work: async (v) => {
          if (v.sure.toLowerCase() !== "delete") throw new Error("Type the word delete.");
          await api("delete_account");
          S.me = null;
          toast("Your account is deleted");
          go("/", true);
        },
      }));
    },
  };
}

/** The first thing a second parent sees: whose account it is, and what they agree to. */
function partnerPage() {
  return {
    title: "Welcome",
    html: '<div class="head"><div><h1>Welcome, ' + esc(first(S.me.called)) + '</h1><p class="lead">' + esc(S.me.with) + ' added you to their family. You both see and answer everything on this account.</p></div></div><form id="join-in" novalidate>' + agree("continuing") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Continue</button><button type="button" class="btn" id="not-mine">This is not my family</button></div></form>',
    bind() {
      $("#not-mine").addEventListener("click", async () => {
        await orToast(api("remove_partner"));
        await loadMe();
        go("/", true);
      });
      onSubmit($("#join-in"), async () => { await api("partner_agree"); await loadMe(); planTour(); go(takeAfter() || "/sitters", true); });
    },
  };
}

async function savedPage() {
  const d = await api("sitters", { saved: true });
  return {
    title: "My saved sitters",
    html: '<div class="head"><h1>My saved sitters</h1></div>' + (d.sitters.length ? '<ul class="tiles">' + d.sitters.map((s) => tile(s)).join("") + "</ul>"
      : '<p class="empty">The heart on a sitter keeps them here. <a href="/sitters">Find a sitter</a></p>'),
  };
}

// When one of your sitters is free: the hours of a usual week, and any date that differs.
const addDays = (day, n) => { const d = dateOf(day); d.setDate(d.getDate() + n); return ymd(d); };
/**
 * Changed dates as the ranges they were set in. Dates with the same hours
 * are one range when they are every such day of the week from the first to
 * the last, and runs of dates in a row when they are not.
 */
function inRanges(dates) {
  const alike = new Map();
  for (const x of dates) { const k = x.off ? "off" : x.start + x.end; alike.set(k, (alike.get(k) || []).concat(x)); }
  const out = [];
  const dow = (x) => dateOf(x.day).getDay();
  const put = (run, some) => out.push({ ...run[0], some, from: run[0].day, to: run[run.length - 1].day, days: [...new Set(run.map(dow))].sort() });
  for (const same of alike.values()) {
    const on = new Set(same.map(dow));
    const end = same[same.length - 1].day;
    let n = 0;
    for (let d = same[0].day; d <= end; d = addDays(d, 1)) if (on.has(dateOf(d).getDay())) n++;
    if (n === same.length && n > on.size) { put(same, on.size < 7); continue; }
    let run = [];
    for (const x of same) {
      if (run.length && addDays(run[run.length - 1].day, 1) !== x.day) { put(run); run = []; }
      run.push(x);
    }
    put(run);
  }
  return out.sort((a, b) => a.from.localeCompare(b.from));
}

async function availabilityPage(id) {
  const fam = await api("family");
  const s = fam.sitters.find((x) => x.id === id);
  if (!s) return notFound();
  const days = new Map(s.days.map((x) => [x.day, x]));
  const booked = new Set(s.booked);
  const span = (w) => fmtHoursOf(w[0], w[1]);
  const usual = (day) => s.hours[dateOf(day).getDay()] || null;
  const windowOf = (day) => { const x = days.get(day); return x ? (x.off ? null : [x.start, x.end]) : usual(day); };
  const changed = inRanges([...days.values()]);
  const when = (x) => (x.from === x.to ? fmtDay(x.from) : fmtDay(x.from) + " to " + fmtDay(x.to) + (!x.some ? "" : ", " + ({ 12345: "weekdays", "06": "weekends" }[x.days.join("")] || x.days.map((d) => DAYS[d]).join(", "))));
  // The month last worked in is kept while the page is drawn again after a save.
  const shows = S.free && S.free.id === id ? S.free.day : "";
  const dateBox = (label, name) => field(label, '<input type="date" name="' + name + '" min="' + today() + '" max="' + addDays(today(), 365) + '">');
  return {
    title: s.first_name + "'s availability",
    html: studentHead(s, "Availability", '<a class="btn" href="/family/' + esc(id) + '/edit/hours">Usual hours</a>') +
      '<div class="split"><div id="cal" class="cal-wide cal-low"></div><div><form id="set" novalidate><div class="row">' + dateBox("First date", "from") + dateBox("Last date", "to") + "</div>" +
      picks("Hours", "mode", [["week", "Usual"], ["off", "Not free"], ["hours", "Other hours"]], "week") +
      '<div class="row block-s" id="set-hours" hidden>' + field("Start", '<select name="start">' + startOptions("16:00") + "</select>") + field("End", '<select name="end">' + endOptions("20:00", "16:00") + "</select>") + "</div>" +
      '<div id="set-days" hidden>' + checks("Days", "days", Object.fromEntries([1, 2, 3, 4, 5, 6, 0].map((n) => ["d" + n, DAYS[n]])), ["d0", "d1", "d2", "d3", "d4", "d5", "d6"], "inline") + "</div>" +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Save</button><button type="button" class="btn" id="unset" hidden>Clear</button></div></form>' +
      (changed.length ? '<section class="block"><h2>Dates you changed</h2><ul class="people block-s">' + changed.map((x, i) => "<li><span>" + esc(when(x)) + '<span class="sub block-line">' + (x.off ? "Not free" : esc(span([x.start, x.end]))) + "</span></span>" +
        '<button type="button" class="btn" data-usual="' + i + '">Back to usual<span class="sr">, ' + esc(when(x)) + "</span></button></li>").join("") + "</ul></section>" : "") +
      "</div></div>",
    bind() {
      const form = $("#set");
      const el = form.elements;
      const save = async (body, day) => { await api("set_days", { id, ...body }); S.free = { id, day }; toast("Saved"); render(); };
      // The hours chosen stay whichever dates are picked after. Until some are, they are those of the first date.
      let chosen = false;
      /** The days of the week in the dates picked. Only three or more have to be told apart. */
      const daysIn = () => { const on = new Set(); for (let d = el.from.value, k = 0; d && d <= el.to.value && k < 7; d = addDays(d, 1), k++) on.add(dateOf(d).getDay()); return on.size > 2 ? [...on] : []; };
      const draw = () => {
        const { value: from } = el.from;
        const u = from && from === el.to.value ? usual(from) : null;
        $('[name=mode][value=week] + span', form).textContent = from && from === el.to.value ? "Usual, " + (u ? span(u) : "not free") : "Usual";
        $("#set-hours").hidden = el.mode.value !== "hours";
        const on = daysIn();
        $("#set-days").hidden = !on.length;
        for (const b of $$("[name=days]", form)) b.closest("label").hidden = !on.includes(Number(b.value.slice(1)));
        $("#unset").hidden = !from;
      };
      const pick = (from, to) => {
        el.from.value = from;
        el.to.value = to;
        if (!chosen && from) {
          const x = days.get(from);
          const w = windowOf(from) || ["16:00", "20:00"];
          el.mode.value = x ? (x.off ? "off" : "hours") : "week";
          el.start.innerHTML = startOptions(w[0]);
          el.end.innerHTML = endOptions(w[1], w[0]);
        }
        draw();
      };
      const cal = calendar($("#cal"), {
        range: true, shows,
        state: (day) => { const w = windowOf(day); return { open: true, struck: !w, dot: days.has(day),
          says: (w ? span(w) : "not free") + (days.has(day) ? ", changed for this date" : "") + (booked.has(day) ? ", booked" : "") }; },
        onPick: pick,
      });
      form.addEventListener("change", (e) => {
        if (!["from", "to"].includes(e.target.name)) { if (["mode", "start", "end"].includes(e.target.name)) chosen = true; return draw(); }
        // One date typed is both, until the other is.
        const [a, b] = [el.from, el.to];
        if (e.target === a && a.value && (!b.value || b.value < a.value)) b.value = a.value;
        if (e.target === b && b.value && (!a.value || a.value > b.value)) a.value = b.value;
        if (a.value && b.value && a.checkValidity() && b.checkValidity()) cal.set(a.value, b.value);
        else cal.set("");
        pick(a.value, b.value);
      });
      $("#unset").addEventListener("click", () => { chosen = false; el.mode.value = "week"; cal.set(""); pick("", ""); el.from.focus(); });
      onSubmit(form, async (v) => {
        if (!v.from || !v.to) throw new Error("Choose a date.");
        const on = daysIn();
        const some = v.days.map((d) => Number(d.slice(1))).filter((n) => on.includes(n));
        if (on.length && !some.length) throw new Error("Choose at least one day of the week.");
        await save({ from: v.from, to: v.to, mode: v.mode, start: v.start, end: v.end, ...(on.length ? { days: some.map(String) } : {}) }, v.from);
      });
      for (const b of $$("[data-usual]")) b.addEventListener("click", () => {
        const { from, to, days: on } = changed[b.dataset.usual];
        orToast(save({ from, to, days: on, mode: "week" }, from));
      });
    },
  };
}

// A new member's own steps. Everything after them starts from what is said here.
const WELCOME = [["/welcome", "About you"], ["/welcome/kids", "Kids"], ["/welcome/groups", "Schools and groups"], ["/welcome/parents", "Parents you know"]];

// The kids who babysit and have no page others see yet, each with the page if it was begun.
const toSetUp = () => S.me.kids.filter((k) => k.babysits && mayBabysit(k) && (!k.sitter || k.draft));
const babysitters = (mine) => toSetUp().map((kid) => ({ kid, v: mine.find((s) => s.id === kid.sitter) || null }));
const begun = async () => babysitters(toSetUp().some((k) => k.sitter) ? (await api("family")).sitters : []);
/** Whether a page has all it needs to be published. */
const ready = (v) => !!v && NEEDED.every((k) => v.steps.includes(k));

/** Where a student is set up: at the first step left to do, or once it can be published at its start, or its end. */
const signUpPath = ({ kid, v }, end = false) => "/welcome/student" + (v ? "/" + v.id + "/" + (!ready(v) ? nextStep(v) : STEPS[end ? STEPS.length - 1 : 0].key) : "?kid=" + kid.id);

/** Every step of signing up in one list: the parent's own, then each student, with the steps of the one being set up under them. */
function signUpList(all, at, here = -1, step = 0) {
  const list = WELCOME.map(([to, label], i) => ({ label, to, says: true, done: i < at, on: i === at, off: i > 0 && !S.me.welcomed }));
  all.forEach((s, i) => {
    list.push({ label: s.kid.name, to: signUpPath(s), says: true, done: ready(s.v), off: !S.me.welcomed });
    if (i === here) STEPS.forEach((x, n) => { const done = !!s.v && s.v.steps.includes(x.key); list.push({ under: true, label: n ? x.label : "About " + s.kid.name, to: s.v ? "/welcome/student/" + s.v.id + "/" + x.key : "", says: true, done, on: n === step, off: n > (s.v ? reach(s.v) : 0) }); });
  });
  if (!all.length && S.me.role === "sitter" && !S.me.kids.length) list.push({ label: "Your babysitter", off: true });
  return list;
}

/** One of the parent's own steps, in the frame a student's steps have. */
async function welcomeStep(at, body) {
  let list = signUpList(await begun(), at);
  const says = () => "Step " + (at + 1) + " of " + list.length;
  return { title: WELCOME[at][1], html: '<div class="wizard">' + stepList(list) + body.html + "</div>", bind() {
    $("#step-of").textContent = says();
    // Saying who babysits changes the steps to come.
    body.bind(async () => {
      list = signUpList(await begun(), at);
      if (!$("#step-of")) return;
      $(".wizard-steps").outerHTML = stepList(list);
      $("#step-of").textContent = says();
      showStep();
    });
    showStep();
    $(".wizard").addEventListener("click", async (e) => {
      const b = e.target.closest("[data-to]");
      if (b && await mayLeave()) go(b.dataset.to);
    });
  } };
}

function welcomePage() {
  const acct = accountForm(true);
  // Someone who came by a student's link, or to write a referral, has this one step.
  if (S.me.start) return { title: "About you", html: '<div class="narrow">' + acct.html + "</div>", bind: acct.bind };
  return welcomeStep(0, acct);
}

/** The step after About you: a heading, what it is for, a box, and the button on, which first keeps what is still in a form. beside is a button next to it. */
const afterAbout = (at, title, says, inner, bind, next, label = "Continue", beside = "") => welcomeStep(at, {
  html: '<div class="wizard-body"><p class="sub" id="step-of"></p><h1>' + title + '</h1><p class="block-s">' + says + "</p>" + inner +
    '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions wizard-foot"><button type="button" class="btn" data-to="' + WELCOME[at - 1][0] + '">Back</button>' + beside + '<button type="button" class="btn primary" id="next">' + label + "</button></div></div>",
  bind(changed) {
    const keep = bind(changed);
    $("#next").addEventListener("click", async () => { if (await keep()) next(); });
  },
});

function welcomeKidsPage() {
  return afterAbout(1, "Your kids", "Add all of them, whether or not they babysit. Their schools and grades help you find families you may know. " + KIDS_SAY, '<div id="kids" class="block-s"></div>',
    (changed) => {
      kidsBox($("#kids"), changed);
      return async () => !unsaved() || unsaved().send();
    }, () => go("/welcome/groups"), "Continue", '<button type="button" class="btn" id="add-kid">Add another kid</button>');
}

/**
 * Where someone goes once signed up: what they came for, or else the search, which shows them around the first time.
 * A step of signing up opened while signed out is not what they came for.
 */
function doneJoining() {
  const after = takeAfter();
  planTour();
  go((!after.startsWith("/welcome") && after) || "/sitters", true);
}

// ---- the tour ----

/** The next time the search opens, the tour does. Kept in localStorage, so it waits for one who came for another page. */
function planTour() {
  try { localStorage.setItem("sbs_tour", "1"); } catch { /* private mode */ }
}
function tourPlanned() {
  try {
    const on = !!localStorage.getItem("sbs_tour");
    localStorage.removeItem("sbs_tour");
    return on;
  } catch { return false; }
}
// Each stop is what it points at, a title, and what someone came here for that it takes care of. It never
// says again what the page says. The last ones are in the menu. In the demo an address has /demo in front.
const TOUR = [
  ["#bar", "Find a babysitter", "Search for babysitters and Mother's Helpers in your area who are available when you need them."],
  ['.top-link[href$="/bookings"]', "Bookings", "Keep track of every babysitting date, whether you hired someone or your student is the one babysitting."],
  ['.top-link[href$="/messages"]', "Messages", "Talk with a sitter's parent before you book, and work out the details after. It is always parent to parent."],
  ['#me-list [href$="/family"]', "My students", "Help your kids find babysitting jobs nearby. You decide when they babysit, what they charge and which families to accept."],
  ['#me-list [href$="/parents"]', PARENTS, "Find sitters through families you already know. Add parents from school or invite friends, and you see more about each other's students."],
  ['#me-list [href$="' + SECTIONS.Settings[0][0] + '"]', "Settings", "Save your house info once, such as the bedtime routine and the Wi-Fi password. A sitter's parent gets it when they accept your booking."],
];
/** Shows a new member around, one thing at a time, with the rest of the page dimmed. Escape or Skip ends it. */
function tour() {
  let at = 0;
  const d = document.createElement("dialog");
  d.className = "tour";
  d.setAttribute("aria-labelledby", "tour-title");
  d.innerHTML = '<div class="tour-spot"></div><div class="tour-card"><div aria-live="polite"><p class="sub small" id="tour-at"></p><h2 id="tour-title"></h2><p id="tour-says"></p></div>' +
    '<div class="actions"><button type="button" class="linkish" data-close>Skip</button><button type="button" class="btn" id="tour-back">Back</button><button type="button" class="btn primary" id="tour-next"></button></div></div>';
  document.body.append(d);
  const place = () => {
    const box = $(TOUR[at][0]).getBoundingClientRect();
    const card = $(".tour-card", d);
    const spot = $(".tour-spot", d).style;
    for (const [k, v] of [["left", box.left - 4], ["top", box.top - 4], ["width", box.width + 8], ["height", box.height + 8]]) spot[k] = v + "px";
    const under = box.bottom + 20;
    card.style.top = (under + card.offsetHeight < window.innerHeight ? under : Math.max(12, box.top - card.offsetHeight - 20)) + "px";
    card.style.left = (box.left + card.offsetWidth + 12 <= window.innerWidth ? box.left : Math.max(12, box.right - card.offsetWidth)) + "px";
  };
  const draw = () => {
    const [target, title, says] = TOUR[at];
    const last = at === TOUR.length - 1;
    const menu = target.startsWith("#me-list");
    if (menu !== ($("#me").getAttribute("aria-expanded") === "true")) $("#me").click();
    $("#tour-at").textContent = at + 1 + " of " + TOUR.length;
    $("#tour-title").textContent = title;
    $("#tour-says").textContent = says;
    $("#tour-back").hidden = !at;
    $("[data-close]", d).hidden = last;
    $("#tour-next").textContent = last ? "Done" : "Next";
    place();
  };
  // A press in here is not one outside the menu, which would shut it.
  d.addEventListener("click", (e) => e.stopPropagation());
  $("[data-close]", d).addEventListener("click", () => d.close());
  $("#tour-back").addEventListener("click", () => { at--; draw(); $("#tour-next").focus(); });
  $("#tour-next").addEventListener("click", () => { if (++at < TOUR.length) draw(); else d.close(); });
  window.addEventListener("resize", place);
  d.addEventListener("close", () => { window.removeEventListener("resize", place); d.remove(); shutMenu(); main.focus({ preventScroll: true }); });
  d.showModal();
  draw();
  $("#tour-next").focus();
}

function welcomeGroupsPage() {
  return afterAbout(2, "Where else do families know you?", "This also helps you find families you may know. " + GROUPS_SAY, '<div id="groups" class="block-s"></div>',
    () => { const add = groupsBox($("#groups")); return async () => { try { await add(); return true; } catch (x) { if (!(x instanceof Halt)) showError($(".wizard-body > .error"), x); return false; } }; },
    () => go("/welcome/parents"));
}

/** The last of the parent's own steps. Whoever invited them or already says they know them comes first. */
async function welcomeParentsPage() {
  const [d, now] = await Promise.all([mayKnow(), api("people")]);
  maybe = { people: withSays(d), more: d.more, shown: FEW };
  const more = toSetUp().length > 0;
  return afterAbout(3, "Which parents do you know?", knowText(), '<div id="may" tabindex="-1"></div><section class="block"><h2>Know someone else?</h2>' + inviteForm() + '</section><div id="mine" tabindex="-1" aria-live="polite"></div>',
    () => { bindInvite(() => { $("#invite").reset(); $("#invite [name=name]").focus(); return drawMine(); }); drawMine(now); return async () => {
      // An invitation written and not sent is sent.
      const v = Object.fromEntries(new FormData($("#invite")));
      if (!v.email.trim()) return true;
      try { await sendInvite(v); return true; } catch (x) { if (!(x instanceof Halt)) showError($("#invite .error"), x); return false; }
    }; },
    () => (more ? go("/welcome/student") : doneJoining()), more ? "Continue" : "Finish");
}

// ---- people ----

function loadScript(src, failed = "That could not be loaded.") {
  return new Promise((resolve, reject) => {
    const s = document.createElement("script");
    s.src = src;
    s.onload = resolve;
    s.onerror = () => reject(new Error(failed));
    document.head.append(s);
  });
}

// Who the member knows, who they may know from their kids' grades, and invitations. A new member lands here after their profile.
const knowRow = (p, how = "") => '<li><span><span class="names">' + person(p) + (p.second ? '<span class="sub">, ' + esc(p.second) + "</span>" : "") + "</span>" + (how ? '<span class="sub block-line">' + how + "</span>" : "") + "</span>" + knowButton(p, p.tie) + "</li>";
const peopleList = (title, rows) => (rows.length ? '<section class="block"><h2>' + esc(title) + '</h2><ul class="people">' + rows.join("") + "</ul></section>" : "");
/** What saying one knows a parent does. */
const knowText = () => "Parents you know can see your full name" + (S.me.kids.some((k) => k.babysits) ? " and your students' pages" : "") + ".";

const whyLine = (pic, says) => '<span class="why">' + icon(pic) + esc(says) + "</span>";
const HOW = { invited: "You invited them", invited_by: "Invited you" };
/** Where the member knows a parent from, or may, the closest first: what either said, a grade of the member's own kid, a school, and how many parents both know. */
function whyLines(p) {
  const c = p.why && p.tie.class[0];
  const mine = c ? S.me.kids.filter((k) => k.grade === c.grade && k.school && k.school.id === c.school_id).map((k) => k.name) : [];
  return [p.says && whyLine("known_mark", "Says they know you"), HOW[p.how] && whyLine("envelope", HOW[p.how]),
    p.why && whyLine("schoolhouse", p.why === "class" ? (mine.length ? mine.join(" and ") + "'s grade" : gradeName(p.grade)) + " at " + shortest(p.at) : p.at),
    p.common && whyLine("handshake", plural(p.common, "parent", "parents") + " in common")].filter(Boolean);
}
const whyKnow = (p) => whyLines(p).join("");

// Whether the whole list was asked for. It is asked for once, by its button.
let allParents = false;
/** Parents at the member's kids' schools or known to parents they know, to say which they know. */
async function mayKnow() {
  const d = await api("may_know", allParents ? { all: true } : {});
  allParents = false;
  return d;
}
// Whoever says they know the member comes first.
const withSays = (d) => d.says.map((p) => ({ ...p, says: true })).concat(d.people);
const moreParents = (d) => (d.more ? '<div class="actions block"><button type="button" class="btn" id="more-parents">Show more</button></div>' : "");
const NO_TIE = '<span class="why">No connection to you</span>';
const NOBODY_NEW = "Nobody new at your schools or groups.";
const PARENT_TABS = [["/parents", "You may know"], ["/parents/known", "You know"]];
/** Everyone the page lists: who says they know the member and who the member may know, and who they know. */
async function myParents() {
  const [may, { known }] = await Promise.all([mayKnow(), api("people")]);
  return { may: withSays(may), more: may.more, known };
}
/** Parents the member may know, or knows, with one of them open beside the list. The search is of both, and of any other parent by a whole name. */
async function parentsPage(at, id) {
  // The lists are kept while their parents are opened one after another, and asked for again once one is said to be known.
  const d = (id && S.parents) || await myParents();
  S.parents = d;
  const rows = at === "/parents" ? d.may : d.known;
  if (!id && rows.length && isWide()) return moveTo(at + "/" + rows[0].id);
  // The name, the closest thing the two have in common, and a check to say one knows them. One who waits for that stands out, as a message not read does.
  const row = (p) => '<li class="thread with-know' + (p.says ? " unread" : "") + '"><a href="' + at + "/" + esc(p.id) + '"' + (p.id === id ? ' aria-current="page"' : "") + ">" + initialOf(p.name) + '<span class="thread-text"><span class="names"><span class="thread-title">' + esc(p.name) + "</span>" + (p.second ? ", " + esc(p.second) : "") + "</span>" + (whyLines(p)[0] || (p.tie.known ? "" : NO_TIE)) + "</span></a>" +
    knowButton(p, p.tie).replace('class="btn know"', 'class="btn know tick"') + "</li>";
  const lines = (some) => (some.length ? '<ul class="threads">' + some.map(row).join("") + "</ul>" : "");
  const run = async (text, now) => {
    const near = d.may.concat(d.known).filter((p) => hasWords(p.name + " " + (p.second || ""), text));
    if (!/\S\s+\S/.test(text)) return lines(near) || '<p class="empty">Type a first and last name to search all parents.</p>';
    if (!S.found || S.found.text !== text) {
      now(lines(near) || '<p class="empty">Searching</p>');
      // A name is looked up once it is typed, not at each letter.
      await new Promise((done) => { setTimeout(done, 700); });
      if (!S.find || S.find.text.trim() !== text) return "";
      S.found = { text, people: (await api("find_parent", { name: text })).people };
    }
    return lines(near.concat(S.found.people.filter((p) => !near.some((x) => x.id === p.id)))) || '<p class="empty">Nobody found. <a href="/parents/invitations">Invite them</a></p>';
  };
  return panes(PARENTS, { view: id && await memberPage(id, backTo(at, "parents", "phone-only")), key: at, find: { says: "Search parents", run },
    more: '<a class="find" href="/parents/invitations" aria-label="Invite a parent">' + icon("envelope") + "</a>",
    list: '<nav class="chips" aria-label="' + PARENTS + '">' + PARENT_TABS.map(([href, label]) => '<a class="chip" href="' + href + '"' + (href === at ? ' aria-current="page"' : "") + ">" + label + "</a>").join("") + "</nav>" +
      (lines(rows) || '<p class="empty">' + (at === "/parents" ? NOBODY_NEW : "Nobody yet.") + "</p>") + (at === "/parents" ? moreParents(d) : ""),
    bind() { if ($("#more-parents")) $("#more-parents").addEventListener("click", () => { allParents = true; S.parents = null; go(at, true); }); } });
}

const inviteForm = () => '<form id="invite" class="find-parent block-s" novalidate>' +
  field("Name", '<input type="text" name="name" maxlength="80" autocomplete="off" required>') +
  field("Email", '<input type="email" name="email" autocomplete="off" autocapitalize="none" spellcheck="false" required>') +
  '<button class="btn" type="submit">Send invitation</button><p class="error" role="alert" tabindex="-1" hidden></p></form>';
async function sendInvite(v) {
  if (!v.name.trim()) throw new Error("Enter their name.");
  const r = await api("invite", v);
  toast(r.member ? r.member.name + " is already here. Added to parents you know" : r.again ? "You already invited them" : "Invitation sent");
}
const bindInvite = (done = render) => onSubmit($("#invite"), async (v) => { await sendInvite(v); await done(); });
// Whoever was invited and has not joined. Whoever has is under You know.
const pendingRows = (invited) => invited.filter((i) => !i.account_id).map((i) => "<li><span>" + esc(i.name || i.email) + '<span class="sub block-line">' + (i.name ? esc(i.email) + "<br>" : "") + "Invited " + esc(fmtStamp(i.at)) + '</span></span><span class="mark wait">Pending</span></li>');
/**
 * The two lists of the step: who a new member may know, a few at a time, and
 * under what adds to them whoever they have said they know or invited so far.
 * One parent is in one of them. d is what may_know gave, and shown how many.
 */
let maybe = { people: [], more: false, shown: 0 };
const FEW = 6;
async function drawMine(now = null) {
  const { known, invited } = now || await api("people");
  const [may, mine] = [$("#may"), $("#mine")];
  if (!mine) return;
  const left = maybe.people.filter((p) => !known.some((k) => k.id === p.id));
  // Whoever moves to the other list takes their button along, so the next one in its place is gone to.
  const from = [may, mine].find((x) => x.contains(document.activeElement));
  const at = from ? $$("button", from).indexOf(document.activeElement) : -1;
  may.innerHTML = left.length ? '<ul class="people block-s">' + left.slice(0, maybe.shown).map((p) => knowRow(p, whyKnow(p))).join("") + "</ul>" + (left.length > maybe.shown || maybe.more ? '<p class="block-s"><button type="button" class="linkish" id="see-more">See more</button></p>' : "")
    : known.length ? "" : '<p class="empty">' + NOBODY_NEW + "</p>";
  mine.innerHTML = peopleList("Added so far", known.map((p) => knowRow(p, whyKnow(p))).concat(pendingRows(invited)));
  if (from) ($$("button", from)[at] || from).focus({ preventScroll: true });
  if ($("#see-more")) $("#see-more").addEventListener("click", () => orToast((async () => {
    maybe.shown += FEW * 2;
    // The rest are asked for once those at hand are all shown.
    if (maybe.more && left.length <= maybe.shown) Object.assign(maybe, { people: withSays(await api("may_know", { all: true })), more: false });
    await drawMine();
  })()));
}

async function invitationsPage() {
  const d = await api("people", { only: "invited" });
  return {
    title: "Invitations",
    html: '<div class="head"><div class="who">' + backTo("/parents", "parents") + "<h1>Invitations</h1></div></div>" +
      '<div class="split"><section><h2>Invite a parent</h2><p class="sub">' + plural(d.left, "invitation", "invitations") + ' left today</p>' + inviteForm() + "</section>" +
      '<div class="lists">' + peopleList("Pending", pendingRows(d.invited)) + "</div></div>",
    bind: () => bindInvite(),
  };
}

// What each kind of activity with a parent is called on their page, with its picture.
const DID = { says: ["known_mark", "Says they know you"], said: ["known_mark", "You said you know them"], invited: ["envelope", "You invited them"], invited_by: ["envelope", "Invited you"], here: ["people", "Joined from your invitation"],
  joined: ["people", "Joined from the link of"], referral: ["messages", "Wrote a referral for"], referred: ["messages", "You wrote a referral for"], ask: ["messages", "Asked you for a referral for"], asked: ["messages", "You asked for a referral for"] };
/** One line of it. A booking looks as it does on Bookings, and one about a student leads to their page, with the member's own referral open to change. */
function didRow(x, m) {
  const b = x.booking;
  const [pic, says] = DID[x.kind] || [];
  const to = b ? "/bookings/" + b.id : x.sitter ? "/sitters/" + x.sitter.id + (x.kind === "referred" ? "/refer" : "") : "";
  const inner = (b ? bookingFace({ ...b, other: m }) : '<span class="ava all">' + icon(pic) + "</span>") + "<span><strong>" + esc(b ? capital(b.sitter) : says + (x.sitter ? " " + x.sitter.name : "")) + "</strong><span>" + (b ? whenOf(b) + wordOf(b) : esc(fmtSent(x.at))) + "</span></span>";
  return "<li>" + (to ? '<a class="hire" href="' + esc(to) + '">' + inner + "</a>" : '<span class="hire">' + inner + "</span>") + "</li>";
}

/** A parent's page. back is the way back a notification about them has on a phone. */
async function memberPage(id, back = "") {
  const { member: m } = await api("member", { id });
  const FEW = 5;
  const facts = (m.me || m.known || !tieLines(m.tie, "").length ? "" : "<dt>Connection</dt><dd>" + tieLines(m.tie, "").map(esc).join("<br>") + "</dd>") +
    (m.schools.length ? "<dt>Schools</dt><dd>" + m.schools.map((x) => esc(x.name)).join("<br>") + "</dd>" : "");
  return {
    title: m.name,
    html: '<div class="member"><div class="pane-top">' + back + initialOf(m.name) + "<div><h1>" + esc(m.name) + '</h1><p class="sub">Joined ' + esc(fmtMonth(m.since)) + (m.newcomer && !m.me ? DOT + '<span class="word sent">New here</span>' : "") + "</p></div></div>" +
      (m.me ? '<div class="actions tools"><a class="btn" href="/account">Edit your profile</a></div>' : m.blocked ? "" : '<div class="actions tools">' + (m.joined ? "" : knowButton(m, m.tie)) + '<button type="button" class="btn tool" id="msg">' + icon("messages") + 'Message<span class="sr"> ' + esc(first(m.name)) + "</span></button></div>") +
      (m.joined ? '<div class="note guest"><p>' + esc(first(m.name)) + " joined from " + esc(m.joined) + "'s link. Do you know them?</p>" + confirmButtons(m) + "</div>" : "") +
      (facts ? '<dl class="facts">' + facts + "</dl>" : "") +
      (m.activity.length ? '<h2 class="block">Activity</h2><ul class="people block-s" id="did">' + m.activity.slice(0, FEW).map((x) => didRow(x, m)).join("") + "</ul>" + (m.activity.length > FEW ? '<div class="actions block-s"><button type="button" class="btn" id="all-did">Show all</button></div>' : "") : "") +
      (m.sitters.length ? '<h2 class="block">' + (m.sitters.length > 1 ? "Babysitters" : "Babysitter") + '</h2><ul class="people block-s">' + m.sitters.map((s) => '<li><a class="hire" href="/sitters/' + esc(s.id) + '">' + avatar(s, "tiny") + "<span><strong>" + esc(calledAs(s)) + "</strong><span>" +
        esc([s.limited ? "" : gradeOf(s), LEVEL[s.level]].filter(Boolean).join(DOT)) + "</span></span></a>" + (s.rate == null ? "" : "<span>$" + esc(s.rate) + "/hr</span>") + "</li>").join("") + "</ul>" : "") +
      (m.me && familyRecs(m.referrals, true) ? '<section class="block">' + familyRecs(m.referrals, true) + "</section>" : m.me ? '<p class="block sub">No referrals yet.</p>' : "") +
      (m.me ? "" : '<div class="member-foot">' + reportButton({ account_id: m.id }) + blockButton(m, m.blocked) + "</div>") + "</div>",
    bind() {
      const msg = $("#msg");
      if (msg) msg.addEventListener("click", () => messageDialog({ account_id: m.id }, m));
      const all = $("#all-did");
      if (all) all.addEventListener("click", () => { $("#did").insertAdjacentHTML("beforeend", m.activity.slice(FEW).map((x) => didRow(x, m)).join("")); all.parentElement.remove(); $("#did li:nth-child(" + (FEW + 1) + ") .hire").focus(); });
      for (const b of $$("[data-drop-rec]")) b.addEventListener("click", async () => {
        if (!(await confirmFirst("Remove this referral?", "They will not be able to write another for your family. Sitters' parents you ask will see that a referral was removed, not whose.", "Remove"))) return;
        await orToast(api("drop_family_referral", { id: b.dataset.dropRec }));
        render();
      });
      bindConfirm([m]);
      bindBlock(main);
      bindReport(main);
    },
  };
}

// ---- admin ----

const DATATABLES = "/vendor/datatables-3.1.8.min.js";
/**
 * A table for the admin, searched, sorted and paged by DataTables. A row is
 * { cells, does, is }: a cell is HTML, or [HTML, what to sort by], does is
 * its buttons, and is holds what the filters go by. A filter is
 * [key, label, [value, name] pairs], left out when there is nothing to choose
 * between. What was searched, sorted and filtered is kept while the page is
 * drawn again after a button.
 */
const adminTables = {};
const adminKept = {};
function adminTable(key, heads, rows, { order, none, filters, top = "" }) {
  adminTables[key] = { rows, order, none };
  const kept = (adminKept[key] || {}).filters || {};
  return '<div class="admin-table' + (key === "waiting" ? " waiting" : "") + '" data-table="' + key + '"><div class="table-filters">' + filters.filter(([, , pairs]) => pairs.length > 1).map(([k, label, pairs]) =>
    '<label class="field"><span>' + label + '</span><select data-filter="' + k + '"><option value="">All</option>' + options(pairs, kept[k]) + "</select></label>").join("") + top + "</div>" +
    "<table><thead><tr>" + heads.map((h) => '<th scope="col">' + h + "</th>").join("") + '<th scope="col"><span class="sr">Actions</span></th></tr></thead><tbody>' +
    rows.map((x) => "<tr>" + x.cells.map((c, i) => { const [html, by] = [].concat(c); const tag = i ? "td" : 'th scope="row"';
      return "<" + tag + ' class="names"' + (by === undefined ? "" : ' data-order="' + esc(by) + '"') + ">" + html + "</" + (i ? "td" : "th") + ">"; }).join("") + '<td><div class="actions">' + x.does + "</div></td></tr>").join("") + "</tbody></table></div>";
}
function bindAdminTables() {
  if (!window.DataTable) return;
  window.DataTable.ext.errMode = "throw";
  for (const box of $$(".admin-table")) {
    const { rows, order, none } = adminTables[box.dataset.table];
    adminKept[box.dataset.table] ||= { search: "", order, page: 0, filters: {} };
    const kept = adminKept[box.dataset.table];
    const last = $$("th", $("thead", box)).length - 1;
    const table = new window.DataTable($("table", box), {
      autoWidth: false, pageLength: 25, order: kept.order, search: { search: kept.search }, displayStart: kept.page * 25,
      columnDefs: [{ targets: last, orderable: false, searchable: false }],
      layout: { topStart: "search", topEnd: () => $(".table-filters", box), bottomStart: "info", bottomEnd: { paging: { type: "simple_numbers" } } },
      language: { search: "Search", info: "_START_ to _END_ of _TOTAL_", infoEmpty: "", infoFiltered: "", emptyTable: none, zeroRecords: "Nothing matches.",
        paginate: { previous: "Previous", next: "Next" } },
    });
    for (const f of $$("[data-filter]", box)) {
      const k = f.dataset.filter;
      const apply = () => table.search.fixed(k, f.value ? (_text, _data, i) => [].concat(rows[i].is[k]).includes(f.value) : null);
      apply();
      f.addEventListener("change", () => { kept.filters[k] = f.value; apply(); table.draw(); });
    }
    // Which rows are left by the search and the filters, on every page of the table.
    adminTables[box.dataset.table].shown = () => table.rows({ search: "applied" }).indexes().toArray();
    const pages = () => { $(".dt-paging", box).hidden = table.page.info().pages < 2; };
    table.on("draw", () => { pages(); kept.search = table.search(); kept.order = table.order(); kept.page = table.page(); });
    table.draw(false);
  }
}

// One tab to an address, such as /admin/schools, so an email opens the right one and a reload stays there.
// The pages of Admin under the face. The waitlist, Bookings, Messages and Reports are pictures beside it.
const ADMIN_MENU = [["/admin", "Overview"], ["/admin/parents", "Parents"], ["/admin/sitters", "Sitters"], ["/admin/schools", "Schools"]];
const inAdmin = (path) => path === "/admin" || path.startsWith("/admin/");
/** Asks as an admin, and keeps how much waits for one, which the links show. */
async function asAdmin(action, body) {
  const d = await api(action, body);
  if (d.waiting) { S.waiting = d.waiting; drawNav(); }
  return d;
}
const adminHead = (title) => '<div class="head"><h1>' + title + "</h1></div>";
/** Keeps a name that is a link whole on its line, or nothing when there is none. */
const names = (html) => (html ? '<span class="names">' + html + "</span>" : "");
/** Says so when a list in Admin stops at the newest it can hold. */
const cutAt = (rows, most) => (rows.length < most ? "" : '<p class="pane-note sub small">Only the newest ' + most.toLocaleString("en-US") + " are listed.</p>");
/** A list in Admin that may be long. It is kept while its lines are opened one after another, and asked for again once an admin changes something. */
async function adminList(action, id) {
  if (!id || !S.kept || S.kept.action !== action) S.kept = { action, d: await asAdmin(action) };
  return S.kept.d;
}
/** A parent's name, leading to their page in Admin. */
const parentLink = (p) => (p && p.id ? '<a href="/admin/parents/' + esc(p.id) + '">' + esc(p.name || "No name yet") + "</a>" : "");
const adminButton = (label, name, data) => '<button type="button" class="btn" ' + data + ">" + label + (name ? '<span class="sr"> ' + esc(name) + "</span>" : "") + "</button>";
const adminWhen = (at) => [at ? esc(fmtStamp(at)) : "", at || ""];
/** How a booking stands, as the class of its color and a word. */
const adminState = (b) => (b.status === "accepted" ? ["accepted", b.over ? "Completed" : "Accepted"] : b.status === "sent" ? ["sent", b.over ? "Not answered" : "Waiting"] : ["", STATUS[b.status]]);
function adminWord(b) {
  const [cls, says] = adminState(b);
  return DOT + '<span class="word ' + cls + '">' + says + "</span>";
}
const openWord = (open) => DOT + '<span class="word' + (open ? " sent" : "") + '">' + (open ? "Open" : "Closed") + "</span>";
const SITTER_STATE = { shown: "Shown", draft: "Not finished", hidden: "Hidden", paused: "Paused", graduated: "Past 12th grade" };
const hideData = (s) => 'data-hide="' + esc(s.id) + '" data-on="' + (s.hidden ? "" : "1") + '"';
const hideSays = (s) => (s.hidden ? "Show page" : "Hide page");
/** A student's name, leading to their page in Admin. */
const sitterLink = (id, name) => (id ? '<a href="/admin/sitters/' + esc(id) + '">' + esc(name) + "</a>" : esc(name));
/**
 * What a list in Admin is narrowed to, kept in its address as /admin/parents?school=ID. kinds is each thing to narrow
 * by: its key, what it is called, and what it may be. Gives the button for the top of the list, a line that says
 * what the list is narrowed to, and fits(of), which says whether one of the list is in.
 */
function narrowed(base, kinds) {
  const asked = new URLSearchParams(location.search);
  const on = kinds.filter(([k, , pairs]) => pairs.some(([v]) => v === asked.get(k)));
  const is = Object.fromEntries(on.map(([k]) => [k, asked.get(k)]));
  const query = (v) => { const q = new URLSearchParams(Object.entries(v).filter(([, x]) => x)).toString(); return q ? "?" + q : ""; };
  return {
    is, qs: query(is),
    button: '<button type="button" class="find' + (on.length ? " on" : "") + '" id="narrow" aria-label="Filters' + (on.length ? ", " + on.length + " on" : "") + '">' + icon("filters") + "</button>",
    says: on.length ? '<p class="pane-note sub small">' + on.map(([k, , pairs]) => esc(pairs.find(([v]) => v === is[k])[1])).join(DOT) + DOT + '<a href="' + base + '">Clear</a></p>' : "",
    bind() {
      $("#narrow").addEventListener("click", () => dialog({
        title: "Filters",
        body: kinds.map(([k, label, pairs]) => field(label, '<select name="' + k + '"><option value="">Any</option>' + options(pairs, is[k]) + "</select>")).join(""),
        submit: "Show",
        work: async (v) => { go(base + query(v)); },
      }));
    },
  };
}
/** Takes a student's page down, or puts it back, saying first what that does. */
function bindHide() {
  for (const b of $$("[data-hide]")) b.addEventListener("click", async () => {
    if (b.dataset.on && !(await confirmFirst("Hide this page?", "Other parents cannot find it, open it or ask to book until you show it again. Bookings already made stay. Their parent sees that it is hidden, and gets no email.", "Hide page"))) return;
    try { await api("admin_set_sitter", { id: b.dataset.hide, hidden: !!b.dataset.on }); toast(b.dataset.on ? "Hidden" : "Shown"); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
    render();
  });
}
/** A page of Admin that is one table. */
async function tablePage(title, table, bind = () => {}) {
  if (!window.DataTable) await loadScript(DATATABLES, "The tables could not be loaded.").catch((x) => toast(x.message));
  return { title, html: adminHead(title) + table, bind() { bind(); bindAdminTables(); } };
}

// What the chart draws, and the line each has: how many there are in all at the end of each day or week.
const GROWTH = [["parents", "Parents", "line-1"], ["sitters", "Students", "line-2"], ["done", "Bookings", "line-3"]];
/** A range of dates as lines, a point for each day or week of it. The picture itself has no words: the numbers are beside it, and those of a day are shown over it as it is pointed at. */
function growthChart(points, totals, to) {
  const old = [...points].reverse();
  // What there was at the end of a day is what there is at the end of the range less what came after.
  const lines = GROWTH.map(([k]) => { let n = totals[k]; const back = points.map((w) => { const was = n; n -= w[k]; return was; }); return [n].concat(back.reverse()); });
  const top = Math.max(4, ...lines.flat());
  const [W, H] = [600, 200];
  const at = (v, i) => ((i * W) / old.length).toFixed(1) + "," + (H - (v * H) / top).toFixed(1);
  const says = GROWTH.map(([, label], i) => label + " went from " + lines[i][0] + " to " + lines[i][lines[i].length - 1]).join(", ");
  // Each point is the end of a day: the one before the range, the last of each week, or each day itself.
  const days = [addDays(old[0].day, -1)].concat(old.slice(1).map((w) => addDays(w.day, -1)), [to]);
  return '<div class="chart" id="chart" tabindex="0" role="group" aria-label="Growth by date. The arrow keys move through it." data-days="' + esc(JSON.stringify(days.map((d, i) => [fmtDay(d)].concat(lines.map((l) => l[i]))))) + '">' +
    '<span class="chart-top">' + top + '</span><div class="chart-in"><svg viewBox="0 -4 ' + W + " " + (H + 8) + '" preserveAspectRatio="none" role="img" aria-label="' + esc(says) + '">' +
    [0, 0.5, 1].map((f) => '<path class="grid" d="M0 ' + H * f + "H" + W + '"/>').join("") +
    lines.map((l, i) => '<polyline class="' + GROWTH[i][2] + '" points="' + l.map(at).join(" ") + '"/>').join("") + '</svg><span class="chart-at" hidden></span><div class="chart-tip" role="status" hidden></div></div>' +
    '<p class="chart-days sub small"><span>' + esc(fmtDay(old[0].day)) + "</span><span>" + esc(fmtDay(to)) + "</span></p></div>";
}
/** Shows the date under the pointer and what there was of each line on it. A finger does the same, and so do the arrow keys. */
function bindChart() {
  const box = $("#chart");
  const [inner, mark, tip] = [".chart-in", ".chart-at", ".chart-tip"].map((x) => $(x, box));
  const days = JSON.parse(box.dataset.days);
  let on = -1;
  const show = (i) => {
    on = Math.max(0, Math.min(days.length - 1, i));
    const [day, ...n] = days[on];
    const x = on / (days.length - 1);
    tip.innerHTML = "<strong>" + esc(day) + "</strong>" + GROWTH.map(([, label, key], k) => '<span><span class="key ' + key + '"></span>' + label + "<b>" + esc(n[k].toLocaleString("en-US")) + "</b></span>").join("");
    mark.hidden = tip.hidden = false;
    mark.style.left = x * 100 + "%";
    // The numbers stay inside the chart: to the right of the line, or to its left past the middle.
    tip.style.left = x < 0.5 ? "calc(" + x * 100 + "% + 12px)" : "auto";
    tip.style.right = x < 0.5 ? "auto" : "calc(" + (1 - x) * 100 + "% + 12px)";
  };
  const hide = () => { on = -1; mark.hidden = tip.hidden = true; };
  inner.addEventListener("pointermove", (e) => { const r = inner.getBoundingClientRect(); show(Math.round(((e.clientX - r.left) / r.width) * (days.length - 1))); });
  inner.addEventListener("pointerdown", (e) => { const r = inner.getBoundingClientRect(); show(Math.round(((e.clientX - r.left) / r.width) * (days.length - 1))); });
  inner.addEventListener("pointerleave", (e) => { if (e.pointerType === "mouse") hide(); });
  box.addEventListener("blur", hide);
  box.addEventListener("keydown", (e) => {
    const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
    if (e.key === "Escape") return hide();
    if (!step) return;
    e.preventDefault();
    show(on < 0 ? days.length - 1 : on + step);
  });
}
// The dates Overview can be for, as how many days back they go, each with what a phone calls it. A phone offers only those with a short name.
const RANGES = [["30", "30 days", "30d"], ["60", "60 days"], ["90", "90 days", "90d"], ["365", "12 months"]];
/** How the site is doing over a range of dates: what there is of everything at its end, how it grew, and who has the most. */
async function adminHomePage() {
  const now = S.range || { is: "90" };
  const [from, to] = now.is === "own" ? [now.from, now.to] : [addDays(today(), 1 - Number(now.is)), today()];
  // The days are days here, where the admin is, so the browser says which time zone that is.
  const d = await asAdmin("admin_home", { from, to, zone: Intl.DateTimeFormat().resolvedOptions().timeZone });
  const t = d.totals;
  const came = (k) => d.points.reduce((n, w) => n + w[k], 0);
  // A number is as large as its box has room for.
  const stat = ([k, label, key]) => { const [n, more] = [t[k].toLocaleString("en-US"), "+" + came(k).toLocaleString("en-US")]; return "<div><dt>" + (key ? '<span class="key ' + key + '"></span>' : "") + label + '</dt><dd class="' + (n.length + more.length > 8 ? "long" : "") + '">' + esc(n) + ' <span class="sub">' + esc(more) + "</span></dd></div>"; };
  // The most of each, as a small table. The first of a row is what it is, and the rest are numbers.
  const top = (title, heads, rows) => (rows.length ? "<section><h2>" + title + '</h2><table class="tops block-s"><thead><tr>' + heads.map((h) => '<th scope="col">' + h + "</th>").join("") + "</tr></thead><tbody>" +
    rows.map(([name, ...n]) => '<tr><th scope="row">' + name + "</th>" + n.map((x) => "<td>" + esc(x) + "</td>").join("") + "</tr>").join("") + "</tbody></table></section>" : "");
  const pressed = (is) => ' aria-pressed="' + (now.is === is ? "true" : "false") + '"';
  const early = addDays(today(), -730);
  return {
    title: "Admin",
    html: '<div class="head"><h1>Overview</h1><div class="ranges" id="ranges"><div class="range-set" role="group" aria-label="Dates">' +
      RANGES.map(([is, full, short]) => '<button type="button" class="range' + (short ? "" : " in-full") + '" data-range="' + is + '"' + pressed(is) + ">" + (short ? '<span class="in-full">' + full + '</span><span class="in-short">' + short + "</span>" : full) + "</button>").join("") +
      // Dates of one's own are what their button says once they are chosen.
      '<button type="button" class="range" id="range-own" aria-expanded="false" aria-controls="pop-range"' + pressed("own") + ">" + (now.is === "own" ? esc(fmtDay(d.from) + " to " + fmtDay(d.to)) : "Select dates") + "</button></div>" +
      '<form class="pop pop-range" id="pop-range" aria-label="Dates of your own" novalidate hidden>' +
      field("Start", '<input type="date" name="from" required min="' + early + '" max="' + today() + '" value="' + esc(d.from) + '">') +
      field("End", '<input type="date" name="to" required min="' + early + '" max="' + today() + '" value="' + esc(d.to) + '">') +
      '<div id="range-cal" class="block-s"></div><p class="error" role="alert" tabindex="-1" hidden></p>' +
      '<div class="actions"><button type="button" class="btn" id="range-no">Cancel</button><button type="submit" class="btn primary">Apply</button></div></form></div></div>' +
      '<dl class="stats">' + GROWTH.concat([["canceled", "Cancellations"]]).map(stat).join("") + "</dl>" +
      '<section class="block"><h2>Growth</h2>' + growthChart(d.points, t, d.to) + "</section>" +
      '<div class="split block">' + top("Top schools and groups", ["Name", "Families", "Students"], d.schools.map((x) => ['<span class="names"><a href="/admin/parents?school=' + esc(x.id) + '">' + esc(x.name) + "</a></span>", x.families, x.sitters])) +
      top("Top parents", ["Name", "Hired", "Their students hired"], d.parents.map((x) => [names(parentLink(x)), x.hired, x.sat])) + "</div>",
    bind() {
      bindChart();
      const [box, pop, own] = [$("#ranges"), $("#pop-range"), $("#range-own")];
      for (const b of $$("[data-range]", box)) b.addEventListener("click", () => { S.range = { is: b.dataset.range }; render(); });
      // Select dates opens a start, an end and a calendar under it. Nothing changes until Apply.
      const ok = (v) => v.from && v.to && v.from <= v.to && v.to <= today() && v.from >= early;
      const cal = calendar($("#range-cal"), { picked: d.from, range: true, from: early, months: 1, state: (day) => ({ open: day >= early && day <= today() }),
        onPick: (a, b) => { pop.elements.from.value = a; pop.elements.to.value = b; } });
      // One button is the chosen one: Select dates while it is open, and what the page shows once it is shut again.
      const choose = (b) => { for (const x of $$(".range", box)) x.setAttribute("aria-pressed", x === b ? "true" : "false"); };
      const shut = (refocus) => { pop.hidden = true; own.setAttribute("aria-expanded", "false"); choose(now.is === "own" ? own : $('[data-range="' + now.is + '"]', box)); if (refocus) own.focus(); };
      own.addEventListener("click", () => {
        if (!pop.hidden) return shut();
        pop.elements.from.value = d.from;
        pop.elements.to.value = d.to;
        cal.set(d.from, d.to);
        pop.hidden = false;
        own.setAttribute("aria-expanded", "true");
        choose(own);
        pop.elements.from.focus();
      });
      // A date typed in is shown on the calendar once the two make a range.
      for (const x of [pop.elements.from, pop.elements.to]) x.addEventListener("change", () => { const v = Object.fromEntries(new FormData(pop)); if (ok(v)) cal.set(v.from, v.to); });
      $("#range-no").addEventListener("click", () => shut(true));
      box.addEventListener("keydown", (e) => { if (e.key === "Escape" && !pop.hidden) { e.preventDefault(); shut(true); } });
      box.addEventListener("focusout", (e) => { if (!pop.hidden && e.relatedTarget && !box.contains(e.relatedTarget)) shut(); });
      onSubmit(pop, async (v) => {
        if (!v.from || !v.to) throw new Error("Choose both dates.");
        if (v.from > v.to) throw new Error("The end has to be on or after the start.");
        if (!ok(v)) throw new Error("Choose dates in the last two years.");
        S.range = { is: "own", from: v.from, to: v.to };
        render();
      });
    },
  };
}

// What a report was sent from, by the address of the page.
const SENT_FROM = [[/^\/sitters\//, "A student's page"], [/^\/bookings\//, "A booking"], [/^\/messages/, "Messages"], [/^\/(?:members|parents|notifications)/, "A parent's page"]];
/** Reports, the open ones first, with one of them open beside the list. */
async function adminReportsPage(id, withId) {
  const view = id && await adminReportView(id, withId);
  const { reports } = await asAdmin("admin_reports");
  if (!id && reports.length && isWide()) return moveTo("/admin/reports/" + reports[0].id);
  const row = (x) => paneRow({ href: "/admin/reports/" + x.id, on: x.id === id, unread: x.open && "open", at: x.at, face: '<span class="ava small all">' + icon("flag") + "</span>",
    text: '<span class="thread-title">' + esc(x.about || "A parent") + '</span><span class="two-lines">' + esc(x.reason) + "</span>" + (x.open ? "" : '<span class="word">Closed</span>') });
  const lines = (some) => (some.length ? '<ul class="threads">' + some.map(row).join("") + "</ul>" : "");
  return panes("Reports", { view, key: "/admin/reports", find: { says: "Search reports", run: (text) => lines(reports.filter((x) => hasWords([x.about, x.from, x.reason].join(" "), text))) }, list: cutAt(reports, 500) + lines(reports), empty: "No reports." });
}
/** A report has a tab for what it says and one for the site's conversation with each of its two parents. withId is the parent whose tab is open. */
async function adminReportView(id, withId) {
  const { report: x } = await asAdmin("admin_report", { id, with: withId });
  const b = x.booking;
  const about = x.sitter ? x.sitter.first_name : x.account ? x.account.name : b ? b.sitter : "A parent";
  const from = (SENT_FROM.find(([re]) => re.test(x.sent_from)) || [])[1];
  const p = x.parties.find((y) => y.person.id === withId);
  if (withId && !p) return notFound();
  const at = "/admin/reports/" + id;
  const tab = (href, label, unread) => '<a href="' + href + '"' + (href === at + (p ? "/" + withId : "") ? ' aria-current="page"' : "") + ">" + esc(label) + (unread ? '<span class="mark wait">New</span>' : "") + "</a>";
  return {
    id, title: "Report about " + about,
    html: '<div class="pane-top">' + backTo("/admin/reports", "reports", "phone-only") + '<span class="ava small all">' + icon("flag") + "</span><div><h1>" + esc(about) + '</h1><p class="sub">' + esc(fmtStamp(x.at)) + openWord(x.open) + "</p></div></div>" +
      '<div class="actions tools">' + (x.open ? tool("check", "Close report", 'id="close-report"') : tool("back", "Open again", 'id="reopen-report"')) + "</div>" +
      (x.parties.length ? '<nav class="tabs" aria-label="Report">' + tab(at, "Report") + x.parties.map((y) => tab(at + "/" + y.person.id, y.person.name, y.unread)).join("") + "</nav>" : "") +
      (p ? '<section class="party"><p class="sub">' + names(parentLink(p.person)) + DOT + esc(p.as === "reporter" ? "Reported it" : x.sitter ? capital(x.sitter.first_name) + "'s parent" : "Who it is about") + "</p>" +
        '<div class="talk block-s" id="talk" tabindex="0" role="region" aria-label="Messages with ' + esc(p.person.name) + '">' + saidAll(p.messages, p.person.name) + "</div>" +
        (p.open ? sayForm() + (p.as === "about" ? '<p class="sub small block-s">Leave out who reported it.</p>' : "") : '<p class="sub block-s">This account is suspended.</p>') + "</section>"
        : '<div class="pair"><section class="boxed"><h2>Report</h2><p class="prose block-s">' + esc(x.reason) + '</p><dl class="facts">' +
        fact("From", names(parentLink(x.reporter))) + fact("About", x.sitter ? names(sitterLink(x.sitter.id, x.sitter.first_name)) : names(parentLink(x.account))) +
        (x.sitter ? fact("Parent", names(parentLink(x.sitter.parent))) : "") +
        fact("Booking", b ? '<span class="names"><a href="/admin/bookings/' + esc(x.request_id) + '">' + esc(b.sitter) + " for " + esc(b.hirer.name) + "</a></span><br>" + esc(fmtSpan(b)) : "") +
        fact("Sent from", from) + fact("Closed", x.closed_at ? esc(fmtStamp(x.closed_at)) : "") + fact("What was done", esc(x.note)) + "</dl></section></div>"),
    bind() {
      if (p) { const box = $("#talk"); box.scrollTop = box.scrollHeight; bindSay((body) => api("admin_message", { id: withId, body })); }
      if ($("#close-report")) $("#close-report").addEventListener("click", () => dialog({
        title: "Close this report",
        body: field("What was done", '<textarea name="note" maxlength="1000"></textarea>', "Kept with the report. Nobody is told."),
        submit: "Close report",
        work: async (v) => { await api("admin_close_report", { id, note: v.note }); toast("Closed"); render(); },
      }));
      if ($("#reopen-report")) $("#reopen-report").addEventListener("click", () => orToast(api("admin_close_report", { id, reopen: true }).then(() => render())));
    },
  };
}

/** Writes to any active parent, found by a name or an email as it is typed. */
function newMessageDialog() {
  let chosen = null;
  // Two parents of one name are told apart by their email.
  const find = async (text) => { const { people } = await api("admin_find", { text }); return people.map((p) => ({ id: p.id, names: [p.name, p.second].map((x) => x.toLowerCase()), text: people.filter((o) => o.name === p.name).length > 1 ? p.name + ", " + p.email : p.name + (p.second ? " and " + p.second : "") })); };
  const d = dialog({
    title: "New message",
    body: field("To", '<input type="text" name="to" autocomplete="off" required maxlength="120">') +
      field("Message", '<textarea name="body" maxlength="2000" required></textarea>', "It comes from " + SITE + ", not from you."),
    submit: "Send",
    work: async (v) => {
      const some = chosen && chosen.text === v.to ? [chosen] : v.to ? await find(v.to) : [];
      // A whole name is that parent, though it begins another's.
      const whole = some.filter((p) => p.names.includes(v.to.toLowerCase()) || p.text.toLowerCase() === v.to.toLowerCase());
      if (whole.length === 1) some.splice(0, some.length, ...whole);
      if (some.length !== 1) throw new Error(some.length ? "More than one parent matches. Choose one from the list." : "Choose a parent from the list.");
      await api("admin_message", { id: some[0].id, body: v.body });
      go("/admin/messages/" + some[0].id);
    },
  });
  typeahead($("[name=to]", d), { label: "Parents", words: ["parent", "parents"], min: 1, wait: 150, find: async (text) => ({ list: await find(text).catch(() => []) }), taken: (one) => { chosen = one; $("textarea", d).focus(); } });
}
/** The conversations the site has with parents, with one of them open beside the list. */
async function adminMessagesPage(id) {
  const view = id && await adminTalkView(id);
  const { talks } = await asAdmin("admin_talks");
  if (!id && talks.length && isWide()) return moveTo("/admin/messages/" + talks[0].person.id);
  const row = (x) => paneRow({ href: "/admin/messages/" + x.person.id, on: x.person.id === id, unread: x.unread, at: x.at, face: initialOf(x.person.name),
    text: '<span class="thread-title">' + esc(x.person.name) + '</span><span class="thread-preview">' + (x.mine ? "You: " : "") + esc(x.preview) + "</span>" });
  const lines = (some) => (some.length ? '<ul class="threads">' + some.map(row).join("") + "</ul>" : "");
  return panes("Messages", { view, key: "/admin/messages", more: '<button type="button" class="find" id="new-message" aria-label="New message">' + icon("pencil") + "</button>",
    find: { says: "Search messages", run: (text) => lines(talks.filter((x) => hasWords(x.person.name + " " + x.preview, text))) }, list: lines(talks), empty: "No messages yet.",
    bind() { $("#new-message").addEventListener("click", newMessageDialog); } });
}

/** Every parent, the newest first, with one of them open beside the list. */
async function adminParentsPage(id) {
  const { people, schools } = await adminList("admin_people", id);
  const by = narrowed("/admin/parents", [["school", "School or group", schools.map((x) => [x.id, x.name])], ["account", "Account", [["active", "Active"], ["suspended", "Suspended"]]], ["students", "Students", [["some", "Has a student page"], ["none", "No student page"]]]]);
  const some = people.filter((p) => (!by.is.school || p.schools.includes(by.is.school)) && (!by.is.account || p.status === by.is.account) && (!by.is.students || (p.sitters > 0) === (by.is.students === "some")));
  if (!id && some.length && isWide()) return moveTo("/admin/parents/" + some[0].id + by.qs);
  const view = id && await adminParentView(id, by.qs);
  const row = (p) => paneRow({ href: "/admin/parents/" + p.id + by.qs, on: p.id === id, face: initialOf(p.name || p.email),
    text: '<span class="thread-title">' + esc(p.name || "No name yet") + '</span><span class="thread-preview">' + esc(p.email) + "</span>" + (p.status === "suspended" ? '<span class="word">Suspended</span>' : "") });
  const lines = (rows) => (rows.length ? '<ul class="threads">' + rows.map(row).join("") + "</ul>" : "");
  return panes("Parents", { view, key: "/admin/parents", more: by.button, find: { says: "Search parents", run: (text) => lines(some.filter((p) => hasWords([p.name, p.email, p.second && p.second.name, p.second && p.second.email].join(" "), text))) },
    list: cutAt(people, 2000) + by.says + (lines(some) || '<p class="empty">No parents match.</p>'), empty: "Nobody yet.", bind: by.bind });
}
// A student in a line: grade, kind, price, and how the page stands if it is not shown.
const sitterFacts = (s) => [s.grade > 12 ? "" : gradeOf(s), LEVEL[s.level], s.rate == null ? "" : "$" + s.rate + "/hr", s.state === "shown" ? "" : SITTER_STATE[s.state]].filter(Boolean).join(DOT);
/** Lines under a heading, on a parent's or a student's page in Admin. */
const lineList = (title, items) => (items.length ? '<section class="block"><h2>' + title + '</h2><ul class="people block-s">' + items.join("") + "</ul></section>" : "");
const bookingLine = (b) => '<li><a class="hire" href="/admin/bookings/' + esc(b.id) + '"><span><strong>' + esc(b.sitter) + " for " + esc(b.hirer ? b.hirer.name : "a parent") + "</strong><span>" + whenOf(b) + adminWord(b) + "</span></span></a></li>";
const reportLine = (x, says) => '<li><a class="hire" href="/admin/reports/' + esc(x.id) + '"><span><strong>' + says + '</strong><span class="two-lines">' + esc(x.reason) + "</span></span></a>" + (x.open ? '<span class="mark wait">Open</span>' : "") + "</li>";
async function adminParentView(id, qs = "") {
  const { person: p } = await asAdmin("admin_person", { id });
  const off = p.status === "suspended";
  return {
    id, title: p.name || p.email,
    html: '<div class="pane-top">' + backTo("/admin/parents" + qs, "parents", "phone-only") + initialOf(p.name || p.email) + "<div><h1>" + esc(p.name || "No name yet") + '</h1><p class="sub">' + esc(p.email) + (off ? DOT + '<span class="word">Suspended</span>' : "") + "</p></div></div>" +
      (p.id === S.me.id ? "" : '<div class="actions tools">' + (off ? "" : '<a class="btn tool" href="/admin/messages/' + esc(p.id) + '">' + icon("messages") + "Message</a>") +
        tool(off ? "check" : "close", off ? "Restore" : "Suspend", 'id="suspend"', off ? "" : " danger") + "</div>") +
      '<div class="pair"><section class="boxed"><h2>Account</h2><dl class="facts">' + fact("Joined", esc(fmtStamp(p.at))) + fact("Last here", p.seen_at ? esc(fmtStamp(p.seen_at)) : "") + fact("Town", esc(p.town)) +
      fact("Second parent", p.second ? esc(p.second.name) + "<br>" + esc(p.second.email) + (p.second.agreed ? "" : "<br>Not joined yet") : "") + fact("Kids", p.kids || "") + fact("Schools", p.schools.map(esc).join("<br>")) +
      fact("Invited by", p.invited_by.length ? '<span class="names">' + p.invited_by.map(parentLink).join(", ") + "</span>" : "") + fact("Says they know", p.knows ? plural(p.knows, "parent", "parents") : "") + fact("Known by", p.known_by ? plural(p.known_by, "parent", "parents") : "") +
      fact("New here", p.newcomer ? "Yes, no parent has said they know them" : "") + "</dl></section></div>" +
      lineList("Students", p.sitters.map((s) => '<li><a class="hire" href="/admin/sitters/' + esc(s.id) + '"><span><strong>' + esc(s.first_name) + "</strong><span>" + esc(sitterFacts(s)) + "</span></span></a></li>")) +
      lineList("Bookings", p.bookings.map(bookingLine)) +
      lineList("Reports", p.reports.map((x) => reportLine(x, x.theirs ? "They reported" : "About them"))) +
      lineList("Invitations", p.invited.map((i) => "<li><span>" + (i.joined ? names(parentLink(i.joined)) : esc(i.name || i.email)) + '<span class="sub block-line">' + esc(i.email) + DOT + esc(fmtStamp(i.at)) + "</span></span>" + (i.joined ? "" : '<span class="mark wait">Pending</span>') + "</li>")),
    bind() {
      if ($("#suspend")) $("#suspend").addEventListener("click", async () => {
        if (!off && !(await confirmFirst("Suspend " + (p.name || "this account") + "?", "They cannot sign in. Any booking coming up is canceled, and the other parent is told.", "Suspend"))) return;
        try { await api("admin_set_account", { id, status: off ? "active" : "suspended" }); toast(off ? "Restored" : "Suspended"); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
        render();
      });
    },
  };
}

/** Every booking asked for, the latest date first, with one of them open beside the list. */
async function adminBookingsPage(id) {
  const view = id && await adminBookingView(id);
  const { bookings } = await adminList("admin_bookings", id);
  if (!id && bookings.length && isWide()) return moveTo("/admin/bookings/" + bookings[0].id);
  const row = (b) => paneRow({ href: "/admin/bookings/" + b.id, on: b.id === id, face: initialOf(b.sitter),
    text: '<span class="thread-title">' + esc(b.sitter) + adminWord(b) + "</span><span>" + whenOf(b) + '</span><span class="thread-preview">For ' + esc(b.hirer ? b.hirer.name : "a parent") + "</span>" });
  const lines = (some) => (some.length ? '<ul class="threads">' + some.map(row).join("") + "</ul>" : "");
  const words = (b) => [b.sitter, b.hirer && b.hirer.name, b.parent && b.parent.name, dateOf(b.day).toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric", year: "numeric" }), adminState(b)[1]].join(" ");
  return panes("Bookings", { view, key: "/admin/bookings", find: { says: "Search bookings", run: (text) => lines(bookings.filter((b) => hasWords(words(b), text))) }, list: cutAt(bookings, 1000) + lines(bookings), empty: "No bookings yet." });
}
// What happened to a booking, as its page says it, before the name of the parent who did it.
const BOOKING_DID = { asked: "Asked by", moved: "Date or time changed by", accepted: "Accepted by", declined: "Declined by", canceled: "Canceled by", admin_cancel_booking: "Canceled by " + SITE, admin_move_booking: "Date or time changed by " + SITE };
async function adminBookingView(id) {
  const { booking: b } = await asAdmin("admin_booking", { id });
  const live = ["sent", "accepted"].includes(b.status) && !b.over;
  const hours = hoursBetween(b.start, b.end);
  return {
    id, title: "Booking of " + b.sitter,
    html: '<div class="pane-top">' + backTo("/admin/bookings", "bookings", "phone-only") + initialOf(b.sitter) + "<div><h1>" + esc(b.sitter) + '</h1><p class="sub">' + whenOf(b) + adminWord(b) + "</p></div></div>" +
      (live ? '<div class="actions tools">' + tool("clock", "Change", 'id="move"') + tool("close", "Cancel", 'id="cancel"', " danger") + "</div>" : "") +
      '<div class="pair"><section class="boxed"><h2>Details</h2><dl class="facts">' + fact("Sitter", names(sitterLink(b.sitter_id, b.sitter))) + fact("Sitter's parent", names(parentLink(b.parent))) + fact("Hired by", names(parentLink(b.hirer))) +
      fact("Date", esc(fmtDate(b.day))) + fact("Time", b.start && b.end ? esc(fmtHoursOf(b.start, b.end)) : "") + fact("Price", b.rate == null ? "" : hours ? "$" + Math.round(b.rate * hours) : "$" + esc(b.rate) + "/hr") +
      fact("Kids", kidsSay(b)) + fact("Town", esc(b.area)) + fact("Comes along", b.with_adult ? "The sitter's parent" : b.said_along && b.status === "accepted" ? "Nobody" : "") + fact("Parent at home", b.parent_home ? "Yes" : "No") +
      fact("Change asked", b.change ? esc(b.change.by || "A parent") + " asked for " + esc(fmtSpan(b.change)) : "") +
      fact("Other dates", b.dates.map((x) => '<a href="/admin/bookings/' + esc(x.id) + '">' + esc(fmtSpan(x)) + "</a>").join("<br>")) +
 "</dl></section></div>" +
      '<section class="block"><h2>Activity</h2><ul class="people block-s">' + b.activity.map((x) => "<li><span><strong>" + esc((BOOKING_DID[x.what] + (x.by ? " " + x.by : "")).replace(/ by$/, "")) + '</strong><span class="sub block-line">' + esc(fmtStamp(x.at)) + "</span></span></li>").join("") + "</ul></section>" +
      lineList("Reports", b.reports.map((x) => reportLine(x, "Report"))),
    bind() {
      if (!live) return;
      $("#cancel").addEventListener("click", async () => {
        if (!(await confirmFirst(b.status === "sent" ? "Cancel this request?" : "Cancel this booking?", "Both parents get an email that " + SITE + " canceled it.", b.status === "sent" ? "Cancel request" : "Cancel booking", "Keep it"))) return;
        try { await api("admin_cancel_booking", { id }); toast("Canceled"); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
        render();
      });
      $("#move").addEventListener("click", () => whenDialog(b, { says: "Both parents get an email that " + SITE + " changed it.", submit: "Change", send: async (v) => { await api("admin_move_booking", { id, ...v }); return "Changed"; } }));
    },
  };
}

/** Every student with a page, the newest first, with one of them open beside the list. */
async function adminSittersPage(id) {
  const { sitters, schools } = await adminList("admin_sitters", id);
  const by = narrowed("/admin/sitters", [["school", "School or group", schools.map((x) => [x.id, x.name])], ["state", "Page", Object.entries(SITTER_STATE)], ["kind", "Kind", Object.entries(LEVEL)]]);
  const some = sitters.filter((s) => (!by.is.school || s.schools.includes(by.is.school)) && (!by.is.state || s.state === by.is.state) && (!by.is.kind || s.level === by.is.kind));
  if (!id && some.length && isWide()) return moveTo("/admin/sitters/" + some[0].id + by.qs);
  const view = id && await adminSitterView(id, by.qs);
  const row = (s) => paneRow({ href: "/admin/sitters/" + s.id + by.qs, on: s.id === id, face: initialOf(s.first_name),
    text: '<span class="thread-title">' + esc(s.first_name) + '</span><span class="thread-preview">' + esc(s.parent ? s.parent.name : "") + "</span>" + (s.state === "shown" ? "" : '<span class="word">' + SITTER_STATE[s.state] + "</span>") });
  const lines = (rows) => (rows.length ? '<ul class="threads">' + rows.map(row).join("") + "</ul>" : "");
  return panes("Sitters", { view, key: "/admin/sitters", more: by.button, find: { says: "Search sitters", run: (text) => lines(some.filter((s) => hasWords(s.first_name + " " + (s.parent ? s.parent.name : ""), text))) },
    list: cutAt(sitters, 2000) + by.says + (lines(some) || '<p class="empty">No students match.</p>'), empty: "No students yet.", bind: by.bind });
}
// Who may see a student's page, as their parent chose.
const SEEN_BY = { everyone: "Every member", school: "Families of their schools", known: "Parents their parent knows" };
async function adminSitterView(id, qs = "") {
  const { sitter: s } = await asAdmin("admin_sitter", { id });
  return {
    id, title: s.first_name,
    html: '<div class="pane-top">' + backTo("/admin/sitters" + qs, "sitters", "phone-only") + initialOf(s.first_name) + "<div><h1>" + esc(s.first_name) + '</h1><p class="sub">' + esc(sitterFacts({ ...s, state: "shown" })) + (s.state === "shown" ? "" : DOT + '<span class="word">' + SITTER_STATE[s.state] + "</span>") + "</p></div></div>" +
      (s.state === "draft" ? "" : '<div class="actions tools">' + tool(s.hidden ? "plus" : "minus", hideSays(s), hideData(s)) + "</div>") +
      '<div class="pair"><section class="boxed"><h2>Page</h2><dl class="facts">' + fact("Parent", names(parentLink(s.parent))) + fact("Listed", esc(fmtStamp(s.at))) +
      fact("Seen by", SEEN_BY[s.visible_to]) + fact("Schools", s.schools.map(esc).join("<br>")) + fact("Past bookings", s.sits || "") + fact("About", esc(s.about)) + "</dl></section></div>" +
      lineList("Bookings", s.bookings.map(bookingLine)) + lineList("Reports", s.reports.map((x) => reportLine(x, "Report"))),
    bind: bindHide,
  };
}

// What someone waiting wants, as a list. Whoever asked before this was a question has none.
const WAITS_FOR = { family: "Hire", sitter: "Babysit" };
const wants = (x) => (x.wants === "both" ? Object.keys(WAITS_FOR) : [x.wants].filter(Boolean));

/** Who asked to join, to let in one at a time or everyone the search leaves. Whoever was let in stays here until they sign in. */
async function adminWaitingPage() {
  const { people } = await asAdmin("admin_list");
  // A few at a time, since each is an email.
  const letIn = async (emails) => {
    try {
      for (let i = 0; i < emails.length; i += 10) await api("admin_let_in", { emails: emails.slice(i, i + 10) });
      toast(emails.length > 1 ? plural(emails.length, "email", "emails") + " sent" : "Email sent");
    } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
    render();
  };
  return tablePage("Waitlist", adminTable("waiting", ["Name", "Email", "ZIP code", "Wants to", "Asked", "Status"], people.map((x, i) => ({
    cells: [esc(x.name), esc(x.email), esc(x.zip || x.school), wants(x).map((k) => WAITS_FOR[k]).join(" + "), adminWhen(x.at), [x.approved_at ? "Approved " + esc(fmtStamp(x.approved_at)) : "Waiting", x.approved_at || ""]],
    does: adminButton(x.approved_at ? "Email again" : "Approve", x.name, 'data-let-in="' + i + '"') + adminButton("Remove", x.name, 'data-drop-asker="' + i + '"'), is: { state: x.approved_at ? "approved" : "waiting", wants: wants(x) } })),
  { top: people.some((x) => !x.approved_at) ? '<button type="button" class="btn" id="let-all">Approve all</button>' : "", order: [[5, "asc"], [4, "asc"]], none: "Nobody is waiting.", filters: [["wants", "Wants to", Object.entries(WAITS_FOR)], ["state", "Status", [["waiting", "Waiting"], ["approved", "Approved"]]]] }),
  () => {
    for (const b of $$("[data-let-in]")) b.addEventListener("click", () => letIn([people[b.dataset.letIn].email]));
    for (const b of $$("[data-drop-asker]")) b.addEventListener("click", async () => {
      const x = people[b.dataset.dropAsker];
      if (!(await confirmFirst("Remove " + x.name + "?", "They get no email, and can ask again.", "Remove"))) return;
      try { await api("admin_drop_asker", { email: x.email }); toast("Removed"); } catch (e) { if (!(e instanceof Halt)) toast(e.message); }
      render();
    });
    if ($("#let-all")) $("#let-all").addEventListener("click", async () => {
      const some = (adminTables.waiting.shown ? adminTables.waiting.shown().map((i) => people[i]) : people).filter((x) => !x.approved_at);
      if (!some.length) return toast("Nobody in this list is waiting.");
      if (await confirmFirst("Approve " + plural(some.length, "person", "people") + "?", "Everyone waiting in this list gets an email that they can join. Search first to approve only one ZIP code.", "Approve")) letIn(some.map((x) => x.email));
    });
  });
}

/** A school's link, to make, copy, replace or turn off. */
function schoolLinkDialog(x) {
  const set = async (on) => { x.link = (await api("admin_school_link", { id: x.id, on })).token; render(); };
  if (!x.link) return dialog({ title: "Make a link for " + x.name + "?", body: "<p>Anyone who has it can join without waiting.</p>", submit: "Make a link", work: async () => { await set(true); schoolLinkDialog(x); } });
  const d = dialog({
    title: "Link for " + x.name,
    body: '<p class="sub">Anyone who has it can join without waiting.</p>' + field("Link", '<input type="text" readonly id="link" value="' + esc(location.origin + "/join/" + x.link) + '">') +
      '<p><button type="button" class="linkish" id="link-new">Replace it</button>' + DOT + '<button type="button" class="linkish" id="link-off">Turn it off</button></p>',
    submit: "Copy link",
    work: async () => { try { await navigator.clipboard.writeText($("#link", d).value); } catch { $("#link", d).select(); throw new Error("Copy the link from the field."); } toast("Link copied"); },
  });
  $("#link", d).addEventListener("focus", (e) => e.target.select());
  const asks = (id, title, label, on, done) => $(id, d).addEventListener("click", async () => {
    d.close();
    if (!(await confirmFirst(title, "The link you shared stops working. Whoever joined with it stays.", label))) return;
    try { await set(on); toast(done); if (on) schoolLinkDialog(x); } catch (e) { if (!(e instanceof Halt)) toast(e.message); }
  });
  asks("#link-new", "Replace this link?", "Replace", true, "Link replaced");
  asks("#link-off", "Turn off this link?", "Turn off", false, "Link turned off");
  return d;
}

async function adminSchoolsPage() {
  const { schools } = await asAdmin("admin_schools");
  const act = async (action, body, done) => {
    try { await api(action, body); toast(done); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
    render();
  };
  const uniq = (list) => [...new Set(list.filter(Boolean))].sort().map((x) => [x, x]);
  return tablePage("Schools", adminTable("schools", ["Name", "Type", "City", "State", "ZIP code", "Families", "Added by", "Added"], schools.map((x) => ({
    cells: [esc(x.name), WHAT[x.kind], esc(x.city), esc(x.state), esc(x.zip), esc(x.families), parentLink(x.by), adminWhen(x.at)],
    does: adminButton(x.link ? "Link" : "Make link", x.name, 'data-link-school="' + esc(x.id) + '"') + adminButton("Edit", x.name, 'data-edit-school="' + esc(x.id) + '"') + adminButton("Merge", x.name, 'data-merge-school="' + esc(x.id) + '"') + adminButton("Remove", x.name, 'data-remove-school="' + esc(x.id) + '"'), is: { state: x.state, kind: x.kind } })),
  { top: '<button type="button" class="btn" id="new-school">Add a school or group</button>', order: [[7, "desc"], [0, "asc"]], none: "No schools yet.", filters: [["kind", "Type", Object.entries(WHAT)], ["state", "State", uniq(schools.map((x) => x.state))]] }),
  () => {
      const named = (id) => schools.find((y) => y.id === id);
      for (const b of $$("[data-link-school]")) b.addEventListener("click", () => schoolLinkDialog(named(b.dataset.linkSchool)));
      for (const b of $$("[data-merge-school]")) b.addEventListener("click", () => {
        const from = named(b.dataset.mergeSchool);
        const others = schools.filter((y) => y.id !== from.id).sort((a, c) => (c.state === from.state) - (a.state === from.state) || a.name.localeCompare(c.name));
        dialog({
          title: "Merge " + from.name,
          body: field("Into", '<select name="into"><option value=""></option>' + options(others.map((y) => [y.id, y.name + ", " + y.city + ", " + y.state])) + "</select>") + '<p class="sub block-s">' + plural(from.families, "family moves", "families move") + " to it, and " + esc(from.name) + " is removed.</p>",
          submit: "Merge",
          work: async (v) => { if (!v.into) throw new Error("Choose where it goes."); await api("admin_merge_school", { id: from.id, into: v.into }); toast("Merged"); render(); },
        });
      });
      for (const b of $$("[data-remove-school]")) b.addEventListener("click", async () => {
        const one = named(b.dataset.removeSchool);
        if (await confirmFirst("Remove " + one.name + "?", one.families ? plural(one.families, "family", "families") + " will no longer have it." : "", "Remove")) act("admin_remove_school", { id: one.id }, "Removed");
      });
      for (const b of $$("[data-edit-school]")) b.addEventListener("click", () => {
        const id = b.dataset.editSchool;
        const x = named(id);
        dialog({
          title: "Edit " + x.name,
          body: schoolFields(x.zip, x),
          submit: "Save",
          work: async (v) => { await api("admin_edit_school", { id, ...v }); toast("Saved"); render(); },
        });
      });
      $("#new-school").addEventListener("click", () => dialog({
        title: "Add a school or group",
        body: schoolFields(),
        submit: "Add",
        work: async (v) => { await api("admin_add_school", v); toast("Added"); render(); },
      }));
  });
}

/** A dead end: what is missing, what to do if there is anything, and the way back. */
function lost(title, say) {
  return {
    title,
    html: hero("<h1>" + title + '</h1>' + (say ? '<p class="say">' + say + "</p>" : "") + '<a class="btn primary" href="' + (S.me ? "/sitters" : "/") + '">' + (S.me ? "Find a sitter" : "Go to the homepage") + "</a>",
      "lost", "The front porch of a house, with its number on the steps."),
  };
}
const notFound = () => lost("Wrong address");

// ---- the frame ----

// The top: saved sitters, messages with how many are new, and the member's own menu.
async function signOut() {
  if (!(await mayLeave())) return;
  if (BASE) return location.assign("/");
  // Saying they are out when they are not would leave the account open to whoever is next.
  const left = await send("/auth/logout").catch(() => null);
  if (!left || !left.resp.ok) return toast("You are still signed in. Check your connection and try again.");
  S.me = null;
  go("/", true);
}

/** An admin is a parent too, so a bar over every page says which of the two they are looking at, and switches between them. */
function drawViewBar(show, admin) {
  if (!show) { const old = $(".view-bar"); if (old) old.remove(); return; }
  if (!$(".view-bar")) {
    $(".top").insertAdjacentHTML("beforebegin", '<div class="view-bar"><label class="switch"><span>Admin</span><input type="checkbox" role="switch" id="view" aria-label="Parent view, or Admin when off"><span>Parent</span></label></div>');
    $("#view").addEventListener("change", async (e) => {
      const box = e.target;
      if (await mayLeave()) await go(box.checked ? "/sitters" : "/admin");
      else box.checked = !box.checked;
    });
  }
  $("#view").checked = !admin;
}
function drawNav() {
  const path = here();
  const signed = !!(S.me && S.me.welcomed && S.me.agreed !== false);
  const out = !S.me && !S.down && path !== "/login";
  const admin = signed && S.admin && inAdmin(path);
  if (!admin) S.kept = null;
  drawViewBar(signed && S.admin, admin);
  // From the parent view the name of the site leads to the parent's own first page, and not back to Admin.
  $(".brand").setAttribute("href", BASE + (signed && S.admin && !admin ? "/sitters" : "/"));
  nav.hidden = !signed && !out;
  main.inert = false;
  document.body.classList.toggle("signed-in", signed);
  if (!signed) { nav.innerHTML = out ? '<a class="btn" href="/login">Log in</a>' : ""; return; }
  const at = (key) => (path === "/" + key || path.startsWith("/" + key + "/") ? ' aria-current="page"' : "");
  // Admin is laid out as a parent's pages are: pictures for what is opened most, with how much waits, and the rest under the face.
  const waits = S.waiting || {};
  const tops = admin ? [["admin/waiting", "Waitlist", "people", waits.joining], ["admin/bookings", "Bookings", "bookings", 0], ["admin/messages", "Messages", "messages", waits.messages], ["admin/reports", "Reports", "flag", waits.reports]]
    : [["bookings", "Bookings", "bookings", S.me.unread.bookings], ["messages", "Messages", "messages", S.me.unread.messages], ["notifications", "Notifications", "notifications", S.me.unread.notices]];
  const initial = (S.me.called || S.me.name || S.me.email || "?").trim().charAt(0).toUpperCase();
  nav.innerHTML = tops.map(([key, label, pic, n]) => '<a class="top-link" href="/' + key + '"' + at(key) + ' aria-label="' + label + (n ? ", " + n + (admin ? " waiting" : " new") : "") + '">' + icon(pic) +
      (n ? '<span class="count" aria-hidden="true">' + esc(n) + "</span>" : "") + "</a>").join("") +
    '<div class="menu"><button type="button" class="me" id="me" aria-expanded="false" aria-controls="me-list" aria-label="Your account">' + icon("menu") +
    '<span class="face" aria-hidden="true">' + esc(initial) + (BASE ? "" : '<img src="/auth/avatar?of=' + faceKey(S.me.login) + '" alt="" width="36" height="36">') + "</span></button>" +
    '<div class="menu-list" id="me-list" hidden><p class="menu-name">' + esc(S.me.called || S.me.name || S.me.email) + "</p>" +
    (admin ? ADMIN_MENU.map(([href, label]) => '<a href="' + href + '"' + ((href === "/admin" ? path === href : path.startsWith(href)) ? ' aria-current="page"' : "") + ">" + label + "</a>").join("") : Object.entries({ "My students": [["/family"]], "My saved sitters": [["/saved"]], [PARENTS]: [["/parents"]], ...SECTIONS }).map(([name, pages]) => '<a href="' + pages[0][0] + '"' + (pages.some(([href]) => at(href.slice(1))) ? ' aria-current="page"' : "") + ">" + name + "</a>").join("")) + '<button type="button" id="out">' + (BASE ? "Leave the demo" : "Sign out") + "</button></div></div>";
  const me = $("#me");
  me.addEventListener("click", () => {
    const open = me.getAttribute("aria-expanded") !== "true";
    me.setAttribute("aria-expanded", open ? "true" : "false");
    $("#me-list").hidden = !open;
    // While the menu is open the page under it is not in play, so nothing half covered can be pressed.
    main.inert = open;
  });
  $("#out").addEventListener("click", signOut);
}
function shutMenu(refocus) {
  const me = $("#me");
  if (!me || me.getAttribute("aria-expanded") !== "true") return;
  me.setAttribute("aria-expanded", "false");
  $("#me-list").hidden = true;
  main.inert = false;
  if (refocus) me.focus();
}
document.addEventListener("click", (e) => { const m = $(".menu"); if (m && !e.composedPath().includes(m)) shutMenu(); });
document.addEventListener("keydown", (e) => { if (e.key === "Escape") shutMenu(true); });

let shownAt = "";
function show(view) {
  shownAt = location.pathname + location.search;
  if (botBox != null && window.turnstile) { window.turnstile.remove(botBox); botBox = null; }
  document.title = view.title ? view.title + ", Student Babysitters" : "Student Babysitters";
  document.body.classList.toggle("paned", !!view.paned);
  main.innerHTML = view.html;
  S.unfind = null;
  if (!view.paned) S.find = null;
  if (view.paned) main.style.setProperty("--top", main.getBoundingClientRect().top + window.scrollY + "px");
  if (view.bind) view.bind();
  fitTies();
  // On a phone the tab a page is on may be past the edge.
  const on = $('nav.tabs [aria-current="page"]');
  if (on) { const row = on.parentElement; row.scrollLeft = on.offsetLeft + on.offsetWidth - row.offsetLeft - row.clientWidth; }
}

// Admin's pages are an admin's alone.
const ADMIN_ROUTES = [[/^\/admin$/, adminHomePage], [new RegExp("^/admin/reports(?:/" + ID + "(?:/" + ID + ")?)?$"), adminReportsPage], [new RegExp("^/admin/messages(?:/" + ID + ")?$"), adminMessagesPage], [new RegExp("^/admin/parents(?:/" + ID + ")?$"), adminParentsPage],
  [new RegExp("^/admin/bookings(?:/" + ID + ")?$"), adminBookingsPage], [new RegExp("^/admin/sitters(?:/" + ID + ")?$"), adminSittersPage], [/^\/admin\/schools$/, adminSchoolsPage], [/^\/admin\/waiting$/, adminWaitingPage],
  [/^\/admin\/people$/, () => go("/admin/parents", true)]].map(([re, page]) => [re, (...at) => (S.admin ? page(...at) : notFound())]);
const ROUTES = [
  [/^\/sitters$/, sittersPage], [new RegExp("^/sitters/" + ID + "(?:/(refer))?$"), sitterPage], [/^\/s\/([0-9A-Za-z]{16})$/, openLinkPage],
  [/^\/bookings$/, bookingsPage], [/^\/bookings\/(calendar)$/, bookingsPage], [new RegExp("^/bookings/" + ID + "$"), bookingsPage], [/^\/messages(?:\/(support))?$/, messagesPage], [new RegExp("^/messages/" + ID + "$"), messagesPage],
  // Where both were together, for emails and calendars that still say so.
  [/^\/requests$/, () => go("/bookings", true)], [new RegExp("^/requests/" + ID + "$"), (id) => go("/bookings/" + id, true)],
  [/^\/family$/, familyPage], [/^\/family\/new$/, () => sitterFormPage()], [new RegExp("^/family/" + ID + "$"), availabilityPage],
  [new RegExp("^/family/" + ID + "/edit/([a-z]+)$"), sitterFormPage], [/^\/hired$/, () => go("/bookings/calendar", true)], [new RegExp("^/hired/" + ID + "$"), hiredPage], [/^\/welcome$/, welcomePage],
  [/^\/welcome\/student$/, () => sitterFormPage()], [new RegExp("^/welcome/student/" + ID + "/([a-z]+)$"), sitterFormPage], [/^\/welcome\/kids$/, welcomeKidsPage], [/^\/welcome\/groups$/, welcomeGroupsPage], [/^\/welcome\/parents$/, welcomeParentsPage], [/^\/saved$/, savedPage], [/^\/house$/, housePage], [/^\/emails$/, mailPage], [/^\/notifications(?:\/([\w-]+))?$/, noticesPage], [/^\/kids$/, kidsPage], [/^\/account$/, accountPage], [new RegExp("^/parents(?:/" + ID + ")?$"), (id) => parentsPage("/parents", id)], [new RegExp("^/parents/known(?:/" + ID + ")?$"), (id) => parentsPage("/parents/known", id)], [/^\/parents\/(?:grades|know-you|may-know)$/, () => go("/parents", true)], [/^\/parents\/invitations$/, invitationsPage],
  [/^\/classmates$/, () => go("/parents", true)], [/^\/(?:invites|people)$/, () => go("/parents/invitations", true)],
  [new RegExp("^/members/" + ID + "$"), (id) => memberPage(id)], ...ADMIN_ROUTES,
];

const SCHOOL_LINK = /^\/join\/[0-9A-Za-z]{16}$/;
// A half finished sign-in belongs to the page it was started on.
let signinAt = "";
async function render(firstLoad) {
  if (location.pathname !== signinAt) { S.signin = null; signinAt = location.pathname; }
  const mine = ++turn;
  if (here() !== "/contact" && S.asking && S.asking.sent) S.asking = null;
  const path = here();
  S.joining = path.startsWith("/welcome");
  drawNav();
  let view;
  try {
    if (S.down) view = { title: "", html: '<p class="panel">' + esc(S.down) + "</p>" };
    else if (/^\/unsubscribe\/\w+$/.test(path)) view = unsubscribePage(path.slice(13), S.unsubscribed === path.slice(13));
    else if (path === "/contact") view = contactPage();
    else if (/^\/help(\/[a-z-]+)?$/.test(path)) view = helpPage(path.slice(6));
    // Back from Google, signed in.
    else if (S.me && path === "/login" && new URLSearchParams(location.search).get("in") === "google") return signedIn();
    else if (!S.me) {
      if (path === "/login") view = loginPage();
      else if (path === "/") view = homePage();
      else if (path === "/join") view = joinPage();
      else if (SCHOOL_LINK.test(path)) view = await schoolLinkPage(path.slice(6));
      else if (/^\/s\/[0-9A-Za-z]{16}$/.test(path)) view = await linkPage(path.slice(3));
      else if (!ROUTES.some(([re]) => re.test(path))) view = notFound();
      else {
        keepAfter(path + location.search);
        history.replaceState(null, "", "/login");
        signinAt = "/login";
        view = logInPage();
      }
    } else if (S.me.agreed === false) view = partnerPage();
    else if (!S.me.welcomed && path !== "/welcome") {
      if (!["/", "/login", "/join"].includes(path) && !SCHOOL_LINK.test(path) && !path.startsWith("/welcome/")) keepAfter(path);
      return go("/welcome", true);
    }
    else if (["/", "/login", "/join"].includes(path) || SCHOOL_LINK.test(path)) return go(S.admin ? "/admin" : "/sitters", true);
    else {
      const hit = ROUTES.map(([re, fn]) => [path.match(re), fn]).find(([m]) => m);
      view = hit ? await hit[1](hit[0][1], hit[0][2]) : notFound();
    }
  } catch (x) {
    if (x instanceof Halt) return;
    view = { title: "", html: '<div class="panel"><h1>That did not load</h1><p class="block">' + esc(x.message) + '</p><p class="block"><a href="/">Go to the start</a></p></div>' };
  }
  if (mine !== turn || !view) return;
  if (view.to) return go(view.to, true);
  show(view);
  if (!firstLoad) { main.focus({ preventScroll: true }); window.scrollTo(0, 0); }
}

/** What a page gives back in place of itself when another address is the one to show. render() goes there, unless the reader has gone somewhere else meanwhile. */
const moveTo = (to) => ({ to });
function go(to, replace) {
  const path = BASE && !/^\/demo(\/|$)/.test(to) ? BASE + to : to;
  // Going to Help opens the whole of it. The browser's Back returns to what was searched for.
  if (to === "/help") S.helping = "";
  if (replace) history.replaceState(null, "", path); else history.pushState(null, "", path);
  return render();
}

// Links to the site's own pages move without a reload.
document.addEventListener("click", async (e) => {
  const a = e.target.closest && e.target.closest("a[href]");
  if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || a.target) return;
  const href = a.getAttribute("href");
  if (!href.startsWith("/") || href.startsWith("//") || href === "/privacy" || href === "/terms" || (!BASE && /^\/demo(\/|$)/.test(href)) || href === "/demo" || href.startsWith("/auth/") || a.closest(".demo-bar")) return;
  e.preventDefault();
  if (await mayLeave()) go(href);
});
// Back and forward have moved already, so the address is put back while the question is asked.
window.addEventListener("popstate", async () => {
  if (!unsaved()) return render();
  const to = location.pathname + location.search;
  history.pushState(null, "", shownAt);
  if (!$("dialog[open]") && await mayLeave()) go(to);
});
// Closing the tab, or a page outside of this one. The browser asks in its own words.
window.addEventListener("beforeunload", (e) => { if (unsaved()) e.preventDefault(); });

if (BASE) {
  const bar = document.createElement("div");
  bar.className = "demo-bar";
  bar.innerHTML = '<p>You are viewing a demo site</p><a class="btn" href="/join">Join the waitlist</a>';
  $(".top").before(bar);
  // A link opened in a new tab stays in the demo too.
  const keep = (e) => {
    const a = e.target.closest && e.target.closest("a[href]");
    const href = a && a.getAttribute("href");
    if (href && href.startsWith("/") && !/^\/(demo|privacy|terms)(\/|$)/.test(href) && !a.closest(".demo-bar")) a.setAttribute("href", BASE + href);
  };
  for (const kind of ["pointerdown", "focusin"]) document.addEventListener(kind, keep);
  // A made up parent has answered. The page is drawn again unless something is being written on it.
  document.addEventListener("demo", async () => {
    toast("Your request was accepted");
    if (/^\/(bookings|messages)/.test(here()) && !$("dialog[open]") && !($("#say textarea, #how textarea") || {}).value) return render(true);
    await loadMe();
    drawNav();
  });
}
$(".skip").addEventListener("click", (e) => { e.preventDefault(); main.focus(); });

loadMe().then(() => {
  document.body.classList.remove("is-loading");
  render(true);
});
})();

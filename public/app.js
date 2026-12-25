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

// q is the search a parent last ran, which the sitter's page and the request
// dialog pick up. f is the filters under it.
const S = { me: null, admin: false, google: null, down: "", signin: null,
  q: { zip: "", day: "", start: "", end: "", kids: "1" }, searched: false,
  f: { level: "", grade: "", helps: "", school: "", known: false } };
let turn = 0;

const LEVEL = { sitter: "On their own", helper: "With an adult at home", with_adult: "Comes with a parent" };
const LEVEL_FORM = { helper: "Helper. An adult of the house stays home.", sitter: "Sitter. On their own.", with_adult: "With a parent. You come along." };
const PRONOUNS = { she: "she/her", he: "he/him", they: "they/them" };
const PICTURE = { art: "Art and crafts", books: "Books", games: "Board games", sports: "Sports", music: "Music", outdoors: "Outdoors", baking: "Baking", building: "Building" };
const AGES = { infant: "Infants", toddler: "Toddlers", preschool: "Preschoolers", school: "School age" };
const TRAINING = { course: "Babysitting course", cpr: "CPR", first_aid: "First aid" };
const TIMES = { after_school: "After school", weekday_evening: "Weekday evenings", weekend_day: "Weekend days",
  weekend_evening: "Weekend evenings", school_break: "School breaks" };
const RELATION = { hired: "I hired them", friend: "Family friend", neighbor: "Neighbor", coach: "Coach or teacher", other: "I know the family" };
const STATUS = { sent: "Waiting for an answer", accepted: "Accepted", declined: "Declined", canceled: "Canceled" };
const HELPS = { homework: "Homework", bedtime: "Bedtime", dinner: "Making dinner" };
// An id is a 4 letter prefix and a nano id, such as sitr_4fK9mQ2xLb7TnY0c.
const ID = "([a-z]{4}_[0-9A-Za-z]{16})";

// The drawings that stand for sitters. There are no photos of students.
const ART = {
  art: '<path d="M120 34c-40 0-70 22-70 50 0 24 22 40 46 40 10 0 14-6 14-13 0-8 6-12 14-12h16c22 0 40-12 40-30 0-21-26-35-60-35z" fill="#fff"/><circle cx="86" cy="70" r="9" fill="#f08a6b"/><circle cx="112" cy="56" r="9" fill="#f2b736"/><circle cx="142" cy="58" r="9" fill="#3aa893"/><circle cx="160" cy="76" r="8" fill="#5b8fd9"/><circle cx="84" cy="96" r="8" fill="#9b7fd4"/><path d="M148 130l46-54 8 7-46 54z" fill="#c98a4b"/><path d="M194 76l10-12c3-3 9 2 6 6l-8 13z" fill="#22303c"/>',
  books: '<rect x="62" y="98" width="120" height="24" rx="5" fill="#3aa893"/><rect x="72" y="103" width="6" height="14" rx="2" fill="#fff" opacity=".75"/><rect x="74" y="72" width="104" height="24" rx="5" fill="#f08a6b"/><rect x="160" y="77" width="6" height="14" rx="2" fill="#fff" opacity=".75"/><rect x="66" y="46" width="98" height="24" rx="5" fill="#5b8fd9"/><rect x="76" y="51" width="6" height="14" rx="2" fill="#fff" opacity=".75"/><path d="M140 30h14v28l-7-6-7 6z" fill="#f2b736"/>',
  games: '<g transform="rotate(-10 92 82)"><rect x="62" y="52" width="60" height="60" rx="13" fill="#fff"/><circle cx="78" cy="68" r="5.5" fill="#22303c"/><circle cx="92" cy="82" r="5.5" fill="#22303c"/><circle cx="106" cy="96" r="5.5" fill="#22303c"/></g><g transform="rotate(12 156 90)"><rect x="128" y="62" width="56" height="56" rx="13" fill="#9b7fd4"/><circle cx="144" cy="78" r="5.5" fill="#fff"/><circle cx="168" cy="78" r="5.5" fill="#fff"/><circle cx="144" cy="102" r="5.5" fill="#fff"/><circle cx="168" cy="102" r="5.5" fill="#fff"/></g>',
  sports: '<circle cx="108" cy="78" r="44" fill="#f08a6b"/><path d="M64 78h88M108 34v88M78 46c16 20 16 44 0 64M138 46c-16 20-16 44 0 64" fill="none" stroke="#22303c" stroke-width="3"/><circle cx="176" cy="110" r="18" fill="#cfe04a"/><path d="M162 102c9 5 19 5 28 0" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"/>',
  music: '<path d="M96 48l66-13v15l-66 13z" fill="#0b7a6e"/><rect x="96" y="48" width="9" height="62" fill="#0b7a6e"/><rect x="153" y="36" width="9" height="62" fill="#0b7a6e"/><ellipse cx="88" cy="112" rx="17" ry="12" fill="#0b7a6e"/><ellipse cx="145" cy="100" rx="17" ry="12" fill="#0b7a6e"/><circle cx="194" cy="52" r="6" fill="#f08a6b"/><circle cx="58" cy="60" r="5" fill="#5b8fd9"/>',
  outdoors: '<circle cx="180" cy="46" r="22" fill="#f2b736"/><path d="M0 160v-36c32-24 70-24 100-6 34-26 92-30 140 2v40z" fill="#3aa893"/><rect x="72" y="84" width="9" height="38" rx="3" fill="#8a5a2b"/><circle cx="76" cy="70" r="26" fill="#1f8a70"/>',
  baking: '<path d="M86 92h68l-9 42h-50z" fill="#5b8fd9"/><path d="M104 96l4 34M120 96v34M136 96l-4 34" fill="none" stroke="#fff" stroke-width="3" opacity=".7"/><path d="M80 94c0-18 14-22 21-31 7-11 31-11 38 0 7 9 21 13 21 31z" fill="#fff"/><circle cx="120" cy="50" r="10" fill="#e0445c"/>',
  building: '<rect x="62" y="88" width="46" height="46" rx="7" fill="#5b8fd9"/><rect x="112" y="88" width="46" height="46" rx="7" fill="#f08a6b"/><rect x="87" y="38" width="46" height="46" rx="7" fill="#3aa893"/><path d="M164 134l24-44 24 44z" fill="#9b7fd4"/>',
};
const ICON = {
  sitters: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  requests: '<path d="M21 12a8 8 0 0 1-11.8 7L4 20l1.1-4.5A8 8 0 1 1 21 12z"/>',
  family: '<path d="M4 11 12 4l8 7"/><path d="M6 10v10h12V10"/>',
  people: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.9 1.9 6.5 5.5"/><circle cx="17.5" cy="9" r="2.5"/><path d="M17 14.6c2.4.2 4 1.8 4.5 4.4"/>',
  admin: '<path d="M12 3 5 6v6c0 4.2 2.9 7.6 7 9 4.1-1.4 7-4.8 7-9V6z"/>',
  one: '<circle cx="12" cy="8" r="3.5"/><path d="M5 20c.7-4 3.5-6 7-6s6.3 2 7 6"/>',
};
const LEVEL_ICON = { sitter: "one", helper: "family", with_adult: "people" };
const icon = (key) => '<svg class="icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">' + ICON[key] + "</svg>";
const art = (key) => '<svg class="art art-' + (ART[key] ? key : "games") + '" viewBox="0 0 240 160" aria-hidden="true" focusable="false">' + (ART[key] || ART.games) + "</svg>";

class Halt extends Error {}

function esc(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}
const plural = (n, one, many) => n + " " + (Number(n) === 1 ? one : many);
const first = (name) => String(name || "").trim().split(/\s+/)[0] || "them";
const list = (keys, labels) => (keys || []).map((k) => labels[k]).filter(Boolean).join(", ");

// ---- dates. Days are YYYY-MM-DD strings, read in local time. ----

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
function today() {
  const d = new Date();
  return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
}
function fmtDay(ymd) {
  if (!ymd) return "";
  const [y, m, d] = ymd.split("-").map(Number);
  const date = new Date(y, m - 1, d);
  return DAYS[date.getDay()] + ", " + MONTHS[m - 1] + " " + d + (y === new Date().getFullYear() ? "" : ", " + y);
}
function fmtTime(hm) {
  if (!hm) return "";
  const [h, m] = hm.split(":").map(Number);
  return (h % 12 || 12) + ":" + String(m).padStart(2, "0") + (h < 12 ? " AM" : " PM");
}
function fmtSpan(r) {
  const t = r.start && r.end ? fmtTime(r.start) + " to " + fmtTime(r.end) : r.start ? "from " + fmtTime(r.start) : "";
  return [fmtDay(r.day), t].filter(Boolean).join(", ");
}
function fmtStamp(iso, withTime) {
  const d = new Date(iso);
  if (isNaN(d)) return "";
  const day = MONTHS[d.getMonth()] + " " + d.getDate() + (d.getFullYear() === new Date().getFullYear() ? "" : ", " + d.getFullYear());
  return withTime ? day + ", " + fmtTime(d.getHours() + ":" + d.getMinutes()) : day;
}
function fmtMonth(iso) {
  const d = new Date(iso);
  return isNaN(d) ? "" : d.toLocaleString("en-US", { month: "long" }) + " " + d.getFullYear();
}
/** Hours between two times of one day, to the quarter hour, or null. */
function hoursBetween(start, end) {
  if (!start || !end) return null;
  const mins = (t) => { const [h, m] = t.split(":").map(Number); return h * 60 + m; };
  const d = mins(end) - mins(start);
  return d > 0 ? Math.round(d / 15) / 4 : null;
}
const fmtHours = (h) => (h === 1 ? "1 hour" : h + " hours");
/** What a sitter costs an hour for this many kids. */
const priceFor = (s, kids) => s.rate + s.rate_extra * (Math.max(1, Number(kids) || 1) - 1);

// ---- talking to the site ----

async function send(path, body) {
  let resp;
  try {
    resp = await fetch(path, { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body || {}) });
  } catch (e) {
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
  if (!resp.ok || !data) throw new Error((data && data.error) || "That could not be done. Try again later.");
  return data;
}

async function loadMe() {
  const resp = await fetch("/auth/me", { credentials: "same-origin" }).catch(() => null);
  const data = resp ? await resp.json().catch(() => null) : null;
  S.me = null;
  S.down = "";
  if (resp && resp.ok && data) {
    S.me = data.me || null;
    S.admin = !!data.admin;
    S.google = data.google || null;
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

/** Runs a form's work, showing what went wrong in its .error line. */
function onSubmit(form, work) {
  const err = $(".error", form);
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    if (err) err.hidden = true;
    busy(form, true);
    try {
      await work(values(form), form);
    } catch (x) {
      if (!(x instanceof Halt) && err) {
        err.textContent = x.message;
        err.hidden = false;
        err.focus();
      }
    } finally {
      busy(form, false);
    }
  });
}

function dialog({ title, body, submit, left = "", work }) {
  const d = document.createElement("dialog");
  d.className = "dlg";
  d.setAttribute("aria-labelledby", "dlg-title");
  d.innerHTML = '<form method="dialog" novalidate><h2 id="dlg-title">' + esc(title) + "</h2>" + body +
    '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions">' + left +
    '<button type="button" class="btn" data-close>Cancel</button><button type="submit" class="btn primary">' + esc(submit) + "</button></div></form>";
  document.body.append(d);
  d.addEventListener("close", () => d.remove());
  $("[data-close]", d).addEventListener("click", () => d.close());
  onSubmit($("form", d), async (v, form) => {
    await work(v, form);
    d.close();
  });
  d.showModal();
  return d;
}

/** Asks before something that cannot be undone. */
function confirmFirst(title, label) {
  return new Promise((resolve) => {
    let yes = false;
    const d = dialog({ title, body: "", submit: label, work: async () => { yes = true; } });
    d.addEventListener("close", () => resolve(yes));
  });
}

const field = (label, control, hint) => '<label class="field"><span>' + esc(label) + (hint ? "<small>" + esc(hint) + "</small>" : "") + "</span>" + control + "</label>";
const options = (pairs, chosen) => pairs.map(([v, l]) => '<option value="' + esc(v) + '"' + (String(v) === String(chosen) ? " selected" : "") + ">" + esc(l) + "</option>").join("");
const checks = (legend, name, labels, chosen, cls = "") => '<fieldset class="checks ' + cls + '"><legend>' + esc(legend) + "</legend>" +
  Object.entries(labels).map(([v, l]) => '<label class="check"><input type="checkbox" data-many name="' + name + '" value="' + v + '"' +
    ((chosen || []).includes(v) ? " checked" : "") + "><span>" + esc(l) + "</span></label>").join("") + "</fieldset>";
const radios = (legend, name, labels, chosen) => '<fieldset class="checks"><legend>' + esc(legend) + "</legend>" +
  Object.entries(labels).map(([v, l]) => '<label class="check"><input type="radio" name="' + name + '" value="' + v + '"' +
    (v === chosen ? " checked" : "") + "><span>" + esc(l) + "</span></label>").join("") + "</fieldset>";

// ---- pieces shared by several pages ----

const person = (p) => (p ? '<a href="/members/' + esc(p.id) + '">' + esc(p.name || "A parent") + "</a>" : "");
const persons = (ps) => (ps || []).map(person).join(", ");
const gradeLine = (s) => esc(s.grade) + "th grade" + (PRONOUNS[s.pronouns] ? ", " + PRONOUNS[s.pronouns] : "");

/** What a sitter has done here: the sits booked through the site, then who stands behind them. */
function record(s) {
  const more = [];
  if (s.repeat > 0) more.push(s.repeat + " would hire again");
  if (s.recs > 0) more.push(plural(s.recs, "recommendation", "recommendations"));
  return "<p>" + (s.sits > 0 ? plural(s.sits, "sit", "sits") + " for " + plural(s.families, "family", "families") : "No sits here yet") + "</p>" +
    (more.length ? "<p>" + more.join(", ") + "</p>" : "");
}

function marks(s) {
  const out = [];
  if (s.paused) out.push('<li class="mark off">Paused</li>');
  if (s.hidden) out.push('<li class="mark off">Hidden by the admin</li>');
  if (s.known) out.push('<li class="mark known">You know this family</li>');
  if (s.parent && s.parent.verified) out.push('<li class="mark">Parent\'s ID checked</li>');
  return out.length ? '<ul class="marks">' + out.join("") + "</ul>" : "";
}

/**
 * A sitter as a tile. With a search behind it the price is for that many
 * kids, and the total when the search had both times.
 */
function tile(s, { hours = null, kids = 1, foot = "" } = {}) {
  const price = s.price != null ? s.price : priceFor(s, kids);
  const many = Number(kids) > 1 ? " for " + kids + " kids" : "";
  const cost = hours ? "<strong>$" + esc(Math.round(price * hours)) + "</strong> total<span>$" + esc(price) + " an hour" + many + ", " + fmtHours(hours) + "</span>"
    : "<strong>$" + esc(price) + "</strong> an hour" + many;
  return '<li class="tile"><div class="tile-art">' + art(s.picture) +
    (s.known ? '<span class="badge">You know this family</span>' : "") +
    '<span class="likes">' + esc(PICTURE[s.picture] || "") + "</span></div>" +
    '<h2><a href="/sitters/' + esc(s.id) + '">' + esc(s.first_name) + "</a><span>" + gradeLine(s) + "</span></h2>" +
    '<p class="tile-level">' + icon(LEVEL_ICON[s.level]) + esc(LEVEL[s.level]) + "</p>" +
    (s.helps && s.helps.length ? '<p class="tile-helps">' + esc(list(s.helps, HELPS)) + "</p>" : "") +
    '<div class="tile-stats">' + record(s) + "</div>" +
    (s.paused || s.hidden ? '<ul class="marks">' + (s.paused ? '<li class="mark off">Paused</li>' : "") + (s.hidden ? '<li class="mark off">Hidden by the admin</li>' : "") + "</ul>" : "") +
    '<p class="tile-price">' + cost + "</p>" + (foot ? '<p class="tile-foot">' + foot + "</p>" : "") + "</li>";
}

function reportButton(what) {
  return '<p class="block"><button type="button" class="linkish" data-report=\'' + esc(JSON.stringify(what)) + "'>Report a concern</button></p>";
}
function bindReport(root) {
  for (const b of $$("[data-report]", root)) {
    b.addEventListener("click", () => dialog({
      title: "Report a concern",
      body: field("What happened", '<textarea name="reason" maxlength="1000" required></textarea>', "Only the site's admin reads this."),
      submit: "Send report",
      work: async (v) => {
        await api("report", { ...JSON.parse(b.dataset.report), reason: v.reason });
        toast("Report sent to the admin");
      },
    }));
  }
}

// ---- signed out: a photograph with a card on it ----

const hero = (card) => '<div class="hero"><img src="/home.jpg" srcset="/home-small.jpg 900w, /home.jpg 1800w" sizes="(max-width: 759px) 100vw, 1200px" alt="" width="1800" height="1294">' +
  '<div class="hero-card">' + card + "</div></div>";

function homePage() {
  const step = S.signin;
  const form = step
    ? '<form id="code" novalidate><p>A link and a code are on their way to <strong>' + esc(step.email) + "</strong>, if that address has been invited.</p>" +
      '<div class="block">' + field("Code from the email", '<input type="text" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="12" required>') + "</div>" +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Sign in</button>' +
      '<button type="button" class="linkish" id="again">Use a different email</button></div></form>'
    : '<form id="start" novalidate>' + field("Email", '<input type="email" name="email" autocomplete="email" autocapitalize="none" spellcheck="false" enterkeyhint="send" required>') +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Email me a sign-in link</button></div></form>';
  return {
    title: "",
    html: hero("<h1>Student babysitters, through parents you know.</h1>" + form +
      '<p class="fine">Joining takes an invitation from a parent who is already here. <a href="/request-school">Ask to add your school</a></p>'),
    bind() {
      if (!step) {
        onSubmit($("#start"), async (v) => {
          if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v.email)) throw new Error("Enter your email address.");
          const { resp, data } = await send("/auth/start", { email: v.email });
          if (!resp.ok) throw new Error((data && data.error) || "That did not work. Try again in a minute.");
          S.signin = { email: v.email };
          render();
        });
        return;
      }
      $("#again").addEventListener("click", () => { S.signin = null; render(); });
      onSubmit($("#code"), async (v) => {
        const { resp, data } = await send("/auth/verify", { email: step.email, code: v.code });
        if (!resp.ok) throw new Error((data && data.error) || "That did not work. Try again in a minute.");
        await signedIn();
      });
      $("#code input").focus();
    },
  };
}

async function signedIn() {
  S.signin = null;
  await loadMe();
  let after = "/";
  try { after = sessionStorage.getItem("sbs_after") || "/"; sessionStorage.removeItem("sbs_after"); } catch (e) { /* private mode */ }
  go(after, true);
}

// The link in the email lands here. A button finishes it, because mail scanners open links.
function loginPage() {
  const hash = new URLSearchParams(location.search).get("token_hash") || "";
  history.replaceState(null, "", "/login");
  if (!hash) return homePage();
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

const STATES = "AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY".split(" ");
const schoolFields = (name = "school") => field("School", '<input type="text" name="' + name + '" maxlength="120" required>') +
  '<div class="row">' + field("City", '<input type="text" name="city" maxlength="80" autocomplete="address-level2" required>') +
  field("State", '<select name="state" autocomplete="address-level1" required><option value=""></option>' + options(STATES.map((s) => [s, s])) + "</select>") + "</div>";

function requestSchoolPage() {
  return {
    title: "Ask to add your school",
    html: hero('<a class="back" href="/">Sign in</a><h1>Ask to add your school</h1><form id="ask" novalidate>' +
      '<div class="row">' + field("Your name", '<input type="text" name="name" maxlength="80" autocomplete="name" required>') +
      field("Email", '<input type="email" name="email" autocomplete="email" autocapitalize="none" spellcheck="false" required>') + "</div>" +
      schoolFields() +
      '<div class="trap" aria-hidden="true"><label>Website <input type="text" name="website" tabindex="-1" autocomplete="off"></label></div>' +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Send request</button></div></form>'),
    bind() {
      onSubmit($("#ask"), async (v) => {
        const { resp, data } = await send("/auth/request", v);
        if (!resp.ok) throw new Error((data && data.error) || "That could not be sent. Try again later.");
        show({ title: "Request sent", html: hero("<h1>Request sent</h1><p class=\"block\">If it is approved, an invitation goes to " + esc(v.email) + '.</p><p class="block"><a href="/">Back to sign in</a></p>') });
      });
    },
  };
}

// ---- finding a sitter: the first page a parent sees ----

const QUERY = ["zip", "day", "start", "end", "kids"];

async function sittersPage() {
  const q = S.q;
  const url = new URLSearchParams(location.search);
  if (QUERY.some((k) => url.has(k))) for (const k of QUERY) q[k] = url.get(k) || (k === "kids" ? "1" : "");
  else if (!S.searched) q.zip = S.me.zip || "";
  S.searched = true;
  const d = await api("sitters", q);
  const all = d.sitters;
  const hours = d.hours;
  const schools = new Map();
  for (const s of all) for (const x of s.schools) schools.set(x.id, x);
  const mine = new Set(S.me.schools.map((x) => x.id));
  const schoolList = [...schools.values()].sort((a, b) => (mine.has(b.id) - mine.has(a.id)) || a.name.localeCompare(b.name));
  const f = S.f;
  if (f.school && !schools.has(f.school)) f.school = "";

  function pick() {
    return all.filter((s) => (!f.school || s.schools.some((x) => x.id === f.school)) &&
      (!f.grade || (f.grade === "middle" ? s.grade <= 8 : s.grade >= 9)) &&
      (!f.level || s.level === f.level) && (!f.helps || s.helps.includes(f.helps)) && (!f.known || s.known))
      .sort((a, b) => (b.here - a.here) || (b.known - a.known) || (b.sits - a.sits) || a.first_name.localeCompare(b.first_name));
  }
  function draw() {
    const rows = pick();
    const asked = [fmtSpan(q), Number(q.kids) > 1 ? q.kids + " kids" : "", q.zip ? "near " + q.zip : ""].filter(Boolean).join(", ");
    $("#tally-text").textContent = plural(rows.length, "sitter", "sitters") + (asked ? " for " + asked : "");
    $("#clear").hidden = !(f.school || f.grade || f.level || f.helps || f.known);
    $("#rows").innerHTML = rows.map((s) => tile(s, { hours, kids: q.kids })).join("");
    $("#none").hidden = rows.length > 0;
    $("#none").innerHTML = all.length ? "No sitters match these filters."
      : q.day || q.zip ? "No sitters fit that. Try another time or a ZIP code nearby."
      : 'No sitters are listed yet. <a href="/people">Invite a family you know</a>';
  }
  return {
    title: "Find a sitter",
    html: '<h1 class="sr">Find a sitter</h1><form class="search" id="search" role="search" aria-label="Find a sitter" novalidate>' +
      field("ZIP code", '<input type="text" name="zip" inputmode="numeric" maxlength="5" autocomplete="postal-code" value="' + esc(q.zip) + '">') +
      field("Date", '<input type="date" name="day" min="' + today() + '" value="' + esc(q.day) + '">') +
      field("From", '<input type="time" name="start" step="900" value="' + esc(q.start) + '">') +
      field("To", '<input type="time" name="end" step="900" value="' + esc(q.end) + '">') +
      field("Kids", '<select name="kids">' + options([1, 2, 3, 4, 5, 6].map((n) => [n, n]), q.kids) + "</select>") +
      '<button class="btn primary" type="submit">' + icon("sitters") + "Search</button></form>" +
      '<details class="more" id="more"><summary>Filters</summary><form class="filters" id="filters">' +
      field("Kind", '<select name="level"><option value="">Any kind</option>' + options(Object.entries(LEVEL), f.level) + "</select>") +
      field("Grade", '<select name="grade">' + options([["", "Any grade"], ["middle", "Middle school"], ["high", "High school"]], f.grade) + "</select>") +
      field("Helps with", '<select name="helps"><option value="">Anything</option>' + options(Object.entries(HELPS), f.helps) + "</select>") +
      field("Family's school", '<select name="school"><option value="">Any school</option>' + options(schoolList.map((x) => [x.id, x.name]), f.school) + "</select>") +
      '<label class="check"><input type="checkbox" name="known"' + (f.known ? " checked" : "") + "><span>Families I know</span></label></form></details>" +
      '<div class="tally"><p id="tally-text" role="status"></p><button type="button" class="linkish" id="clear" hidden>Clear filters</button></div>' +
      '<ul class="tiles" id="rows"></ul><p class="empty" id="none" hidden></p>',
    bind() {
      const search = $("#search");
      search.addEventListener("submit", (e) => {
        e.preventDefault();
        const v = values(search);
        if (v.zip && !/^\d{5}$/.test(v.zip)) return toast("Enter a 5 digit ZIP code.");
        if (v.start && v.end && !hoursBetween(v.start, v.end)) return toast("The end time has to be after the start.");
        const p = new URLSearchParams();
        for (const k of QUERY) if (v[k] && !(k === "kids" && v[k] === "1")) p.set(k, v[k]);
        Object.assign(q, { zip: v.zip, day: v.day, start: v.start, end: v.end, kids: v.kids });
        go("/sitters" + (p.toString() ? "?" + p : ""));
      });
      // Open where there is room for them, and wherever one is in use.
      $("#more").open = window.matchMedia("(min-width: 760px)").matches || !!(f.school || f.grade || f.level || f.helps || f.known);
      const filters = $("#filters");
      filters.addEventListener("change", () => { Object.assign(f, values(filters)); draw(); });
      filters.addEventListener("submit", (e) => e.preventDefault());
      $("#clear").addEventListener("click", () => { Object.assign(f, { level: "", grade: "", helps: "", school: "", known: false }); render(); });
      draw();
    },
  };
}

function askDialog(s) {
  const who = first(s.parent.name);
  const q = S.q;
  const kidsNow = Math.min(Number(q.kids) || 1, s.max_kids);
  const d = dialog({
    title: "Ask " + who + " about " + s.first_name,
    body: field("Date", '<input type="date" name="day" min="' + today() + '" value="' + esc(q.day) + '">') +
      '<div class="row">' + field("From", '<input type="time" name="start" step="900" value="' + esc(q.start) + '">') + field("To", '<input type="time" name="end" step="900" value="' + esc(q.end) + '">') + "</div>" +
      '<div class="row">' + field("Kids", '<select name="kids">' + options(Array.from({ length: s.max_kids }, (_, i) => [i + 1, i + 1]), kidsNow) + "</select>") +
      field("Their ages", '<input type="text" name="kid_ages" maxlength="80">') + "</div>" +
      '<p class="quote" id="quote" role="status"></p>' +
      (s.level === "sitter" ? '<label class="check"><input type="checkbox" name="parent_home"><span>An adult will be home</span></label>' : "") +
      field("Message to " + who, '<textarea name="note" maxlength="1000"></textarea>'),
    submit: "Send request",
    work: async (v) => {
      const r = await api("send_request", { ...v, sitter_id: s.id });
      toast("Request sent to " + who);
      go("/requests/" + r.id);
    },
  });
  const form = $("form", d);
  const quote = () => {
    const v = values(form);
    const price = priceFor(s, v.kids);
    const hours = hoursBetween(v.start, v.end);
    $("#quote", d).textContent = "$" + price + " an hour" + (Number(v.kids) > 1 ? " for " + v.kids + " kids" : "") +
      (hours ? ". " + fmtHours(hours) + " comes to $" + Math.round(price * hours) + "." : ".");
  };
  form.addEventListener("input", quote);
  quote();
}

/** Writes to another parent with no date asked for. what names a sitter of theirs, or their account. */
function messageDialog(what, parent) {
  const who = first(parent.name);
  dialog({
    title: "Message " + who,
    body: field("Message", '<textarea name="body" maxlength="2000" required></textarea>'),
    submit: "Send",
    work: async (v) => {
      if (!v.body) throw new Error("Write a message first.");
      const r = await api("message_parent", { ...what, body: v.body });
      go("/requests/" + r.id);
    },
  });
}

function recommendDialog(s, mine) {
  dialog({
    title: "Recommend " + s.first_name,
    body: field("How you know " + s.first_name, '<select name="relation">' + options(Object.entries(RELATION), mine ? mine.relation : "hired") + "</select>") +
      field("A few words", '<textarea name="note" maxlength="300">' + esc(mine ? mine.note : "") + "</textarea>", "Optional. Your name is shown with it."),
    submit: mine ? "Save" : "Recommend",
    left: mine ? '<button type="button" class="btn danger left" id="unrec">Remove</button>' : "",
    work: async (v) => {
      await api("recommend", { ...v, sitter_id: s.id });
      toast("Recommendation saved");
      render();
    },
  });
  const un = $("#unrec");
  if (un) un.addEventListener("click", async () => {
    await api("unrecommend", { sitter_id: s.id }).catch(() => {});
    un.closest("dialog").close();
    render();
  });
}

const relationSays = (r, name) => ({ hired: "hired " + name, friend: "family friend", neighbor: "neighbor", coach: "coach or teacher", other: "knows the family" }[r] || "");

async function sitterPage(id) {
  const { sitter: s } = await api("sitter", { id });
  const who = first(s.parent.name);
  const q = S.q;
  const mineRec = s.recommendations.find((r) => r.mine);
  const kids = Math.min(Number(q.kids) || 1, s.max_kids);
  const hours = hoursBetween(q.start, q.end);
  const price = priceFor(s, kids);
  const when = fmtSpan(q);
  const quote = when || kids > 1 ? '<p class="quote">' + esc([when, plural(kids, "kid", "kids")].filter(Boolean).join(", ")) +
    "<strong>$" + (hours ? esc(Math.round(price * hours)) + " total" : esc(price) + " an hour") + "</strong>" +
    (hours ? '<span class="sub small">$' + esc(price) + " an hour, " + fmtHours(hours) + "</span>" : "") + "</p>" : "";
  const cta = s.mine ? '<a class="btn" href="/family">Edit in My family</a>'
    : s.my_request ? '<a class="btn primary" href="/requests/' + esc(s.my_request) + '">Open your request</a>'
    : '<button type="button" class="btn primary" id="ask">Ask ' + esc(who) + " about " + esc(s.first_name) + "</button>";
  const write = s.mine ? "" : '<button type="button" class="btn" id="msg">Message ' + esc(who) + "</button>";
  return {
    title: s.first_name,
    html: '<a class="back" href="/sitters">Find a sitter</a><div class="profile"><div class="profile-head">' +
      '<div class="profile-art">' + art(s.picture) + '<span class="likes">' + esc(PICTURE[s.picture] || "") + "</span></div>" +
      '<div class="profile-name"><h1>' + esc(s.first_name) + "</h1><p>" + gradeLine(s) + "</p>" +
      '<p class="tile-level">' + icon(LEVEL_ICON[s.level]) + esc(LEVEL[s.level]) + "</p>" + marks(s) + "</div>" +
      '<dl class="numbers"><div><dt>Sits here</dt><dd>' + esc(s.sits) + "</dd></div><div><dt>Families</dt><dd>" + esc(s.families) + "</dd></div>" +
      "<div><dt>Would hire again</dt><dd>" + esc(s.repeat) + "</dd></div><div><dt>Recommendations</dt><dd>" + esc(s.recs) + "</dd></div></dl></div>" +
      '<div class="profile-body">' + (s.about ? '<p class="prose">' + esc(s.about) + "</p>" : "") +
      '<dl class="facts block">' +
      "<dt>Watches</dt><dd>" + esc(list(s.ages, AGES) || "Ask " + who) + "</dd>" +
      "<dt>At once</dt><dd>Up to " + plural(s.max_kids, "kid", "kids") + "</dd>" +
      "<dt>Available</dt><dd>" + esc(list(s.times, TIMES) || "Ask " + who) + "</dd>" +
      (s.helps.length ? "<dt>Helps with</dt><dd>" + esc(list(s.helps, HELPS)) + "</dd>" : "") +
      (s.skills ? "<dt>Skills</dt><dd>" + esc(s.skills) + "</dd>" : "") +
      (s.zips.length ? "<dt>ZIP codes</dt><dd>" + esc(s.zips.join(", ")) + "</dd>" : "") +
      "<dt>Training</dt><dd>" + esc(list(s.training, TRAINING) || "None listed") + (s.training.length ? '<span class="sub small"> as told by ' + esc(who) + "</span>" : "") + "</dd>" +
      "<dt>Getting home</dt><dd>" + (s.level === "with_adult" ? "With their parent" : s.needs_ride ? "Needs a ride" : "On their own") + "</dd></dl>" +
      '<section class="block"><h2>Recommended by</h2>' +
      (s.recommendations.length ? "<ul>" + s.recommendations.map((r) => '<li class="rec"><p><span class="names">' + person(r.author) + "</span>, " +
        esc(relationSays(r.relation, s.first_name)) + "</p>" + (r.note ? "<p>" + esc(r.note) + "</p>" : "") + '<p class="sub small">' + esc(fmtStamp(r.at)) + "</p></li>").join("") + "</ul>"
        : '<p class="sub">Nobody yet.</p>') +
      (s.mine ? "" : '<p class="block"><button type="button" class="btn" id="rec">' + (mineRec ? "Change your recommendation" : "Recommend " + esc(s.first_name)) + "</button></p>") +
      "</section></div>" +
      '<div class="profile-side"><div class="sticky"><div class="book"><p class="price"><strong>$' + esc(s.rate) + "</strong> an hour</p>" +
      '<p class="sub">' + (s.max_kids > 1 ? (s.rate_extra ? "For one kid. Each additional kid adds $" + esc(s.rate_extra) + "." : "For up to " + plural(s.max_kids, "kid", "kids") + ".") : "For one kid.") + "</p>" +
      quote + cta + write + "</div>" +
      '<section class="block"><h2>Family</h2><dl class="facts">' +
      '<dt>Parent</dt><dd class="names">' + person(s.parent) + "</dd>" +
      "<dt>Joined</dt><dd>" + esc(fmtMonth(s.since)) + "</dd>" +
      (s.invited_by.length ? '<dt>Invited by</dt><dd class="names">' + persons(s.invited_by) + "</dd>" : "") +
      (s.schools.length ? "<dt>Schools</dt><dd>" + esc(s.schools.map((x) => x.name).join(", ")) + "</dd>" : "") +
      "</dl>" + (s.mine ? "" : reportButton({ sitter_id: s.id })) + "</section></div></div></div>",
    bind() {
      const ask = $("#ask");
      if (ask) ask.addEventListener("click", () => askDialog(s));
      const msg = $("#msg");
      if (msg) msg.addEventListener("click", () => messageDialog({ sitter_id: s.id }, s.parent));
      const rec = $("#rec");
      if (rec) rec.addEventListener("click", () => recommendDialog(s, mineRec));
      bindReport(main);
    },
  };
}

// ---- requests ----

async function requestsPage() {
  const { requests } = await api("requests");
  const title = (r) => (r.status === "chat" ? r.other.name + (r.sitter ? ", about " + r.sitter : "") : r.sitter + (r.day ? " on " + fmtDay(r.day) : ""));
  return {
    title: "Messages",
    html: '<div class="head"><h1>Messages</h1></div>' + (requests.length ? '<ul class="threads">' + requests.map((r) =>
      '<li class="thread"><a href="/requests/' + esc(r.id) + '"><span class="thread-title">' + esc(title(r)) + "</span>" +
      '<span class="marks">' + (r.unread ? '<span class="mark new">New</span>' : "") + (r.status === "chat" ? "" : '<span class="mark ' + esc(r.status) + '">' + esc(STATUS[r.status]) + "</span>") + "</span>" +
      '<span class="thread-preview">' + (r.status === "chat" ? "" : (r.asked ? "You asked " : "From ") + esc(r.other.name) + (r.preview ? ". " : "")) + esc(r.preview || "") + "</span></a></li>").join("") + "</ul>"
      : '<p class="empty">Nothing yet. <a href="/sitters">Find a sitter</a></p>'),
  };
}

async function requestPage(id) {
  const d = await api("request", { id });
  const r = d.request;
  S.me.unread = d.unread;
  drawNav();
  const who = first(r.other.name);
  const open = r.status === "sent" || r.status === "accepted" || r.status === "chat";
  let status = "";
  if (r.status === "sent") {
    status = r.asked ? "<h2>Waiting for " + esc(who) + ' to answer</h2><div class="actions"><button type="button" class="btn" data-do="cancel">Cancel request</button></div>'
      : "<h2>" + esc(who) + ' is waiting for your answer</h2><div class="actions"><button type="button" class="btn primary" data-do="accept">Accept</button><button type="button" class="btn" data-do="decline">Decline</button></div>';
  } else if (r.status === "accepted") {
    status = "<h2>Accepted</h2><p>" + (r.phone ? esc(who) + '\'s phone: <a href="tel:' + esc(r.phone.replace(/[^0-9+]/g, "")) + '">' + esc(r.phone) + "</a>" : esc(who) + " has no phone number on file.") + "</p>" +
      '<div class="actions"><button type="button" class="btn" data-do="cancel">Cancel request</button></div>';
  } else {
    status = "<h2>" + esc(STATUS[r.status]) + "</h2>";
  }
  let feedback = "";
  if (r.status === "accepted" && r.asked && (!r.day || r.day <= today())) {
    feedback = '<section class="block"><h2>Would you hire ' + esc(r.sitter) + ' again?</h2><form id="feedback" novalidate>' +
      '<fieldset class="checks inline"><legend class="sr">Would you hire ' + esc(r.sitter) + " again?</legend>" +
      '<label class="check"><input type="radio" name="hire_again" value="true"' + (r.hire_again === true ? " checked" : "") + "><span>Yes</span></label>" +
      '<label class="check"><input type="radio" name="hire_again" value="false"' + (r.hire_again === false ? " checked" : "") + "><span>No</span></label></fieldset>" +
      field("Note to " + who, '<textarea name="note" maxlength="500">' + esc(r.feedback_note) + "</textarea>", "Only " + who + " sees your answer and this note. A yes adds to " + r.sitter + "'s count of families who would hire again.") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn" type="submit">Save</button></div></form></section>';
  } else if (!r.asked && r.hire_again !== null) {
    feedback = '<section class="block"><h2>From ' + esc(who) + "</h2><p>" + esc(who) + (r.hire_again ? " would hire " : " would not hire ") + esc(r.sitter) + " again.</p>" +
      (r.feedback_note ? '<p class="prose">' + esc(r.feedback_note) + "</p>" : "") + "</section>";
  }
  const when = fmtSpan(r);
  const hours = hoursBetween(r.start, r.end);
  const about = r.sitter_id ? '<a href="/sitters/' + esc(r.sitter_id) + '">' + esc(r.sitter) + "</a>" : esc(r.sitter);
  const left = r.status === "chat"
    ? '<h1 class="names">' + person(r.other) + "</h1>" + (r.sitter ? '<p class="sub names">About ' + about + "</p>" : "")
    : "<h1>" + about + "</h1>" +
      '<p class="sub names">' + (r.asked ? "You asked " : "") + person(r.other) + (r.asked ? "" : " asked") + "</p>" +
      '<dl class="facts block">' + (when ? "<dt>When</dt><dd>" + esc(when) + "</dd>" : "") +
      "<dt>Kids</dt><dd>" + esc(r.kids) + (r.kid_ages ? ", ages " + esc(r.kid_ages) : "") + "</dd>" +
      (r.rate != null ? "<dt>Rate</dt><dd>$" + esc(r.rate) + " an hour" + (hours ? ", $" + esc(Math.round(r.rate * hours)) + " for " + fmtHours(hours) : "") + "</dd>" : "") +
      (r.parent_home ? "<dt>First visit</dt><dd>An adult will be home</dd>" : "") + "</dl>" +
      '<div class="status block ' + esc(r.status) + '">' + status + "</div>" + feedback;
  return {
    title: r.status === "chat" ? r.other.name : r.sitter,
    html: '<a class="back" href="/requests">Messages</a><div class="split"><div>' + left +
      reportButton({ request_id: r.id, account_id: r.other.id }) + "</div>" +
      '<section class="panel"><h2>Messages</h2><div class="talk block" id="talk">' + (r.messages.length ? r.messages.map((m) =>
        '<p class="msg' + (m.mine ? " mine" : "") + '"><span class="sr">' + (m.mine ? "You" : esc(who)) + ": </span>" + esc(m.body) + "<small>" + esc(fmtStamp(m.at, true)) + "</small></p>").join("")
        : '<p class="sub">No messages yet.</p>') + "</div>" +
      (open ? '<form id="say" class="say" novalidate>' + field("Message", '<textarea name="body" maxlength="2000" required></textarea>') +
        '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Send</button></div></form>' : "") +
      "</section></div>",
    bind() {
      for (const b of $$("[data-do]")) {
        b.addEventListener("click", async () => {
          const what = b.dataset.do;
          if (what === "cancel" && !(await confirmFirst("Cancel this request?", "Cancel request"))) return;
          b.disabled = true;
          try {
            if (what === "cancel") await api("cancel_request", { id });
            else await api("decide_request", { id, accept: what === "accept" });
            toast(what === "accept" ? "Accepted" : what === "decline" ? "Declined" : "Canceled");
          } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
          render();
        });
      }
      const say = $("#say");
      if (say) onSubmit(say, async (v) => {
        if (!v.body) throw new Error("Write a message first.");
        await api("send_message", { id, body: v.body });
        await render();
        const box = $("#say textarea");
        if (box) box.focus();
      });
      const fb = $("#feedback");
      if (fb) onSubmit(fb, async (v) => {
        if (!v.hire_again) throw new Error("Choose yes or no.");
        await api("feedback", { id, hire_again: v.hire_again === "true", note: v.note });
        toast("Saved");
      });
      bindReport(main);
    },
  };
}

// ---- my family ----

function accountForm(schools, welcome) {
  const me = S.me;
  const chosen = new Map(me.schools.map((x) => [x.id, x]));
  const draw = () => {
    $("#my-schools").innerHTML = [...chosen.values()].map((x) => "<li><span>" + esc(x.name) + '<span class="sub">, ' + esc(x.city) + "</span></span>" +
      '<button type="button" class="linkish" data-drop="' + esc(x.id) + '">Remove<span class="sr"> ' + esc(x.name) + "</span></button></li>").join("");
    $("#add-school").innerHTML = '<option value="">Choose a school</option>' + options(schools.filter((x) => !chosen.has(x.id)).map((x) => [x.id, x.name + ", " + x.city]));
    for (const b of $$("[data-drop]")) b.addEventListener("click", () => { chosen.delete(b.dataset.drop); draw(); });
  };
  return {
    html: '<form id="account" novalidate><div class="row">' +
      field("Your name", '<input type="text" name="name" maxlength="80" autocomplete="name" required value="' + esc(me.name) + '">', "Other parents see your full name.") +
      field("Phone", '<input type="tel" name="phone" maxlength="30" autocomplete="tel" value="' + esc(me.phone) + '">', "Shared once a request is accepted.") +
      field("ZIP code", '<input type="text" name="zip" inputmode="numeric" maxlength="5" autocomplete="postal-code" value="' + esc(me.zip) + '">', "Where your searches start.") + "</div>" +
      '<div class="row"><div class="field"><span id="schools-label">Your kids\' schools</span><ul class="people" id="my-schools" aria-labelledby="schools-label"></ul></div>' +
      '<div class="field">' + field("Add a school", '<select id="add-school"></select>') +
      '<p><button type="button" class="linkish" id="no-school">My school is not listed</button></p></div></div>' +
      '<div class="row"><div class="field"><span>Email</span><p>' + esc(me.email) + "</p></div>" +
      '<label class="check"><input type="checkbox" name="notify"' + (me.notify ? " checked" : "") + "><span>Email me about requests and messages</span></label></div>" +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">' + (welcome ? "Continue" : "Save") + "</button></div></form>",
    bind() {
      draw();
      $("#add-school").addEventListener("change", (e) => {
        const x = schools.find((y) => y.id === e.target.value);
        if (x) { chosen.set(x.id, x); draw(); $("#add-school").focus(); }
      });
      $("#no-school").addEventListener("click", () => dialog({
        title: "Ask to add a school",
        body: schoolFields(),
        submit: "Send request",
        work: async (v) => { await api("school_request", v); toast("Sent to the admin"); },
      }));
      onSubmit($("#account"), async (v) => {
        if (!v.name) throw new Error("Enter your name.");
        const d = await api("update_account", { ...v, school_ids: [...chosen.keys()] });
        S.me = d.me;
        if (welcome) return go("/sitters", true);
        toast("Saved");
        drawNav();
      });
    },
  };
}

function sitterDialog(s) {
  const v = s || { first_name: "", pronouns: "", picture: "games", grade: 9, level: "helper", rate: "", rate_extra: 0, zips: S.me.zip ? [S.me.zip] : [],
    ages: [], max_kids: 2, training: [], times: [], helps: [], skills: "", needs_ride: false, about: "", paused: false };
  dialog({
    title: s ? "Edit " + s.first_name : "Add a sitter",
    body: '<div class="row">' + field("First name", '<input type="text" name="first_name" maxlength="40" required value="' + esc(v.first_name) + '">') +
      field("Grade", '<select name="grade">' + options([6, 7, 8, 9, 10, 11, 12].map((g) => [g, g + "th"]), v.grade) + "</select>") +
      field("Pronouns", '<select name="pronouns">' + options([["", "Not shown"]].concat(Object.entries(PRONOUNS)), v.pronouns) + "</select>") + "</div>" +
      '<fieldset class="checks pictures"><legend>Picture<small>What they like doing with kids. There are no photos.</small></legend>' +
      Object.entries(PICTURE).map(([k, l]) => '<label><input type="radio" name="picture" value="' + k + '"' + (k === v.picture ? " checked" : "") + ">" + art(k) + "<span>" + esc(l) + "</span></label>").join("") + "</fieldset>" +
      radios("Kind", "level", LEVEL_FORM, v.level) +
      '<div class="row">' + field("Dollars an hour, one kid", '<input type="number" name="rate" min="0" max="200" step="1" inputmode="numeric" required value="' + esc(v.rate) + '">') +
      field("Each additional kid adds", '<input type="number" name="rate_extra" min="0" max="50" step="1" inputmode="numeric" value="' + esc(v.rate_extra) + '">') +
      field("Most kids at once", '<select name="max_kids">' + options([1, 2, 3, 4, 5, 6].map((n) => [n, n]), v.max_kids) + "</select>") + "</div>" +
      field("ZIP codes they sit in", '<input type="text" name="zips" inputmode="numeric" value="' + esc(v.zips.join(", ")) + '">', "Separate with commas.") +
      checks("Ages they can watch", "ages", AGES, v.ages, "inline") +
      checks("Available", "times", TIMES, v.times, "inline") +
      checks("Can help with", "helps", HELPS, v.helps, "inline") +
      checks("Training", "training", TRAINING, v.training, "inline") +
      field("Skills", '<input type="text" name="skills" maxlength="200" value="' + esc(v.skills) + '">', "Such as lifeguard, plays piano, speaks Spanish.") +
      '<label class="check"><input type="checkbox" name="needs_ride"' + (v.needs_ride ? " checked" : "") + "><span>Needs a ride home</span></label>" +
      field("About", '<textarea name="about" maxlength="600">' + esc(v.about) + "</textarea>", "Experience, interests, anything a parent should know.") +
      (s ? '<label class="check"><input type="checkbox" name="paused"' + (v.paused ? " checked" : "") + "><span>Paused, so other families do not see this page</span></label>" : ""),
    submit: "Save",
    left: s ? '<button type="button" class="btn danger left" id="drop">Remove</button>' : "",
    work: async (f) => {
      if (!f.first_name) throw new Error("Enter the sitter's first name.");
      if (f.rate === "") throw new Error("Enter an hourly rate.");
      const zips = f.zips.split(/[\s,;]+/).filter(Boolean);
      if (zips.some((z) => !/^\d{5}$/.test(z))) throw new Error("Each ZIP code is 5 digits.");
      await api("save_sitter", { ...f, zips, rate_extra: f.rate_extra || "0", id: s ? s.id : undefined });
      toast("Saved");
      await loadMe();
      render();
    },
  });
  const drop = $("#drop");
  if (drop) drop.addEventListener("click", async () => {
    drop.closest("dialog").close();
    if (!(await confirmFirst("Remove " + s.first_name + "'s page?", "Remove"))) return;
    await api("remove_sitter", { id: s.id }).catch((x) => toast(x.message));
    await loadMe();
    render();
  });
}

async function familyPage() {
  const [fam, sch] = await Promise.all([api("family"), api("schools")]);
  const acct = accountForm(sch.schools, false);
  return {
    title: "My family",
    html: '<div class="head"><h1>My family</h1><button type="button" class="btn" id="out">Sign out</button></div><div class="split">' +
      '<section><div class="head"><h2>Sitters</h2><button type="button" class="btn primary" id="add">Add a sitter</button></div>' +
      (fam.sitters.length ? '<ul class="tiles">' + fam.sitters.map((s) => tile(s, { foot: '<button type="button" class="btn" data-edit="' + esc(s.id) + '">Edit<span class="sr"> ' + esc(s.first_name) + "</span></button>" })).join("") + "</ul>"
        : '<p class="panel">Add a page for a middle or high school student of yours who babysits. You keep the page and answer every request.</p>') +
      "</section>" +
      '<section><div class="head"><h2>You</h2></div>' + acct.html +
      (sch.pending.length ? '<div class="block"><h3>Schools you asked for</h3><ul class="people">' + sch.pending.map((q) => "<li>" + esc(q.school) + ", " + esc(q.city) + '<span class="mark wait">Waiting</span></li>').join("") + "</ul></div>" : "") +
      "</section></div>",
    bind() {
      acct.bind();
      $("#add").addEventListener("click", () => sitterDialog(null));
      for (const b of $$("[data-edit]")) b.addEventListener("click", () => sitterDialog(fam.sitters.find((s) => s.id === b.dataset.edit)));
      $("#out").addEventListener("click", async () => {
        await send("/auth/logout").catch(() => {});
        S.me = null;
        go("/", true);
      });
    },
  };
}

async function welcomePage() {
  if (S.me.welcomed) return go("/sitters", true);
  const sch = await api("schools");
  const acct = accountForm(sch.schools, true);
  return { title: "Welcome", html: '<div class="head"><h1>Welcome</h1></div>' + acct.html, bind: acct.bind };
}

// ---- people ----

async function hashEmail(email) {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email));
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * Finds which of these contacts are members. Only SHA-256 hashes of the
 * addresses leave the browser, so the site never learns who else is in
 * someone's contacts.
 */
async function checkContacts(contacts) {
  const seen = new Map();
  for (const c of contacts) {
    const email = String(c.email || "").trim().toLowerCase();
    if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) && email !== S.me.email && !seen.has(email)) seen.set(email, c.name || "");
    if (seen.size >= 5000) break;
  }
  const emails = [...seen.keys()];
  const hashes = await Promise.all(emails.map(hashEmail));
  const d = await api("match_contacts", { hashes });
  const hit = new Set(d.matches.map((m) => m.hash));
  return { total: emails.length, here: d.matches, rest: emails.filter((e, i) => !hit.has(hashes[i])).map((e) => ({ email: e, name: seen.get(e) })) };
}

function loadScript(src) {
  return new Promise((resolve, reject) => {
    const s = document.createElement("script");
    s.src = src;
    s.onload = resolve;
    s.onerror = () => reject(new Error("Google could not be reached."));
    document.head.append(s);
  });
}

// Reads the names and addresses in someone's Google contacts, in their own
// browser, with a token that is dropped as soon as the list is read.
async function googleContacts() {
  if (!(window.google && google.accounts && google.accounts.oauth2)) await loadScript("https://accounts.google.com/gsi/client");
  const token = await new Promise((resolve, reject) => {
    const client = google.accounts.oauth2.initTokenClient({
      client_id: S.google,
      scope: "https://www.googleapis.com/auth/contacts.readonly https://www.googleapis.com/auth/contacts.other.readonly",
      callback: (r) => (r && r.access_token ? resolve(r.access_token) : reject(new Error("Google did not share your contacts."))),
      error_callback: () => reject(new Error("Google did not share your contacts.")),
    });
    client.requestAccessToken();
  });
  const out = [];
  const read = async (url, key) => {
    let page = "";
    for (let i = 0; i < 10; i++) {
      const resp = await fetch(url + (page ? "&pageToken=" + encodeURIComponent(page) : ""), { headers: { Authorization: "Bearer " + token } });
      if (!resp.ok) break;
      const data = await resp.json();
      for (const p of data[key] || []) {
        const name = (p.names && p.names[0] && p.names[0].displayName) || "";
        for (const e of p.emailAddresses || []) out.push({ email: e.value, name });
      }
      page = data.nextPageToken || "";
      if (!page) break;
    }
  };
  try {
    await read("https://people.googleapis.com/v1/people/me/connections?personFields=names,emailAddresses&pageSize=1000", "connections");
    await read("https://people.googleapis.com/v1/otherContacts?readMask=names,emailAddresses&pageSize=1000", "otherContacts");
  } finally {
    google.accounts.oauth2.revoke(token, () => {});
  }
  return out;
}

async function peoplePage() {
  const d = await api("people");
  const row = (p) => '<li><span class="names">' + person(p) + "</span>" + (p.sitters ? '<span class="sub">' + plural(p.sitters, "sitter", "sitters") + "</span>" : "") + "</li>";
  function showFound(r) {
    $("#found").innerHTML = "<h3>" + (r.here.length ? plural(r.here.length, "person", "people") + " you know " + (r.here.length === 1 ? "is" : "are") + " here" : "Nobody from that list is here yet") + "</h3>" +
      (r.here.length ? '<ul class="people">' + r.here.map(row).join("") + "</ul>" : "") +
      (r.rest.length ? '<h3 class="block">Not here yet</h3><ul class="people">' + r.rest.slice(0, 100).map((c) => "<li><span>" + (c.name ? esc(c.name) + '<span class="sub">, ' + esc(c.email) + "</span>" : esc(c.email)) + "</span>" +
        '<button type="button" class="btn" data-invite="' + esc(c.email) + '" data-name="' + esc(c.name) + '">Invite</button></li>').join("") + "</ul>" : "");
    for (const b of $$("[data-invite]")) {
      b.addEventListener("click", async () => {
        b.disabled = true;
        try {
          await api("invite", { email: b.dataset.invite, name: b.dataset.name });
          b.textContent = "Invited";
        } catch (x) { if (!(x instanceof Halt)) { toast(x.message); b.disabled = false; } }
      });
    }
    $("#found").focus();
  }
  const lists = (d.known.length ? '<section><h2>People you know</h2><ul class="people block">' + d.known.map(row).join("") + "</ul></section>" : "") +
    (d.invited_by.length ? '<section class="block"><h2>Invited you</h2><ul class="people">' + d.invited_by.map(row).join("") + "</ul></section>" : "") +
    (d.invited.length ? '<section class="block"><h2>You invited</h2><ul class="people">' + d.invited.map((i) => "<li>" +
      (i.account_id ? '<span class="names">' + person({ id: i.account_id, name: i.name }) + "</span>" : "<span>" + esc(i.name || i.email) + (i.name ? '<span class="sub">, ' + esc(i.email) + "</span>" : "") + "</span>") +
      '<span class="mark ' + (i.account_id ? "accepted" : "wait") + '">' + (i.account_id ? "Joined" : "Not yet") + "</span></li>").join("") + "</ul></section>" : "");
  return {
    title: "People",
    html: '<div class="head"><h1>People</h1></div><div class="split"><div>' +
      '<section class="panel"><h2>Invite a parent</h2><form id="invite" class="block" novalidate><div class="row">' +
      field("Name", '<input type="text" name="name" maxlength="80" autocomplete="off" required>') +
      field("Email", '<input type="email" name="email" autocomplete="off" autocapitalize="none" spellcheck="false" required>') + "</div>" +
      '<p class="sub block">Your name stays on the page of everyone you invite.</p>' +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Send invitation</button></div></form></section>' +
      '<section class="block"><h2>Find people you know</h2><form id="paste" class="stack" novalidate>' +
      (S.google ? '<p><button type="button" class="btn" id="google">Check Google contacts</button></p>' : "") +
      field(S.google ? "Or paste email addresses" : "Paste email addresses", '<textarea name="emails" autocapitalize="none" spellcheck="false"></textarea>', "The addresses stay in your browser. Only a scrambled form of each is checked.") +
      '<p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn" type="submit">Check</button></div></form>' +
      '<div id="found" class="block" tabindex="-1"></div></section></div>' +
      "<div>" + (lists || '<p class="panel">People you invite, and people you already know here, show up on this side.</p>') + "</div></div>",
    bind() {
      onSubmit($("#invite"), async (v) => {
        if (!v.name) throw new Error("Enter their name.");
        const r = await api("invite", v);
        toast(r.member ? r.member.name + " is already here" : r.again ? "You already invited them" : "Invitation sent");
        render();
      });
      onSubmit($("#paste"), async (v) => {
        const found = v.emails.match(/[^\s<>,;:"'()]+@[^\s<>,;:"'()]+\.[^\s<>,;:"'()]+/g) || [];
        if (!found.length) throw new Error("Paste at least one email address.");
        showFound(await checkContacts(found.map((email) => ({ email }))));
      });
      const g = $("#google");
      if (g) g.addEventListener("click", async () => {
        g.disabled = true;
        try { showFound(await checkContacts(await googleContacts())); }
        catch (x) { if (!(x instanceof Halt)) toast(x.message); }
        g.disabled = false;
      });
    },
  };
}

async function memberPage(id) {
  const { member: m } = await api("member", { id });
  return {
    title: m.name,
    html: '<div class="head"><div><h1>' + esc(m.name) + '</h1><p class="sub">Joined ' + esc(fmtMonth(m.since)) + "</p>" +
      ((m.known || m.verified) ? '<ul class="marks">' + (m.known ? '<li class="mark known">You know this family</li>' : "") + (m.verified ? '<li class="mark">ID checked</li>' : "") + "</ul>" : "") + "</div>" +
      (m.me ? '<a class="btn" href="/family">Edit in My family</a>' : '<button type="button" class="btn primary" id="msg">Message ' + esc(first(m.name)) + "</button>") + "</div>" +
      '<div class="split wide-right"><div><dl class="facts">' + (m.invited_by.length ? '<dt>Invited by</dt><dd class="names">' + persons(m.invited_by) + "</dd>" : "") +
      (m.schools.length ? "<dt>Schools</dt><dd>" + esc(m.schools.map((x) => x.name).join(", ")) + "</dd>" : "") + "</dl>" +
      (m.me ? "" : reportButton({ account_id: m.id })) + "</div>" +
      "<section><h2>Sitters</h2>" + (m.sitters.length ? '<ul class="tiles block">' + m.sitters.map((s) => tile({ ...s, known: false })).join("") + "</ul>"
        : '<p class="sub block">None listed.</p>') + "</section></div>",
    bind() {
      const msg = $("#msg");
      if (msg) msg.addEventListener("click", () => messageDialog({ account_id: m.id }, m));
      bindReport(main);
    },
  };
}

// ---- admin ----

async function adminPage() {
  if (!S.admin) return notFound();
  const d = await api("admin_overview");
  const act = async (action, body, done) => {
    try { await api(action, body); toast(done); } catch (x) { if (!(x instanceof Halt)) toast(x.message); }
    render();
  };
  return {
    title: "Admin",
    html: '<div class="head"><h1>Admin</h1></div><div class="split">' +
      '<section><h2>School requests</h2>' + (d.school_requests.length ? d.school_requests.map((q) => '<div class="item"><p><strong>' + esc(q.school) + "</strong>, " + esc(q.city) + ", " + esc(q.state) + (q.district ? ", " + esc(q.district) : "") + "</p>" +
        '<p class="sub">' + esc(q.name) + ", " + esc(q.email) + (q.member ? "" : ", not a member") + "</p>" + (q.note ? "<p>" + esc(q.note) + "</p>" : "") +
        '<div class="actions"><button type="button" class="btn primary" data-school="' + esc(q.id) + '" data-ok="1">' + (q.member ? "Approve" : "Approve and invite") + '</button><button type="button" class="btn" data-school="' + esc(q.id) + '">Decline</button></div></div>').join("")
        : '<p class="sub">None waiting.</p>') + "</section>" +
      '<section><h2>Reports</h2>' + (d.reports.length ? d.reports.map((r) => '<div class="item"><p>' + esc(r.reason) + "</p>" +
        '<p class="sub names">From ' + person(r.reporter) + ", " + esc(fmtStamp(r.at, true)) + (r.sitter ? ". About " + esc(r.sitter.first_name) + ", whose parent is " + person(r.sitter.parent) : "") + (r.account ? ". About " + person(r.account) : "") + "</p>" +
        '<div class="actions">' + (r.sitter ? '<button type="button" class="btn" data-hide="' + esc(r.sitter.id) + '" data-on="' + (r.sitter.hidden ? "" : "1") + '">' + (r.sitter.hidden ? "Show " : "Hide ") + esc(r.sitter.first_name) + "</button>" : "") +
        '<button type="button" class="btn" data-close-report="' + esc(r.id) + '">Close</button></div></div>').join("") : '<p class="sub">None open.</p>') + "</section></div>" +
      '<section class="block"><h2>People</h2><div class="table-wrap"><table><thead><tr><th scope="col">Name</th><th scope="col">Email</th><th scope="col">Invited by</th><th scope="col">Sitters</th><th scope="col">Joined</th><th scope="col"><span class="sr">Actions</span></th></tr></thead><tbody>' +
      d.people.map((p) => '<tr><th scope="row" class="names">' + person(p) + (p.status === "suspended" ? ' <span class="mark off">Suspended</span>' : "") + (p.verified ? ' <span class="mark">ID checked</span>' : "") + "</th><td>" + esc(p.email) + "</td><td>" +
        esc(p.invited_by.map((x) => x.name).join(", ")) + "</td><td>" + esc(p.sitters) + "</td><td>" + esc(fmtStamp(p.at)) + '</td><td><div class="actions">' +
        (p.id === S.me.id ? "" : '<button type="button" class="btn" data-account="' + esc(p.id) + '" data-status="' + (p.status === "active" ? "suspended" : "active") + '">' + (p.status === "active" ? "Suspend" : "Restore") + '<span class="sr"> ' + esc(p.name) + "</span></button>") +
        '<button type="button" class="btn" data-account="' + esc(p.id) + '" data-verified="' + (p.verified ? "false" : "true") + '">' + (p.verified ? "Clear ID check" : "Mark ID checked") + '<span class="sr"> for ' + esc(p.name) + "</span></button></div></td></tr>").join("") + "</tbody></table></div></section>" +
      '<div class="split block"><section><h2>Schools</h2><ul class="people">' + d.schools.map((x) => "<li><span>" + esc(x.name) + '<span class="sub">, ' + esc(x.city) + ", " + esc(x.state) + (x.district ? ", " + esc(x.district) : "") + "</span></span>" +
        '<span class="sub">' + plural(x.families, "family", "families") + "</span></li>").join("") + "</ul></section>" +
      '<form id="school" class="panel" novalidate><h2>Add a school</h2><div class="block">' + schoolFields("name") + field("District", '<input type="text" name="district" maxlength="120">', "Optional") +
      '</div><p class="error" role="alert" tabindex="-1" hidden></p><div class="actions"><button class="btn primary" type="submit">Add school</button></div></form></div>',
    bind() {
      for (const b of $$("[data-school]")) b.addEventListener("click", () => act("admin_decide_school", { id: b.dataset.school, approve: !!b.dataset.ok }, b.dataset.ok ? "Approved" : "Declined"));
      for (const b of $$("[data-hide]")) b.addEventListener("click", () => act("admin_set_sitter", { id: b.dataset.hide, hidden: !!b.dataset.on }, b.dataset.on ? "Hidden" : "Shown"));
      for (const b of $$("[data-account]")) {
        b.addEventListener("click", async () => {
          if (b.dataset.status === "suspended" && !(await confirmFirst("Suspend this account?", "Suspend"))) return;
          act("admin_set_account", { id: b.dataset.account, status: b.dataset.status, verified: b.dataset.verified }, "Saved");
        });
      }
      for (const b of $$("[data-close-report]")) {
        b.addEventListener("click", () => dialog({
          title: "Close this report",
          body: field("What was done", '<textarea name="note" maxlength="1000"></textarea>', "Kept with the report."),
          submit: "Close report",
          work: async (v) => { await api("admin_close_report", { id: b.dataset.closeReport, note: v.note }); toast("Closed"); render(); },
        }));
      }
      onSubmit($("#school"), async (v) => { await api("admin_add_school", v); toast("Added"); render(); });
    },
  };
}

function notFound() {
  return { title: "Not found", html: '<div class="panel"><h1>That page is not here</h1><p class="block"><a href="/">Go to the start</a></p></div>' };
}

// ---- the frame ----

function drawNav() {
  const path = location.pathname;
  const signed = !!(S.me && S.me.welcomed);
  nav.hidden = !signed;
  document.body.classList.toggle("signed-in", signed);
  if (!signed) return;
  const items = [["sitters", "Find a sitter"], ["requests", "Messages"], ["family", "My family"], ["people", "People"]];
  if (S.admin) items.push(["admin", "Admin"]);
  nav.innerHTML = "<ul>" + items.map(([key, label]) => '<li><a href="/' + key + '"' + (path === "/" + key || path.startsWith("/" + key + "/") ? ' aria-current="page"' : "") + ">" +
    '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">' + ICON[key] + "</svg><span>" + label + "</span>" +
    (key === "requests" && S.me.unread ? '<span class="count">' + esc(S.me.unread) + '<span class="sr"> new</span></span>' : "") + "</a></li>").join("") + "</ul>";
}

function show(view) {
  document.title = view.title ? view.title + ", Student Babysitters" : "Student Babysitters";
  main.innerHTML = view.html;
  if (view.bind) view.bind();
}

const ROUTES = [
  [/^\/sitters$/, sittersPage], [new RegExp("^/sitters/" + ID + "$"), sitterPage],
  [/^\/requests$/, requestsPage], [new RegExp("^/requests/" + ID + "$"), requestPage],
  [/^\/family$/, familyPage], [/^\/welcome$/, welcomePage], [/^\/people$/, peoplePage],
  [new RegExp("^/members/" + ID + "$"), memberPage], [/^\/admin$/, adminPage],
];

async function render(firstLoad) {
  const mine = ++turn;
  const path = location.pathname.replace(/\/+$/, "") || "/";
  drawNav();
  let view;
  try {
    if (S.down) view = { title: "", html: '<p class="panel">' + esc(S.down) + "</p>" };
    else if (!S.me) {
      if (path === "/login") view = loginPage();
      else if (path === "/request-school") view = requestSchoolPage();
      else {
        if (path !== "/") { try { sessionStorage.setItem("sbs_after", path + location.search); } catch (e) { /* private mode */ } history.replaceState(null, "", "/"); }
        view = homePage();
      }
    } else if (!S.me.welcomed && path !== "/welcome") return go("/welcome", true);
    else if (path === "/" || path === "/login" || path === "/request-school") return go("/sitters", true);
    else {
      const hit = ROUTES.map(([re, fn]) => [path.match(re), fn]).find(([m]) => m);
      view = hit ? await hit[1](hit[0][1]) : notFound();
    }
  } catch (x) {
    if (x instanceof Halt) return;
    view = { title: "", html: '<div class="panel"><h1>That did not load</h1><p class="block">' + esc(x.message) + '</p><p class="block"><a href="/">Go to the start</a></p></div>' };
  }
  if (mine !== turn || !view) return;
  show(view);
  if (!firstLoad) { main.focus({ preventScroll: true }); window.scrollTo(0, 0); }
}

function go(path, replace) {
  if (replace) history.replaceState(null, "", path); else history.pushState(null, "", path);
  return render();
}

// Links to the site's own pages move without a reload.
document.addEventListener("click", (e) => {
  const a = e.target.closest && e.target.closest("a[href]");
  if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || a.target) return;
  const href = a.getAttribute("href");
  if (!href.startsWith("/") || href.startsWith("//")) return;
  e.preventDefault();
  go(href);
});
window.addEventListener("popstate", () => render());
$(".skip").addEventListener("click", (e) => { e.preventDefault(); main.focus(); });

loadMe().then(() => {
  document.body.classList.remove("is-loading");
  render(true);
});
})();

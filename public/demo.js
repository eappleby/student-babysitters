// Student Babysitters. The demo at /demo: the real pages, answered by this
// file in place of the server. app.js loads it only there, and sends it
// everything it would have sent the site.
//
// Every family here is made up, in a town that does not exist. Nothing
// leaves the browser and nothing is kept: a reload starts it over. Each
// answer has the shape the real one has, which tests/demo.test.mjs checks
// against the real functions.

(() => {
"use strict";

const pad = (n) => String(n).padStart(2, "0");
const ymd = (d) => d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
const dayFrom = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return ymd(d); };
const dow = (day) => { const [y, m, d] = day.split("-").map(Number); return new Date(y, m - 1, d).getDay(); };
const ago = (days, hours = 0) => new Date(Date.now() - days * 864e5 - hours * 36e5).toISOString();
const mins = (t) => { const [h, m] = t.split(":").map(Number); return h * 60 + m; };
const clock = (m) => pad(Math.floor(m / 60) % 24) + ":" + pad(m % 60);
// An end by 4 in the morning that is not after its start is the next day's.
const endOf = (start, end) => mins(end) + (end <= start && end <= "04:00" && start >= "06:00" ? 1440 : 0);
const copy = (x) => JSON.parse(JSON.stringify(x));
const sum = (who) => Object.values(who || {}).reduce((a, b) => a + (Number(b) || 0), 0);

// An id is a 4 letter prefix and 16 letters or digits, as on the site.
let made = 0;
const id = (kind, name) => kind + "_" + (name || "New" + (++made)).padEnd(16, "0");
class No extends Error { constructor(says, status = 400) { super(says); this.status = status; } }

// The demo asks no map. A house number and the start of a street are finished here, in a few towns, the way the site's list looks.
const TOWNS = ["Brooklyn, NY 11215", "Fairview, NY 10000", "Hoboken, NJ 07030", "Oakland, CA 94607"];
const STREET_ENDS = ["Street", "Avenue", "Road", "Lane", "Drive", "Court", "Place", "Boulevard", "Way", "Terrace"];
function addressesLike(text) {
  const [, number, rest] = text.split(",")[0].trim().match(/^(\d+[a-z]?)\s+(\S.*)$/i) || [];
  if (!rest) return [];
  const words = rest.split(/\s+/).map((w) => {
    const n = Number((w.match(/^(\d+)(s|st|n|nd|r|rd|t|th)?$/i) || [])[1] || 0);
    if (!n) return w[0].toUpperCase() + w.slice(1).toLowerCase();
    return n + (n % 100 > 10 && n % 100 < 14 ? "th" : ["th", "st", "nd", "rd"][n % 10] || "th");
  });
  const last = words.length > 1 ? words.at(-1).replace(".", "") : "";
  const end = last && STREET_ENDS.find((s) => s.startsWith(last) || { St: "Street", Rd: "Road", Ln: "Lane", Dr: "Drive", Ct: "Court", Pl: "Place", Blvd: "Boulevard" }[last] === s);
  const street = number + " " + (end ? words.slice(0, -1).concat(end) : words.concat("Street")).join(" ");
  const town = (text.split(",")[1] || "").trim().toLowerCase();
  return TOWNS.filter((t) => t.toLowerCase().startsWith(town)).map((t) => street + ", " + t);
}
// About how many miles away each family is.
const AWAY = { Zoe: 3, Asha: 0, June: 1, Nora: 0, Theo: 2, Eli: 1 };
const HOME = "24 Cedar Lane, Fairview, NY 10000";
const school = (name) => ({ id: id("schl", name.replace(/ /g, "").slice(0, 16)), city: "Fairview", name, state: "NY", kind: "school" });
const ELEMENTARY = school("Fairview Elementary");
const MIDDLE = school("Cedar Hill Middle School");
const HIGH = school("Lakeview High School");

const people = {};
const adult = (key, name, joined, schools) => { people[key] = { id: id("acct", key), name, phone: "555 555 01" + (10 + Object.keys(people).length), since: ago(joined), schools }; };
adult("Alex", "Alex Morgan", 120, [ELEMENTARY, MIDDLE]);
adult("Priya", "Priya Raman", 200, [ELEMENTARY]);
adult("Marcus", "Marcus Bell", 240, [MIDDLE, HIGH]);
adult("Leah", "Leah Novak", 260, [HIGH]);
adult("Tomas", "Tomas Rivera", 150, [MIDDLE]);
adult("Hannah", "Hannah Cole", 90, [ELEMENTARY, HIGH]);
adult("Joan", "Joan Whitaker", 75, [HIGH]);
adult("Wei", "Wei Zhang", 14, [MIDDLE, HIGH]);
people.Joan.initial = true;
adult("Grace", "Grace Kim", 9, [HIGH]);
const ME = people.Alex;
const KNOWN = new Set([people.Priya.id, people.Hannah.id]);
// How many parents at Alex's schools know each family, and the grades their kids are in at each school.
const PARENTS = { Priya: [ELEMENTARY, 12], Leah: [MIDDLE, 10], Marcus: [MIDDLE, 6] };
// Who says they know Alex, whether Alex has looked, and who said so after Alex did.
const SAYS = ["Tomas"];
const TOO = ["Hannah"];
let looked = false;
const GRADES = { Alex: { [ELEMENTARY.id]: [2], [MIDDLE.id]: [8] }, Priya: { [ELEMENTARY.id]: [2] }, Hannah: { [ELEMENTARY.id]: [1] }, Tomas: { [MIDDLE.id]: [7, 8] }, Wei: { [MIDDLE.id]: [8] }, Marcus: { [MIDDLE.id]: [6] } };
const keyOf = (a) => Object.keys(people).find((k) => people[k] === a);
// Parents known to both Alex and them.
const IN_COMMON = { Joan: 1, Wei: 2 };
const tieOf = (a) => ({ mutual: IN_COMMON[keyOf(a)] || 0, known: KNOWN.has(a.id), tapped: KNOWN.has(a.id), parents: PARENTS[keyOf(a)] ? { school: PARENTS[keyOf(a)][0].name, count: PARENTS[keyOf(a)][1] } : null,
  class: a === ME ? [] : ME.schools.flatMap((s) => ((GRADES[keyOf(a)] || {})[s.id] || []).filter((g) => (GRADES.Alex[s.id] || []).includes(g)).map((grade) => ({ school_id: s.id, school: s.name, grade }))) });
// Where Alex may know a family from.
const whyOf = (a) => {
  const [c] = tieOf(a).class;
  const at = ME.schools.find((s) => a.schools.includes(s));
  return { why: c ? "class" : at ? "school" : "", at: c ? c.school : at ? at.name : "", grade: c ? c.grade : null };
};
const saying = () => SAYS.map((k) => people[k]).filter((a) => !KNOWN.has(a.id) && !blocked.has(a.id));
// As on the site, a last name and the schools not shared stay back until the two families have something to do with each other.
const openTo = (a) => a === ME || KNOWN.has(a.id) || requests.some((r) => (r.from === ME && r.to === a && r.status === "accepted") || (r.from === a && r.to === ME));
// As on the site, a member sees whole names, but for a parent who shows a last initial until the two have something to do with each other.
const nameOf = (a) => (openTo(a) || !a.initial ? a.name : a.name.replace(/^(\S+).*\s(\S)\S*$/, "$1 $2."));
const schoolsOf = (a) => a.schools.filter((x) => openTo(a) || ME.schools.includes(x));
const personOf = (a) => ({ id: a.id, name: nameOf(a), newcomer: false });
const byId = (key) => Object.values(people).find((a) => a.id === key);

let stopped = false;
const me = { zip: "10000", new_year: false, role: "family", email: "alex@example.com", phone: ME.phone, start: null, mail_off: [], digest: ["daily"], initial_only: false, address: HOME, home: { street: "24 Cedar Lane", apt: "", city: "Fairview", state: "NY", zip: "10000" }, newcomer: false, located: true, welcomed: true, owner: true, agreed: true, with: "", partner: null, kids: [] };
const blocked = new Set();
// The house info Alex keeps, and what other families do.
let house = { contact: "Ruth next door, 555 555 0150", wifi: "Cedar Guest", wifi_password: "pancakes", health: "Sam is allergic to peanuts. The epinephrine pen is on top of the fridge.", routine: "Pasta at 6. Teeth, two books, lights out at 8.", other: "" };
const monthsOld = (k, day) => (Number(day.slice(0, 4)) - Number(k.born.slice(0, 4))) * 12 + Number(day.slice(5, 7)) - Number(k.born.slice(5, 7));
const groupOf = (k, day) => { const m = monthsOld(k, day); return m < 12 ? "infant" : m < 36 ? "toddler" : m < 60 ? "preschool" : m < 96 ? "school" : "older"; };
const bornAgo = (months) => { const d = new Date(); return ymd(new Date(d.getFullYear(), d.getMonth() - months, 1)).slice(0, 7); };
const goes = (s) => ({ id: s.id, name: s.name, city: s.city, kind: s.kind });
me.kids.push({ id: id("kidd", "Maya"), name: "Maya", born: bornAgo(163), usual: false, school: goes(MIDDLE), grade: 8 }, { id: id("kidd", "Sam"), name: "Sam", born: bornAgo(88), usual: true, school: goes(ELEMENTARY), grade: 2 }, { id: id("kidd", "Nico"), name: "Nico", born: bornAgo(52), usual: true, school: null, no_school: "none", grade: null });
// The schools Alex is known at: the kids', and any added beside them.
const others = new Set();
function kidSchools() {
  const at = [ELEMENTARY, MIDDLE, HIGH].filter((s) => me.kids.some((k) => k.school && k.school.id === s.id));
  GRADES.Alex = Object.fromEntries(at.map((s) => [s.id, me.kids.filter((k) => k.school && k.school.id === s.id && k.grade !== null).map((k) => k.grade)]));
  ME.schools = at.concat([ELEMENTARY, MIDDLE, HIGH].filter((s) => others.has(s.id) && !at.includes(s)));
}
const mySchools = () => copy(ME.schools.map((x) => ({ ...x, by_kid: !!GRADES.Alex[x.id], grades: GRADES.Alex[x.id] || [] })));
const kidsSay = (r) => {
  const some = me.kids.filter((k) => r.who[groupOf(k, r.day)]);
  const fits = some.length === r.kids && Object.entries(r.who).every(([g, n]) => some.filter((k) => groupOf(k, r.day) === g).length === n);
  return fits ? some.map((k) => { const m = monthsOld(k, r.day); return k.name + " (" + (m < 24 ? m + " months" : Math.floor(m / 12)) + ")"; }).join(", ") : "";
};
const THEIRS = { kids: "Sam (6), Ila (4)", contact: "Grandma Jo, 555 555 0163", wifi: "Orchard Guest", wifi_password: "marmalade", health: "", routine: "A snack at 4 is fine.", other: "Our cat hides. That is normal." };

const week = (school, friday, weekend) => ({ 0: weekend, 1: school, 2: school, 3: school, 4: school, 5: friday, 6: weekend });
const ALL_STEPS = ["name", "kind", "kids", "price", "area", "hours", "training", "about", "seen"];
const BLANK = { pronouns: "", avatar: "bear", color: "sky", parent_is: "parent", rate: null, rate_extra: 0, ages: [], max_kids: 2, max_hours: 4, training: [], training_on: {}, training_other: [],
  helps: [], skills: "", needs_ride: false, about: "", hours: {}, days: [], travel_miles: 1, zips: [], visible_to: "everyone", paused: false, hidden: false, draft: false, steps: ALL_STEPS, sits: 0, recs: [] };
const rec = (author, relation, days, note) => ({ id: id("reco"), author: people[author], relation, note, at: ago(days) });
const sitters = [
  { first_name: "Nora", parent: people.Leah, parent_is: "mom", pronouns: "she", grade: 11, level: "sitter", avatar: "rabbit", color: "butter", rate: 20, rate_extra: 4, max_kids: 3, max_hours: 8,
    ages: ["infant", "toddler", "preschool", "school", "older"], training: ["course", "cpr", "first_aid", "epinephrine"], training_on: { cpr: "2026-05-16", course: "2025-06-28" }, helps: ["bedtime", "dinner"], skills: "Drives, infant care",
    about: "Nora wants to be a pediatric nurse. She helps in the baby room at the community center and drives herself.", hours: week(["17:00", "22:00"], ["17:00", "23:30"], ["12:00", "23:30"]), sits: 14, off: 1,
    recs: [rec("Hannah", "hired", 8, "Nora handled our baby's bottle and nap without a single text to me."), rec("Tomas", "hired", 40, "Three kids, one dog, and everyone was asleep when we got home.")] },
  { first_name: "Theo", parent: people.Joan, parent_is: "grandmother", pronouns: "he", grade: 12, level: "sitter", avatar: "bear", color: "sky", rate: 22, rate_extra: 3, max_kids: 4, max_hours: 6,
    ages: ["toddler", "preschool", "school", "older"], training: ["course", "cpr", "first_aid"], training_other: [{ name: "Lifeguard", on: "2026-06-20" }], helps: ["homework", "bedtime", "dinner"], skills: "Lifeguard, swim team, good at math",
    about: "Theo has sat for the families on our street since 9th grade. He is a lifeguard in the summer and very hard to rattle.", hours: week(["17:30", "22:00"], ["17:00", "23:00"], ["10:00", "23:00"]), sits: 9,
    recs: [rec("Hannah", "neighbor", 20, "He grew up next door. Kind, on time, and my boys think he is a superhero.")] },
  { first_name: "Zoe", parent: people.Marcus, parent_is: "dad", pronouns: "she", grade: 9, level: "sitter", avatar: "owl", color: "lilac", rate: 16, rate_extra: 2, max_kids: 2, max_hours: 5, needs_ride: true,
    ages: ["preschool", "school", "older"], training: ["course", "cpr"], helps: ["homework", "bedtime"], skills: "Violin, speaks Spanish",
    about: "Zoe plays violin and is happy to help with homework and practice. She has watched her little brother since she was twelve.", hours: week(["17:00", "21:30"], ["17:00", "23:00"], ["12:00", "23:00"]), sits: 6,
    recs: [rec("Priya", "hired", 25, "Calm at bedtime, and she left the kitchen cleaner than she found it.")] },
  { first_name: "Eli", parent: people.Tomas, parent_is: "dad", pronouns: "he", grade: 8, level: "with_adult", avatar: "frog", color: "mint", rate: 12, rate_extra: 2, max_kids: 2, max_hours: 4,
    ages: ["toddler", "preschool", "school", "older"], training: ["cpr"], helps: ["homework"], skills: "Soccer, building sets",
    about: "Eli is the oldest of four and used to a busy house. For now I come along and stay in the next room.", hours: week(["15:30", "19:00"], ["15:30", "20:00"], ["09:00", "18:00"]), sits: 2, recs: [] },
  { first_name: "Asha", parent: people.Priya, parent_is: "mom", pronouns: "she", grade: 10, level: "sitter", avatar: "koala", color: "pink", rate: 18, rate_extra: 3, max_kids: 3, max_hours: 6, needs_ride: true,
    ages: ["infant", "toddler", "preschool", "school"], training: ["course", "first_aid"], helps: ["bedtime", "dinner"], skills: "Baking, art",
    about: "Asha runs the craft table at the elementary school fair every year. She is patient with little ones and strict about teeth.", hours: week(["16:30", "21:30"], ["16:30", "23:00"], ["11:00", "23:00"]), sits: 5,
    recs: [rec("Alex", "friend", 60, "We have known Asha since she was in kindergarten. My kids adore her.")] },
  { first_name: "June", parent: people.Wei, parent_is: "mom", pronouns: "", grade: 7, level: "helper", avatar: "penguin", color: "aqua", rate: 9, rate_extra: 1, max_kids: 2, max_hours: 3, needs_ride: true,
    ages: ["preschool", "school"], training: ["course"], helps: ["homework"], skills: "Piano, speaks Mandarin",
    about: "June just finished a babysitting course and would love to help while a parent works from home.", hours: week(["15:30", "18:00"], ["15:30", "18:00"], ["10:00", "16:00"]), recs: [] },
  // Grace has not said she knows Alex, so hers is a short tile.
  { first_name: "Ivy", parent: people.Grace, parent_is: "mom", pronouns: "she", grade: 9, level: "sitter", avatar: "cat", color: "sand", rate: 15, rate_extra: 2, max_kids: 2, max_hours: 4,
    ages: ["preschool", "school", "older"], training: ["course"], helps: ["homework"], skills: "", about: "Ivy babysits for two families on our block.", hours: week(["16:00", "20:00"], ["16:00", "22:00"], ["10:00", "22:00"]), sits: 3, recs: [] },
  { first_name: "Maya", parent: ME, parent_is: "mom", pronouns: "she", grade: 8, level: "helper", avatar: "fox", color: "peach", rate: 10, rate_extra: 2, max_kids: 2, max_hours: 3, travel_miles: 0.5, needs_ride: true,
    ages: ["preschool", "school"], training: ["course"], helps: ["homework"], skills: "Drawing and crafts",
    about: "Maya helps at the after-school art club and looks after her two younger cousins at family dinners. She likes board games and drawing.", hours: week(["15:30", "18:00"], ["15:30", "18:00"], ["10:00", "16:00"]), sits: 3,
    recs: [rec("Priya", "hired", 12, "Maya kept both of mine busy with a craft project while I worked upstairs. They asked when she is coming back.")] },
].map((s) => ({ ...copy(BLANK), ...s, id: id("sitr", s.first_name), kid_id: s.parent === ME ? me.kids[0].id : null }));
const find = (key) => { const s = sitters.find((x) => x.id === key); if (!s) throw new No("That is no longer here.", 404); return s; };
const mine = (key) => { const s = find(key); if (s.parent !== ME) throw new No("That is no longer here.", 404); return s; };
const named = (name) => sitters.find((s) => s.first_name === name);
const saved = new Set([named("Nora").id]);

// Each request is from one parent to a sitter's parent. seen is whether the visitor has read it.
const requests = [];
function ask(name, from, day, start, end, who, status, days, messages, more = {}) {
  const s = named(name);
  const r = { id: id("rqst"), sitter: s, from: people[from], to: s.parent, day, start, end, who, kids: sum(who), pets: {}, rate: s.rate + s.rate_extra * (sum(who) - 1), status, at: ago(days), parent_home: s.level === "helper",
    hire_again: null, sit_again: null, seen: true, change: null, series: null, address: from === "Alex" ? HOME : "61 Orchard Street, Fairview",
    messages: messages.map(([by, when, body]) => ({ id: id("mesg"), by: people[by], at: ago(when), body })), ...more };
  r.last = r.messages.length ? r.messages[r.messages.length - 1].at : r.at;
  requests.push(r);
}
const saturday = (after) => { let n = after; while (dow(dayFrom(n)) !== 6) n++; return dayFrom(n); };
const weekday = (after) => { let n = after; while ([0, 5, 6].includes(dow(dayFrom(n)))) n++; return dayFrom(n); };
ask("Maya", "Hannah", weekday(3), "15:30", "17:30", { school: 1 }, "sent", 0.1, [["Hannah", 0.1, "Hi Alex! Could Maya come play with Sam after school while I finish some work? I will be home the whole time."]], { seen: false });
ask("Maya", "Grace", saturday(10), "11:00", "14:00", { school: 1 }, "sent", 0.6, [["Grace", 0.6, "Hi, I'm Grace. We moved here this month and have a daughter who is 6. We would love to meet you both first."]], { stranger: true, with_adult: false, seen: false });
ask("Zoe", "Alex", saturday(4), "18:00", "21:30", { preschool: 1, school: 1 }, "accepted", 3, [["Alex", 3, "Hi Marcus, we have a dinner on Saturday. Is Zoe free?"], ["Marcus", 2.9, "She is, and she is excited. I will drop her off a little before 6."], ["Alex", 2.8, "Great. I will drive her home."]], { pets: { medium_dog: 1 } });
ask("Nora", "Alex", dayFrom(-6), "18:00", "22:00", { preschool: 1, school: 1 }, "accepted", 12, [["Alex", 12, "Could Nora do bedtime for our two?"], ["Leah", 11, "Yes! She will drive herself over."]]);
ask("Asha", "Alex", dayFrom(-27), "17:30", "21:00", { preschool: 1, school: 1 }, "accepted", 33, [["Alex", 33, "Is Asha around for our anniversary dinner?"], ["Priya", 32, "She would love to."]], { hire_again: true, sit_again: true });
ask("Maya", "Priya", dayFrom(-13), "15:30", "17:30", { preschool: 1, school: 1 }, "accepted", 18, [["Priya", 18, "Would Maya like to come over after school next week?"], ["Alex", 17, "Yes. She can walk over with yours."]], { hire_again: true });

// ---- what the pages are told ----

const byNew = (a, b) => b.at.localeCompare(a.at);
// How many parents at Alex's schools hired each.
const HIRED = { Nora: 4 };
// What the families who ask Alex have booked before.
const PAST = { Hannah: { hired: 5, sitters: 3, canceled: 0 }, Priya: { hired: 2, sitters: 1, canceled: 0 } };
function card(s) {
  const recs = [...s.recs].sort(byNew);
  return copy({ id: s.id, ages: s.ages, mine: s.parent === ME, rate: s.rate, recs: recs.length, sits: s.sits, about: s.about, color: s.color, draft: s.draft, grade: s.grade, helps: s.helps, known: KNOWN.has(s.parent.id), tie: tieOf(s.parent), level: s.level,
    saved: saved.has(s.id), avatar: s.avatar, hidden: s.hidden, parent: personOf(s.parent), second: s.second || "", paused: s.paused, skills: s.skills,
    schools: schoolsOf(s.parent), max_kids: s.max_kids, pronouns: s.pronouns, training: s.training, max_hours: s.max_hours, parent_is: s.parent_is, first_name: s.first_name, needs_ride: s.needs_ride,
    rate_extra: s.rate_extra, training_on: s.training_on, training_other: s.training_other, hired_at: HIRED[s.first_name] ? { school: MIDDLE.name, count: HIRED[s.first_name] } : null });
}
// Alex sees the whole page of a student whose parent said they know Alex, invited Alex, or has a booking with Alex.
const KNOW_ALEX = new Set(["Priya", "Hannah", "Tomas", "Wei", "Joan"].map((k) => people[k].id));
const sees = (s) => s.parent === ME || KNOW_ALEX.has(s.parent.id) || requests.some((r) => r.sitter === s && r.from === ME && (!r.stranger || r.status === "accepted"));
/** A student as Alex may know them in a request of Alex's. */
const calledIn = (r) => (!r.stranger || sees(r.sitter) ? r.sitter.first_name : "the " + r.sitter.grade + "th grader");
/** Whether the parent of a student Alex asked about is not named yet. They are once they write or say yes. */
const hidden = (r) => !!r.stranger && !sees(r.sitter) && !requests.some((x) => x.sitter === r.sitter && x.from === ME && x.messages.some((m) => m.by !== ME));
const NO_TIE = { known: false, tapped: false, class: [], parents: null, mutual: 0 };
const brief = (s) => copy({ id: s.id, limited: true, mine: false, avatar: s.avatar, color: s.color, grade: s.grade, level: s.level, rate: s.rate, rate_extra: s.rate_extra, ages: s.ages, max_kids: s.max_kids, max_hours: s.max_hours, training: s.training, helps: s.helps,
  my_request: (requests.find((r) => r.sitter === s && r.from === ME && r.status === "sent") || { id: null }).id,
  sits: s.sits, tie: NO_TIE, hired_at: null });
const shown = (s) => (sees(s) ? card(s) : brief(s));
/** The stretches of a date a sitter is free, with accepted sits taken out. but is a request to leave in. */
function spans(s, day, but) {
  const x = s.days.find((d) => d.day === day);
  const w = x ? (x.off ? null : [x.start, x.end]) : s.hours[dow(day)];
  let open = w ? [[mins(w[0]), endOf(w[0], w[1])]] : [];
  for (const r of requests) if (r !== but && r.sitter === s && r.status === "accepted" && r.day === day) {
    const [a, b] = [mins(r.start), endOf(r.start, r.end)];
    open = open.flatMap(([x, y]) => (b <= x || a >= y ? [[x, y]] : [[x, a], [b, y]])).filter(([x, y]) => y - x >= 30);
  }
  return open.map(([x, y]) => [clock(x), clock(y)]);
}
/** The stretch that holds these times, or the first when none were given. */
const free = (s, day, start, end, but) => spans(s, day, but).find(([a, b]) => !start || !end || (start >= a && endOf(start, end) <= endOf(a, b))) || null;
// Sits asked for together have one conversation, on the first of them.
const talk = (r) => (r.series ? requests.find((x) => x.id === r.series) : r);
const together = (r) => (r.series ? requests.filter((x) => x.series === r.series).sort((a, b) => a.day.localeCompare(b.day)) : [r]);
/** The list of requests, where sits asked for together are one line until each is past. */
function lines() {
  const seen = new Map();
  for (const r of [...requests].sort((a, b) => talk(b).last.localeCompare(talk(a).last) || String(a.day).localeCompare(String(b.day)))) {
    const key = r.series && !(r.status === "accepted" && r.day < dayFrom(0)) ? r.series + r.status : r.id;
    if (seen.has(key)) seen.get(key).more++; else seen.set(key, { ...r, more: 0 });
  }
  return [...seen.values()];
}
requests[0].unheard = true;
const isOver = (r) => r.day < dayFrom(0);
const other = (r) => (r.from === ME ? r.to : r.from);
const needs = (r) => !isOver(r) && ((r.to === ME && r.status === "sent") || (r.change && r.change.by !== ME));
const unread = () => ({ notices: looked ? 0 : notices().length, bookings: new Set(requests.filter((r) => r.status !== "chat" && (!talk(r).seen || needs(r))).map((r) => talk(r))).size, messages: new Set(requests.filter((r) => r.unheard).map(other)).size });
/** Every message in these requests, with the request each was written on. */
const written = (some) => some.flatMap((r) => r.messages.map((m, i) => ({ ...m, r, opens: i === 0 }))).sort(byNew).reverse();
/** The requests in one conversation: with a parent, or about a student whose parent is not named yet. */
const withWhom = (a) => requests.filter((r) => (hidden(r) ? r.sitter : other(r)) === a);
const parties = (r) => ({ asked: r.from === ME, other: hidden(r) ? { id: null, key: r.sitter.id, name: calledIn(r) + "'s parent", newcomer: false } : personOf(other(r)) });
const faceOf = (r) => (r.sitter ? { sitter: calledIn(r), sitter_id: r.sitter.id, avatar: r.sitter.avatar, color: r.sitter.color } : { sitter: "", sitter_id: null, avatar: null, color: null });
const mineRequest = (key) => { const r = requests.find((x) => x.id === key); if (!r) throw new No("That is no longer here.", 404); return r; };
function say(r, by, body) {
  const m = { id: id("mesg"), by, at: new Date().toISOString(), body };
  r.messages.push(m);
  r.last = m.at;
  r.unheard = by !== ME;
}

/** What there has been between Alex and a parent, the newest first. */
function activityWith(a) {
  if (a === ME || blocked.has(a.id)) return [];
  const line = (kind, at, sitter = null, booking = null) => ({ kind, at, sitter: sitter && { id: sitter.id, name: sitter.first_name }, booking });
  const out = [];
  if (saying().includes(a)) out.push(line("says", ago(1)));
  if (TOO.includes(keyOf(a))) out.push(line("says", ago(3)));
  if (a === people.Hannah) out.push(line("invited", ago(92)));
  else if (a === people.Priya) out.push(line("invited_by", ago(120)));
  else if (KNOWN.has(a.id)) out.push(line("said", ago(60)));
  for (const s of sitters) for (const r of s.recs) {
    if (s.parent === ME && r.author === a) out.push(line("referral", r.at, s));
    if (s.parent === a && r.author === ME) out.push(line("referred", r.at, s));
  }
  for (const r of requests) if (r.day && other(r) === a && !hidden(r)) out.push(line("booking", new Date(r.day + "T" + r.start).toISOString(), null,
    { id: r.id, asked: r.from === ME, sitter: calledIn(r), avatar: r.sitter ? r.sitter.avatar : null, color: r.sitter ? r.sitter.color : null, day: r.day, start: r.start, end: r.end, status: r.status, change: r.change ? (r.change.by === ME ? "mine" : "theirs") : null }));
  return out.sort(byNew);
}
// What sitters' parents wrote about the families they babysat for.
let familyRecs = [
  { id: id("frec"), to: people.Hannah, author: people.Leah, note: "Our daughter loves going there. Their son was fed and ready to play, and Hannah was home right when she said.", at: ago(20) },
  { id: id("frec"), to: people.Hannah, author: people.Marcus, note: "Easy to plan with, and she showed our daughter where everything was.", at: ago(64) },
  { id: id("frec"), to: ME, author: people.Leah, note: "Their boys are fun to watch, and the bedtime notes were a big help.", at: ago(5) },
];
let droppedFamilyRecs = 0;
const recsOf = (a) => ({ list: familyRecs.filter((r) => r.to === a).sort(byNew).map((r) => ({ id: r.id, author: personOf(r.author), note: r.note, at: r.at })), dropped: a === ME ? droppedFamilyRecs : 0 });
const myRecOf = (a) => familyRecs.find((r) => r.to === a && r.author === ME);
/** What is on Alex's Notifications page. */
const notices = () => {
  const line = (kind, a, days, sitter = null) => ({ kind, at: ago(days), new: !looked, person: { ...personOf(a), tie: tieOf(a), ...whyOf(a) }, sitter });
  return [...saying().map((a) => line("says", a, 1)), ...TOO.map((k) => line("too", people[k], 3))];
};
const RANK = ["class", "school", ""];
const mayKnow = (a) => ({ ...personOf(a), second: "", tie: tieOf(a), common: IN_COMMON[keyOf(a)] || 0, ...whyOf(a) });
const notHere = () => { throw new No("Nothing is sent from the demo. Join to use this."); };
const HANDLE = {
  sitters(p) {
    const kids = Math.max(1, Number(p.kids) || 1);
    const hours = p.start && p.end ? (endOf(p.start, p.end) - mins(p.start)) / 60 : null;
    if (hours !== null && hours <= 0) throw new No("Choose a date, a start and a later end.");
    const rows = sitters.filter((s) => {
      if (s.draft || s.paused || blocked.has(s.parent.id)) return false;
      if (p.saved) return saved.has(s.id);
      if (s.parent === ME || kids > s.max_kids || (p.ages || []).some((a) => !s.ages.includes(a))) return false;
      if (hours !== null && hours > s.max_hours) return false;
      return !p.day || !sees(s) || !!free(s, p.day, p.start, p.end);
    });
    return { hours, unread: unread(), sitters: rows.map((s) => {
      const price = s.rate + s.rate_extra * (kids - 1);
      return { ...shown(s), away: s.parent === ME ? null : AWAY[s.first_name] ?? 1, price, total: hours === null ? null : Math.round(price * hours) };
    }) };
  },
  sitter(p) {
    const s = find(p.id);
    if (blocked.has(s.parent.id)) throw new No("That is no longer here.", 404);
    if (!sees(s)) return { sitter: { ...brief(s), away: AWAY[s.first_name] ?? 1 } };
    const calendar = [];
    for (let n = 0; n <= 92; n++) { const day = dayFrom(n); const w = spans(s, day); if (w.length) calendar.push({ day, start: w[0][0], end: w[w.length - 1][1], spans: w }); }
    const asked = requests.filter((r) => r.sitter === s && r.from === ME);
    const ahead = asked.filter((r) => r.status === "sent" || (r.status === "accepted" && r.day >= dayFrom(0))).pop();
    const hired = asked.filter((r) => r.status === "accepted" && r.day <= dayFrom(0)).length;
    return { sitter: { ...card(s), since: s.parent.since, hired, in_area: p.where ? true : null, ride: p.where && s.needs_ride && s.parent !== ME ? AWAY[s.first_name] ?? 1 : null, calendar, may_refer: s.parent !== ME && (hired > 0 || KNOWN.has(s.parent.id)), my_request: ahead ? ahead.id : null,
      dropped: s.dropped || 0, canceled: s.off || 0,
      recommendations: [...s.recs].sort(byNew).map((r) => ({ id: r.id, author: personOf(r.author), relation: r.relation, note: r.note, at: r.at, mine: r.author === ME })) } };
  },
  save(p) { find(p.sitter_id); saved[p.on ? "add" : "delete"](p.sitter_id); return { saved: !!p.on }; },
  requests: () => ({ requests: lines().filter((r) => r.status !== "chat").map((r) => ({ id: r.id, ...faceOf(r), ...parties(r), day: r.day, start: r.start, end: r.end, status: r.status, more: r.more,
    change: r.change ? (r.change.by === ME ? "mine" : "theirs") : null, unread: !talk(r).seen })) }),
  request(p) {
    const r = mineRequest(p.id);
    const t = talk(r);
    t.seen = true;
    // What came with the request is shown here. Anything written after it is read in Messages.
    if (t.messages.length < 2) t.unheard = false;
    const who = parties(r);
    return { unread: unread(), request: { id: r.id, ...faceOf(r), ...who, day: r.day, start: r.start, end: r.end, who: r.who, kids: r.kids, pets: r.pets, rate: r.rate, status: r.status, phone: r.status === "accepted" ? other(r).phone : null, second: null,
      note: t.messages.length && t.messages[0].by === t.from ? t.messages[0].body : "", ride: r.sitter && r.sitter.needs_ride && r.from === ME && r.address === HOME ? AWAY[r.sitter.first_name] ?? 1 : null, needs_ride: r.sitter ? r.sitter.needs_ride : null, level: r.sitter ? r.sitter.level : null,
      blocked: blocked.has(who.other.id), writable: ["sent", "accepted"].includes(r.status) && !blocked.has(who.other.id), change: r.change ? { mine: r.change.by === ME, day: r.change.day, start: r.change.start, end: r.change.end, until: r.change.until } : null,
      tie: { ...(hidden(r) ? NO_TIE : tieOf(other(r))), says: r.from !== ME && saying().includes(other(r)) }, area: "Fairview, NY", sit: r.day && (r.from === ME || (r.status === "accepted" && r.day >= dayFrom(-1))) ? { address: r.address, house: copy(r.from === ME ? { ...house, kids: kidsSay(r) } : { ...THEIRS, kids: THEIRS.kids.split(", ").slice(0, r.kids).join(", ") }) } : null, stranger: !!r.stranger, with_adult: !!r.with_adult, said_along: !!r.said_along, first: !requests.some((x) => x !== r && x.from === r.from && x.sitter === r.sitter && x.status === "accepted"), usual: r.to === ME && r.status === "sent" ? !!free(r.sitter, r.day, r.start, r.end, r) : null,
      about: r.to === ME ? { since: r.from.since, ...(PAST[r.from.name.split(" ")[0]] || { canceled: 0, hired: 0, sitters: 0 }), schools: ME.schools.filter((x) => r.from.schools.includes(x)).map((x) => x.name) } : null, dates: r.series ? together(r).map((x) => ({ id: x.id, day: x.day, start: x.start, end: x.end, status: x.status })) : [], parent_is: r.sitter && who.asked && sees(r.sitter) ? r.sitter.parent_is : null, hire_again: r.hire_again, sit_again: r.sit_again, parent_home: r.parent_home,
      review: r.from === ME && r.sitter ? copy(r.sitter.recs.filter((x) => x.author === ME).map((x) => ({ relation: x.relation, note: x.note }))[0] || null) : null,
      referrals: r.to === ME && ["sent", "accepted"].includes(r.status) && !isOver(r) ? recsOf(r.from) : null, my_referral: r.to === ME ? (myRecOf(r.from) || { note: null }).note : null, may_refer: r.to === ME && r.status === "accepted" && isOver(r),
      may_review: r.from === ME && !!r.sitter && !r.sitter.recs.some((x) => x.author === ME) } };
  },
  send_request(p) {
    const s = find(p.sitter_id);
    const kids = sum(p.who);
    const stranger = !sees(s);
    if (stranger && requests.some((r) => r.sitter === s && r.from === ME && r.status === "sent")) throw new No("You already asked this family. Message them instead.");
    if (!stranger && !free(s, p.day, p.start, p.end)) throw new No("They are not free then. Their calendar shows when they are.");
    const now = new Date().toISOString();
    const skipped = [];
    const all = [];
    const [y, m, d] = p.day.split("-").map(Number);
    for (let n = 0; n < Math.max(1, Number(p.repeat) || 1); n++) {
      const day = ymd(new Date(y, m - 1, d + 7 * n));
      if (stranger || free(s, day, p.start, p.end)) all.push({ id: id("rqst"), stranger, with_adult: stranger && s.level === "with_adult", sitter: s, from: ME, to: s.parent, day, start: p.start, end: p.end, who: copy(p.who), kids, pets: copy(p.pets || {}), rate: s.rate + s.rate_extra * (kids - 1), status: "sent", at: now, last: now,
      parent_home: s.level === "helper" || !!p.parent_home, hire_again: null, sit_again: null, seen: true, address: p.address || HOME, change: null, series: null, messages: [] });
      else skipped.push(day);
    }
    const r = all[0];
    if (all.length > 1) for (const x of all) x.series = r.id;
    requests.push(...all);
    if (p.note) say(r, ME, p.note);
    // Nobody is there to answer, so the made up parent says yes after a moment.
    setTimeout(() => {
      if (r.status !== "sent") return;
      for (const x of all) if (x.status === "sent") Object.assign(x, { status: "accepted", with_adult: x.stranger });
      r.seen = false;
      say(r, s.parent, "Yes, " + s.first_name + " can do it. " + (r.with_adult ? "I will come along." : "See you then!"));
      document.dispatchEvent(new CustomEvent("demo", { detail: r.id }));
    }, 5000);
    return { id: r.id, skipped };
  },
  message_parent(p) {
    const s = p.sitter_id ? find(p.sitter_id) : null;
    const to = s ? s.parent : byId(p.account_id);
    if (!to || to === ME) throw new No("That is no longer here.", 404);
    let r = requests.find((x) => x.status === "chat" && x.to === to && x.sitter === s);
    if (!r) {
      r = { id: id("rqst"), sitter: s, from: ME, to, day: null, start: null, end: null, who: {}, kids: 0, pets: null, rate: null, status: "chat", change: null, series: null, stranger: !!s && !sees(s), address: "", at: new Date().toISOString(), parent_home: null, hire_again: null, sit_again: null, messages: [] };
      requests.push(r);
    }
    say(r, ME, p.body);
    return { id: r.id, with: hidden(r) ? s.id : to.id };
  },
  send_message(p) {
    const r = requests.filter((x) => (p.thread ? x.from === ME && x.sitter && x.sitter.id === p.thread : other(x).id === p.account_id && !hidden(x)) && ["sent", "accepted", "chat"].includes(x.status)).sort((a, b) => talk(b).last.localeCompare(talk(a).last))[0];
    if (!r) throw new No("This request is closed.");
    say(talk(r), ME, p.body);
    return {};
  },
  talks: ({ q = "" } = {}) => ({ support: null, talks: [...new Set(requests.map((r) => (hidden(r) ? r.sitter : other(r))))].map((a) => [a, written(withWhom(a)).filter((m) => m.body.toLowerCase().includes(q.trim().toLowerCase())).pop()]).filter(([, m]) => m).sort((x, y) => byNew(x[1], y[1]))
    .map(([a, m]) => ({ other: parties(m.r).other, at: m.at, mine: m.by === ME, preview: ((i) => (i > 29 ? "…" + m.body.slice(i - 21) : m.body).slice(0, 240))(m.body.toLowerCase().indexOf(q.trim().toLowerCase())), unread: withWhom(a).some((r) => r.unheard) })) }),
  talk(p) {
    const one = requests.find((r) => r.from === ME && r.sitter && r.sitter.id === p.id);
    const all = withWhom(one ? (hidden(one) ? one.sitter : other(one)) : byId(p.id));
    const a = all.length ? other(all[0]) : null;
    if (!a) throw new No("That is no longer here.", 404);
    for (const r of all) r.unheard = false;
    return { unread: unread(), talk: { other: parties(all[0]).other, blocked: blocked.has(a.id), open: !blocked.has(a.id) && all.some((r) => ["sent", "accepted", "chat"].includes(r.status)), unconfirmed: false,
      bookings: all.filter((r) => r.day).map((r) => { const f = faceOf(r);
        return { id: r.id, sitter: f.sitter, avatar: f.avatar, color: f.color, asked: r.from === ME, series: r.series || null, at: r.messages.length ? r.messages[0].at : r.at, state_at: r.status === "sent" ? r.at : talk(r).last, over: isOver(r), day: r.day, start: r.start, end: r.end, status: r.status, who: r.who, kids: r.kids, rate: r.rate, area: "Fairview, NY", change: r.change ? (r.change.by === ME ? "mine" : "theirs") : null }; }),
      messages: written(all).map((m) => ({ id: m.id, mine: m.by === ME, body: m.body, at: m.at, signed: "", about: m.opens ? { sitter: faceOf(m.r).sitter, booking: m.r.status === "chat" ? null : m.r.id, day: m.r.day, start: m.r.start, end: m.r.end } : null })) } };
  },
  decide_request(p) { const r = mineRequest(p.id); 
    if (p.accept && r.stranger && !r.with_adult && typeof p.with_adult !== "boolean" && !KNOWN.has(r.from.id)) throw new No("Say whether you will go along.");
    r.with_adult = !!(r.with_adult || p.with_adult);
    r.said_along = typeof p.with_adult === "boolean";
    if (p.accept && !r.with_adult && typeof p.with_adult !== "boolean") r.stranger = false;
    r.status = p.accept ? "accepted" : "declined";
    return {};
  },
  cancel_request(p) {
    const r = mineRequest(p.id);
    const was = r.status;
    for (const x of p.all || was === "sent" ? together(r) : [r]) if (x === r || (x.status === was && x.day >= dayFrom(0))) Object.assign(x, { status: "canceled", change: null });
    return {};
  },
  change_request(p) {
    const r = mineRequest(p.id);
    if (endOf(p.start, p.end) <= mins(p.start)) throw new No("Choose a date, a start and a later end.");
    if (p.day === r.day && p.start === r.start && p.end === r.end) throw new No("That is when it is now.");
    if (r.from === ME && !(r.stranger && r.status === "sent") && !free(r.sitter, p.day, p.start, p.end, r)) throw new No("They are not free then. Their calendar shows when they are.");
    if (r.status === "sent") { Object.assign(r, { day: p.day, start: p.start, end: p.end }); return { asked: false }; }
    r.change = { by: ME, day: p.day, start: p.start, end: p.end, until: new Date(Date.now() + 864e5).toISOString() };
    return { asked: true };
  },
  answer_change(p) {
    const r = mineRequest(p.id);
    if (p.accept) Object.assign(r, { day: r.change.day, start: r.change.start, end: r.change.end });
    else if (r.change.by !== ME) r.status = "canceled";
    r.change = null;
    return {};
  },
  house: () => ({ house: copy(house) }),
  save_kids(p) {
    const at = me.kids.findIndex((k) => k.id === p.id);
    const page = sitters.findIndex((s) => s.kid_id === p.id);
    const stops = p.remove || p.babysits === false;
    if (stops && page >= 0 && !sitters[page].draft) throw new No("They have a babysitter page. Remove it first, under My students.");
    if (stops && page >= 0) sitters.splice(page, 1);
    if (p.remove) me.kids.splice(at, 1);
    else if (!p.checked) {
      const was = at < 0 ? null : me.kids[at].school;
      const to = [ELEMENTARY, MIDDLE, HIGH].find((s) => s.id === p.school_id);
      if (was && to && was.id !== to.id) others.add(was.id);
      const kid = { id: p.id || id("kidd"), name: p.name, born: p.born, usual: !!p.usual, babysits: !!p.babysits, school: to ? goes(to) : null, no_school: to ? null : p.no_school || null, grade: p.grade === "" || p.grade === undefined ? null : Number(p.grade) };
      if (at < 0) me.kids.push(kid); else me.kids[at] = kid;
    }
    kidSchools();
    for (const s of sitters) { const k = me.kids.find((x) => x.id === s.kid_id); if (k) Object.assign(s, { first_name: k.name, grade: k.grade }); }
    return { kids: kidsOut(), schools: mySchools() };
  },
  update_account(p) {
    if (!p.name) throw new No("Enter your name.");
    ME.name = p.name;
    ME.phone = p.phone;
    const h = p.home;
    Object.assign(me, { phone: p.phone, initial_only: !!p.initial_only }, h ? { home: h, zip: h.zip, address: [h.street, h.apt, h.city].filter(Boolean).join(", ") + ", " + h.state + " " + h.zip } : {});
    return { me: whoAmI() };
  },
  save_school(p) { others[p.remove ? "delete" : "add"](p.id); kidSchools(); return { schools: mySchools() }; },
  save_house(p) { house = Object.fromEntries(Object.keys(house).map((k) => [k, k in p ? p[k] : house[k]])); return {}; },
  block(p) {
    blocked[p.on ? "add" : "delete"](p.id);
    if (p.on) {
      KNOWN.delete(p.id);
      for (const s of sitters) if (s.parent.id === p.id) saved.delete(s.id);
      for (const s of sitters) s.recs = s.recs.filter((r) => !(r.author.id === p.id && s.parent === ME) && !(r.author === ME && s.parent.id === p.id));
      for (const r of requests) if (parties(r).other.id === p.id && ["sent", "accepted"].includes(r.status) && r.day >= dayFrom(0)) r.status = "canceled";
    }
    return { me: whoAmI() };
  },
  feedback(p) { const r = mineRequest(p.id); if (p.sit_again === undefined) r.hire_again = p.hire_again; else r.sit_again = p.sit_again; return {}; },
  refer_family(p) {
    const to = mineRequest(p.id).from;
    if (p.note && !p.sure && /[a-z0-9,;:)]\s+["'(]*(?!I\b)[A-Z][a-z]|\b(?!He|She|It|They)[A-Z][a-z]+ (is|was|has|had|loves|loved)\b/.test(p.note)) return { named: true };
    const had = myRecOf(to);
    familyRecs = familyRecs.filter((r) => r !== had);
    if (p.note) familyRecs.push({ id: had ? had.id : id("frec"), to, author: ME, note: p.note, at: had ? had.at : new Date().toISOString() });
    return {};
  },
  drop_family_referral(p) { familyRecs = familyRecs.filter((r) => r.id !== p.id); droppedFamilyRecs++; return {}; },
  recommend(p) {
    const s = find(p.sitter_id);
    s.recs = s.recs.filter((r) => r.author !== ME);
    s.recs.push({ id: id("reco"), author: ME, relation: p.relation, note: p.note || "", at: new Date().toISOString() });
    return {};
  },
  unrecommend(p) { const s = find(p.sitter_id); s.recs = s.recs.filter((r) => r.author !== ME); return {}; },
  sits: () => ({ sits: requests.filter((r) => r.status === "accepted").sort((a, b) => b.day.localeCompare(a.day)).map((r) => ({ id: r.id, asked: r.from === ME, for: r.from === ME ? null : nameOf(r.from), ...faceOf(r), day: r.day, start: r.start, end: r.end, kids: r.kids, rate: r.rate, open: true })) }),
  member(p) {
    const a = byId(p.id);
    if (!a) throw new No("That is no longer here.", 404);
    return { member: { ...personOf(a), tie: tieOf(a), me: a === ME, known: KNOWN.has(a.id), blocked: blocked.has(a.id), since: a.since, joined: null, schools: copy(schoolsOf(a)), activity: activityWith(a), referrals: a === ME ? recsOf(ME) : null,
      sitters: sitters.filter((s) => s.parent === a && !s.draft && !s.paused && !blocked.has(a.id) && sees(s)).map(card) } };
  },
  people: () => ({ left: 100, known: [...KNOWN].map((k) => ({ tie: tieOf(byId(k)), common: IN_COMMON[keyOf(byId(k))] || 0, ...whyOf(byId(k)), id: k, name: nameOf(byId(k)), second: "", how: k === people.Hannah.id ? "invited" : k === people.Priya.id ? "invited_by" : "" })),
    invited: [{ id: id("invt", "Dana"), at: ago(2), name: "Dana Price", email: "dana.price@example.com", account_id: null }, { id: id("invt", "Hannah"), at: ago(92), name: people.Hannah.name, email: "hannah@example.com", account_id: people.Hannah.id }] }),
  family: () => ({ sitters: sitters.filter((s) => s.parent === ME).map((s) => ({ ...card(s), ...copy({ days: [...s.days].sort((a, b) => a.day.localeCompare(b.day)), zips: s.zips, hours: s.hours, steps: s.steps, kid_id: s.kid_id || null, school: ((me.kids.find((k) => k.id === s.kid_id) || {}).school || { name: null }).name, visible_to: s.visible_to, travel_miles: s.travel_miles }),
    booked: requests.filter((r) => r.sitter === s && r.status === "accepted" && r.day >= dayFrom(0)).map((r) => r.day) })) }),
  save_sitter(p) {
    let s;
    if (p.id) s = mine(p.id);
    else {
      if (sitters.filter((x) => x.parent === ME).length >= 6) throw new No("An account can have six sitters.");
      s = { ...copy(BLANK), id: id("sitr"), parent: ME, first_name: "", grade: null, level: "sitter", draft: true, steps: [], visible_to: "everyone" };
      sitters.push(s);
    }
    if (p.kid_id) { const k = me.kids.find((x) => x.id === p.kid_id); Object.assign(s, { kid_id: k.id, first_name: k.name, grade: k.grade }); }
    for (const k of ["first_name", "parent_is", "pronouns", "level", "ages", "skills", "needs_ride", "about", "avatar", "color", "visible_to", "paused", "draft", "training", "training_on", "training_other", "helps", "zips"]) if (p[k] !== undefined) s[k] = copy(p[k]);
    for (const k of ["grade", "max_kids", "rate", "rate_extra"]) if (p[k] !== undefined) s[k] = Number(p[k]);
    if (p.travel_miles !== undefined) s.travel_miles = p.travel_miles === null ? null : Number(p.travel_miles);
    if (p.step && !s.steps.includes(p.step)) s.steps = s.steps.concat(p.step);
    return { id: s.id };
  },
  remove_sitter(p) { for (const r of requests) if (r.sitter === mine(p.id) && ["sent", "accepted"].includes(r.status) && r.day >= dayFrom(0)) r.status = "canceled"; sitters.splice(sitters.indexOf(mine(p.id)), 1); return {}; },
  set_hours(p) { const s = mine(p.id); s.hours = copy(p.hours); s.max_hours = Number(p.max_hours); if (!s.steps.includes("hours")) s.steps = s.steps.concat("hours"); return {}; },
  set_days(p) {
    const s = mine(p.id);
    if (!p.from || !p.to || p.to < p.from) throw new No("Choose a first and a last date within the next year.");
    if (p.mode === "hours" && endOf(p.start, p.end) <= mins(p.start)) throw new No("Choose a start and a later end.");
    const on = p.days && p.days.map(Number);
    if (on && !on.length) throw new No("Choose at least one day of the week.");
    for (let n = 0; n <= 366; n++) {
      const day = dayFrom(n);
      if (day < p.from || day > p.to || (on && !on.includes(dow(day)))) continue;
      s.days = s.days.filter((d) => d.day !== day);
      if (p.mode === "off") s.days.push({ day, off: true, start: null, end: null });
      if (p.mode === "hours") s.days.push({ day, off: false, start: p.start, end: p.end });
    }
    return {};
  },
  schools: (p) => ({ schools: copy([MIDDLE, ELEMENTARY, HIGH].filter((s) => !p.find || p.find.toLowerCase().split(/\s+/).every((w) => (s.name + " " + s.city).toLowerCase().includes(w)))) }),
  suggest: (p) => ({ suggestions: addressesLike(String(p.text || "")), from: "demo" }),
  notices: () => { const list = notices(); looked = true; return { notices: list, unread: unread() }; },
  may_know: () => ({ more: false, says: saying().map((a) => ({ ...personOf(a), second: "", tie: tieOf(a), ...whyOf(a) })), people: Object.values(people).filter((a) => a !== ME && !KNOWN.has(a.id) && !blocked.has(a.id) && !saying().includes(a)).map(mayKnow).filter((p) => p.why || p.common).sort((x, y) => RANK.indexOf(x.why) - RANK.indexOf(y.why)) }),
  find_parent(p) {
    const key = (name) => { const w = String(name || "").toLowerCase().replace(/['’.-]/g, "").trim().split(/\s+/); return w.length > 1 ? w[0] + " " + w[w.length - 1] : ""; };
    if (!key(p.name)) throw new No("Enter a first and last name.");
    return { people: Object.values(people).filter((a) => a !== ME && !blocked.has(a.id) && key(a.name) === key(p.name)).map(mayKnow) };
  },
  mail: () => ({ stopped }),
  save_mail(p) {
    if (p.key === "all") { stopped = !p.on; return { mail_off: copy(me.mail_off), digest: copy(me.digest) }; }
    const list = ["daily", "weekly", "monthly"].includes(p.key) ? "digest" : "mail_off";
    if (stopped && p.on) { stopped = false; me.mail_off = ["requests", "messages", "reminders", "after", "referrals", "links"]; me.digest = []; }
    me[list] = me[list].filter((k) => k !== p.key).concat(!!p.on === (list === "digest") ? p.key : []);
    return { mail_off: copy(me.mail_off), digest: copy(me.digest) };
  },
  know(p) { KNOWN[p.on ? "add" : "delete"](p.id); return { unread: unread() }; },
  drop_referral(p) { for (const s of sitters) if (s.parent === ME) { const left = s.recs.filter((r) => r.id !== p.id); s.dropped = (s.dropped || 0) + s.recs.length - left.length; s.recs = left; } return {}; },
};

const kidsOut = () => copy(me.kids.map((k) => { const s = sitters.find((x) => x.kid_id === k.id); return { no_school: null, ...k, babysits: !!(k.babysits || s), draft: !!(s && s.draft), sitter: s ? s.id : null }; }));
const whoAmI = () => copy({ ...me, kids: kidsOut(), id: ME.id, name: ME.name, login: me.email, called: ME.name, blocked: [...blocked].map((k) => ({ id: k, name: nameOf(byId(k)) })), unread: unread(),
  schools: mySchools(), sitters: sitters.filter((s) => s.parent === ME).length });

/** Answers what app.js would have sent to the site, as { status, data }. */
window.studentBabysittersDemo = async (path, body) => {
  if (path === "/auth/me") return { status: 200, data: { me: whoAmI(), admin: false, turnstile: null, google: false } };
  const action = path.replace(/^\/api\//, "");
  try {
    if (!Object.hasOwn(HANDLE, action)) notHere();
    return { status: 200, data: { ok: true, ...HANDLE[action](body || {}) } };
  } catch (x) {
    if (!(x instanceof No)) throw x;
    return { status: x.status, data: { error: x.message } };
  }
};
})();

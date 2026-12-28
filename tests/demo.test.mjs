// The demo answers in place of the site, so its answers must have the same
// shape as the real ones. Each is compared with what the real functions
// say to Dana, who hires sitters and has two of her own.

import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import vm from "node:vm";
import { makeWorld } from "./world.mjs";

const source = await readFile(new URL("../public/demo.js", import.meta.url), "utf8");
/** A fresh demo. fetch is missing from its world, so reaching for the network would throw. */
function demo() {
  const heard = [];
  const timers = [];
  const window = {};
  vm.runInNewContext(source, { window, document: { dispatchEvent: (e) => heard.push(e.detail) }, CustomEvent: class { constructor(_kind, more) { this.detail = more.detail; } }, setTimeout: (f) => timers.push(f) });
  const api = async (action, body) => JSON.parse(JSON.stringify(await window.studentBabysittersDemo("/api/" + action, body)));
  return { api, me: async () => JSON.parse(JSON.stringify((await window.studentBabysittersDemo("/auth/me")).data)), heard, wait: () => timers.splice(0).forEach((f) => { f(); }) };
}
const day = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); };
const keys = (x) => Object.keys(x).sort();

test("the demo's answers have the shape of the real ones", async () => {
  const w = await makeWorld();
  const b = w.browser();
  await b.signIn("dana@example.com");
  const real = async (action, body = {}) => { const r = await b.api(action, body); assert.equal(r.status, 200, action); return r.data; };
  const d = demo();
  const fake = async (action, body = {}) => { const r = await d.api(action, body); assert.equal(r.status, 200, action); return r.data; };
  const same = (what, one, two) => { assert.ok(one && two, what + " has something to compare"); assert.deepEqual(keys(two), keys(one), what); };

  const me = (await b.get("/auth/me")).data;
  same("me", me, await d.me());
  same("me.me", me.me, (await d.me()).me);

  const [all, some] = [await real("sitters"), await fake("sitters")];
  same("sitters", all, some);
  const quoted = (x) => x.sitters.find((s) => s.quote);
  same("a tile", quoted(all), quoted(some));
  same("a quote", quoted(all).quote, quoted(some).quote);
  same("a school", quoted(all).schools[0], quoted(some).schools[0]);

  const [s, t] = [(await real("sitter", { id: quoted(all).id })).sitter, (await fake("sitter", { id: quoted(some).id })).sitter];
  same("a sitter", s, t);
  const other = w.browser();
  await other.signIn("tomas@example.com");
  const unknown = (await other.api("sitters", { where: "11215" })).data;
  const limited = (x) => x.sitters.find((y) => y.limited);
  const masked = async (ask) => { const at = limited((await ask("sitters", { where: "11215" }))).id; const sent = await ask("message_parent", { sitter_id: at, body: "Hello" }); return [sent, (await ask("talks")).talks.find((x) => !x.other.id), (await ask("talk", { id: at })).talk]; };
  const [theirs, ours] = [await masked(async (a, body) => (await other.api(a, body)).data), await masked(fake)];
  same("a message to a parent not named", theirs[0], ours[0]);
  same("the conversation in the list", theirs[1].other, ours[1].other);
  same("that conversation", theirs[2], ours[2]);
  same("a tile of a family not known", limited(unknown), limited(some));
  same("a page of a family not known", (await other.api("sitter", { id: limited(unknown).id })).data.sitter, (await fake("sitter", { id: limited(some).id })).sitter);
  same("a calendar day", s.calendar[0], t.calendar[0]);
  same("a referral", s.recommendations[0], t.recommendations[0]);

  const [m, n] = [await real("requests"), await fake("requests")];
  same("requests", m, n);
  same("a request in the list", m.requests[0], n.requests[0]);
  const [q, r] = [await real("request", { id: m.requests[0].id }), await fake("request", { id: n.requests[0].id })];
  same("an opened request", q, r);
  same("a request", q.request, r.request);
  const [x, y] = [await real("talks"), await fake("talks")];
  same("a conversation in the list", x.talks[0], y.talks[0]);
  const [one, two] = [(await real("talk", { id: q.request.other.id })).talk, (await fake("talk", { id: r.request.other.id })).talk];
  same("a conversation", one, two);
  same("a message", one.messages[0], two.messages[0]);
  same("what it was written with", one.messages.find((m) => m.about).about, two.messages.find((m) => m.about).about);
  same("house info", (await real("house")).house, (await fake("house")).house);
  await w.db.query("update account_schools set class_years = array[sbs_school_year() + 9]");
  await w.db.query("insert into connections (account_id, other_id) select id, $1 from accounts where email in ('hannah@example.com', 'leah@example.com') on conflict do nothing", [me.me.id]);
  same("a parent found by name", (await (async () => { await w.db.exec("update accounts set initial_only = false"); return real("find_parent", { name: "Priya Shah" }); })()).people[0], (await fake("find_parent", { name: "Priya Raman" })).people[0]);
  const [known, shown] = [await real("classmates"), await fake("classmates")];
  same("who you know", known, shown);
  same("a parent in the same grade", known.people[0], shown.people[0]);
  await w.db.exec("insert into accounts (email, name, welcomed_at, lat, lng) select 'near@example.com', 'Nell Nearby', now(), lat, lng from accounts where email = 'dana@example.com'");
  await w.db.query("insert into connections (account_id, other_id) select id, $1 from accounts where email = 'near@example.com'", [me.me.id]);
  same("a notification", (await real("notices")).notices.find((n) => n.kind === "says"), (await fake("notices")).notices.find((n) => n.kind === "says"));
  same("a parent who says they know you", (await real("classmates")).says[0], shown.says[0]);
  await w.db.query("delete from connections where other_id = $1", [me.me.id]);
  const [may, might] = [await real("may_know"), await fake("may_know")];
  same("parents you may know", may, might);
  same("one of them", may.people[0], might.people[0]);
  const kid = { name: "Sam", born: "2020-03", usual: true };
  const [kidsA, kidsB] = [(await real("save_kids", kid)).kids, (await fake("save_kids", kid)).kids];
  same("a kid", kidsA[0], kidsB[0]);
  same("the numbers at the top", me.me.unread, (await d.me()).me.unread);

  const [f, g] = [await real("family"), await fake("family")];
  same("family", f.sitters[0], g.sitters[0]);
  same("sits", (await real("sits")).sits[0], (await fake("sits")).sits[0]);
  const [k, l] = [(await real("member", { id: s.parent.id })).member, (await fake("member", { id: t.parent.id })).member];
  same("a member", k, l);
  same("who invited them", k.invited_by[0], l.invited_by[0]);
  same("a booking with them", k.activity.find((x) => x.booking).booking, l.activity.find((x) => x.booking).booking);
  const [p, o] = [await real("people"), await fake("people")];
  same("people", p, o);
  same("a parent one knows", p.known[0], o.known[0]);
  same("someone invited", p.invited[0], o.invited[0]);
});

test("a request in the demo is priced, answered and shown on the calendar", async () => {
  const d = demo();
  const nora = (await d.api("sitters")).data.sitters.find((s) => s.first_name === "Nora");
  const free = (await d.api("sitter", { id: nora.id })).data.sitter.calendar.find((c) => c.day > day(1));
  const found = (await d.api("sitters", { day: free.day, start: "18:00", end: "21:00", kids: 2, ages: ["school"] })).data;
  assert.equal(found.sitters.find((s) => s.id === nora.id).total, 72);
  const sent = await d.api("send_request", { sitter_id: nora.id, day: free.day, start: "18:00", end: "21:00", who: { school: 2 }, pets: {}, note: "Hello" });
  assert.equal((await d.api("request", { id: sent.data.id })).data.request.phone, null, "no phone number before it is accepted");
  d.wait();
  assert.deepEqual(d.heard, [sent.data.id]);
  const r = (await d.api("request", { id: sent.data.id })).data.request;
  assert.equal(r.status, "accepted");
  assert.match(r.phone, /^555 555 01\d\d$/);
  const left = (await d.api("sitter", { id: nora.id })).data.sitter.calendar.find((c) => c.day === free.day);
  assert.ok(left && !left.spans.some(([a, b]) => a < "21:00" && b > "18:00"), "the rest of the day stays open");
});

test("a sitter can be added in the demo, and seen only once published", async () => {
  const d = demo();
  const { id } = (await d.api("save_sitter", { draft: true, step: "name", first_name: "Sam", grade: "9", parent_is: "mom" })).data;
  for (const step of [{ step: "kind", level: "sitter" }, { step: "kids", ages: ["school"], max_kids: "3" }, { step: "price", rate: "15", rate_extra: "2" }]) assert.equal((await d.api("save_sitter", { id, ...step })).status, 200);
  await d.api("set_hours", { id, hours: { 6: ["10:00", "20:00"] }, max_hours: "5" });
  await d.api("set_days", { id, from: day(0), to: day(30), days: ["6"], mode: "off" });
  await d.api("save_sitter", { id, step: "seen", visible_to: "everyone", draft: false });
  const sam = (await d.api("family")).data.sitters.find((s) => s.id === id);
  assert.deepEqual([sam.grade, sam.rate, sam.max_hours, sam.draft], [9, 15, 5, false]);
  assert.ok(sam.days.length >= 4 && sam.days.every((x) => x.off));
});

test("the demo sends nothing: what would reach a real person is refused", async () => {
  const d = demo();
  for (const action of ["invite", "ask_referral", "sitter_link", "report", "add_partner", "delete_account", "admin_overview"]) {
    const r = await d.api(action, { email: "real@example.com" });
    assert.equal(r.status, 400, action);
    assert.match(r.data.error, /Nothing is sent from the demo/);
  }
  assert.ok(!/fetch\(|XMLHttpRequest|sendBeacon|localStorage|sessionStorage/.test(source));
});

test("the demo keeps the site's rules where it copies them", async () => {
  const d = demo();
  const maya = (await d.api("family")).data.sitters.find((s) => s.first_name === "Maya");
  // Past midnight, as sbs_span_ok() has it.
  assert.equal((await d.api("set_days", { id: maya.id, from: day(3), to: day(3), mode: "hours", start: "18:00", end: "00:30" })).status, 200);
  assert.equal((await d.api("set_days", { id: maya.id, from: day(3), to: day(3), mode: "hours", start: "18:00", end: "17:00" })).status, 400);
  // The animals are ones the page has a word for.
  const list = (await d.api("requests")).data.requests;
  const pets = await Promise.all(list.map(async (r) => (await d.api("request", { id: r.id })).data.request.pets));
  const known = ["small_dog", "medium_dog", "large_dog", "cat", "other"];
  assert.ok(pets.some((x) => Object.keys(x).length));
  assert.deepEqual(pets.flatMap((x) => Object.keys(x)).filter((k) => !known.includes(k)), []);
});

test("the demo finishes an address in more than one town, without asking a map", async () => {
  const d = demo();
  const like = async (text) => (await d.api("suggest", { text })).data.suggestions;
  for (const text of ["372 12", "372 12th", "372 12th St", "372 12th street"]) assert.deepEqual((await like(text)).slice(0, 2), ["372 12th Street, Brooklyn, NY 11215", "372 12th Street, Fairview, NY 10000"], text);
  assert.deepEqual(await like("8 orchard ave, hob"), ["8 Orchard Avenue, Hoboken, NJ 07030"]);
  assert.deepEqual([await like("372"), await like("Brooklyn")], [[], []]);
});

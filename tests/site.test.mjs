// Who may sign in, and who may see or change what. Each test builds its own
// site from the real migrations and the real functions. See world.mjs.
//
//   npm test

import test from "node:test";
import assert from "node:assert/strict";
import { makeWorld, ADMIN_EMAIL, backFromGoogle, setSchools } from "./world.mjs";
import { mime } from "../functions/_gmail.js";

/** Who is on a Notifications page for having joined from a link, and what else is there. */
const joinedOf = (r) => r.data.notices.filter((n) => n.kind === "joined").map((n) => ({ ...n.person, sitters: n.sitter.name }));

async function signedIn(w, email) {
  const b = w.browser();
  const r = await b.signIn(email);
  assert.equal(r.status, 200, "sign in as " + email);
  return b;
}
const sitterId = async (w, name) => (await w.one("select id from sitters where first_name = $1", [name])).id;
/** The Saturday at least three weeks out, as YYYY-MM-DD. */
function saturday() {
  const d = new Date(Date.now() + 21 * 864e5);
  d.setDate(d.getDate() + ((6 - d.getDay() + 7) % 7));
  return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
}
const accountId = async (w, email) => (await w.one("select id from accounts where email = $1", [email])).id;

test("only a member or someone invited is sent a sign-in email", async () => {
  const w = await makeWorld();
  const stranger = w.browser();
  const a = await stranger.post("/auth/start", { email: "nobody@example.com" });
  assert.deepEqual(a.data, { ok: true });
  assert.equal(w.outbox.length, 0);
  assert.equal((await stranger.get("/auth/me")).data.me, null);

  const invited = w.browser();
  const b = await invited.post("/auth/start", { email: "sam.patel@example.com" });
  assert.deepEqual(b.data, a.data, "the answer never says which emails are here");
  assert.equal(w.outbox.length, 1);
});

test("the first sign in makes the account and names who invited them", async () => {
  const w = await makeWorld();
  const sam = await signedIn(w, "sam.patel@example.com");
  const me = (await sam.get("/auth/me")).data;
  assert.equal(me.me.name, "Sam Patel");
  assert.equal(me.me.welcomed, false);
  assert.equal(me.admin, false);
  const by = async (id) => (await w.one("select sbs_invited_by($1) x", [id])).x.map((p) => p.name).sort();
  assert.deepEqual(await by(me.me.id), ["Dana Rivera"]);
  // Two people invited Leah. The admin sees both, and other parents neither.
  const leah = await accountId(w, "leah@example.com");
  assert.equal((await by(leah)).length, 2);
  assert.equal((await sam.api("member", { id: leah })).data.member.invited_by, undefined);
});

test("the link signs in once, and a wrong code does not", async () => {
  const w = await makeWorld();
  const b = w.browser();
  await b.post("/auth/start", { email: "dana@example.com" });
  assert.equal((await b.post("/auth/verify", { email: "dana@example.com", code: "00000000" })).status, 401);
  const hash = w.otps.get("dana@example.com").hash;
  assert.equal((await b.post("/auth/verify", { token_hash: hash })).status, 200);
  assert.equal((await w.browser().post("/auth/verify", { token_hash: hash })).status, 401);
  assert.equal((await b.get("/auth/me")).data.me.name, "Dana Rivera");
  await b.post("/auth/logout");
  assert.equal((await b.get("/auth/me")).data.me, null);
});

test("the session cookies are HttpOnly, Secure and SameSite", async () => {
  const w = await makeWorld();
  const b = w.browser();
  await b.post("/auth/start", { email: "dana@example.com" });
  const r = await b.post("/auth/verify", { email: "dana@example.com", code: w.otps.get("dana@example.com").code });
  const cookies = r.headers.getSetCookie();
  assert.equal(cookies.length, 2);
  for (const c of cookies) assert.match(c, /; Secure; SameSite=Lax; HttpOnly$/);
});

test("an expired access token is swapped for a new pair", async () => {
  const w = await makeWorld();
  const b = await signedIn(w, "dana@example.com");
  const old = b.jar.get("sbs_rt");
  b.jar.set("sbs_at", "a.e30.x");
  w.forget();
  const r = await b.get("/auth/me");
  assert.equal(r.status, 200);
  assert.notEqual(b.jar.get("sbs_rt"), old);
});

test("a suspended account is signed out and sent nothing", async () => {
  const w = await makeWorld();
  const tomas = await signedIn(w, "tomas@example.com");
  const admin = await signedIn(w, ADMIN_EMAIL);
  const id = await accountId(w, "tomas@example.com");
  assert.equal((await admin.api("admin_set_account", { id, status: "suspended" })).status, 200);
  w.forget();
  assert.equal((await tomas.get("/auth/me")).data.me, null);
  assert.equal((await tomas.api("sitters")).status, 401);
  const before = w.outbox.length;
  await w.browser().post("/auth/start", { email: "tomas@example.com" });
  assert.equal(w.outbox.length, before);
  // His sitter leaves the list, and people he invited are no longer vouched for by him.
  const list = (await admin.api("sitters")).data.sitters;
  assert.ok(!list.some((s) => s.first_name === "Eli"));
});

test("a change must come from the site's own pages, as JSON", async () => {
  const w = await makeWorld();
  const b = await signedIn(w, "priya@example.com");
  assert.equal((await b.post("/api/sitters", {}, { Origin: "https://elsewhere.example" })).status, 403);
  assert.equal((await b.post("/api/sitters", {}, { "Content-Type": "text/plain" })).status, 400);
  assert.equal((await b.get("/api/sitters")).status, 404);
  assert.equal((await b.api("constructor")).status, 404);
  assert.equal((await w.browser().api("sitters")).status, 401);
});

test("every answer carries the security headers", async () => {
  const w = await makeWorld();
  const r = await w.browser().get("/auth/me");
  assert.match(r.headers.get("Content-Security-Policy"), /default-src 'none'/);
  assert.equal(r.headers.get("X-Frame-Options"), "DENY");
  assert.equal(r.headers.get("X-Content-Type-Options"), "nosniff");
  assert.equal(r.headers.get("Cache-Control"), "no-store");
});

/** Has one parent say they know another, whose sitters the other then sees whole. */
const letSee = async (w, owner, viewer) => w.db.query("insert into connections (account_id, other_id) values ($1, $2) on conflict do nothing", [await accountId(w, owner + "@example.com"), await accountId(w, viewer + "@example.com")]);

test("the list shows other families' sitters, with who vouches for them", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  for (const n of ["dana", "marcus", "leah"]) await letSee(w, n, "priya");
  const list = (await priya.api("sitters")).data.sitters;
  assert.deepEqual(list.map((s) => s.first_name), ["Leo", "Maya", "Nora", "Zoe"], "from home, so not Eli, who does not come there");
  const maya = list.find((s) => s.first_name === "Maya");
  assert.equal(maya.grade, 7);
  assert.equal(maya.parent.name, "Dana Rivera");
  assert.equal(maya.recs, 2);
  assert.equal(maya.known, true, "Dana invited Priya");
  assert.equal(list.find((s) => s.first_name === "Zoe").known, true, "she said she knows Marcus");
  assert.equal(list.find((s) => s.first_name === "Nora").known, true, "Priya invited Leah");
  const leo = list.find((s) => s.first_name === "Leo");
  assert.equal(leo.sits, 6, "accepted requests whose day has come");
  assert.ok(!("repeat" in leo) && !("families" in leo), "nobody is told how many would hire him again");
  assert.equal(maya.sits, 1, "the one next week does not count yet");
  // No email or phone of anyone is in the list.
  assert.doesNotMatch(JSON.stringify(list), /example\.com|555/);
  const page = (await priya.api("sitter", { id: maya.id })).data.sitter;
  assert.equal(page.parent_is, "mom");
  assert.equal(page.recommendations.length, 2);
  assert.doesNotMatch(JSON.stringify(page), /example\.com|555/);
});

test("a parent edits only their own sitters", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const marcus = await signedIn(w, "marcus@example.com");
  const maya = await sitterId(w, "Maya");
  const fields = { first_name: "Maya", grade: 8, rate: 11, rate_extra: 3, level: "with_adult", avatar: "owl", color: "mint", pronouns: "they",
    travel_miles: 1.5, zips: ["11215", "1121", "abcde"], ages: ["school", "teenager"], training: [] };
  assert.equal((await marcus.api("save_sitter", { id: maya, ...fields })).status, 404);
  assert.equal((await marcus.api("remove_sitter", { id: maya })).status, 404);
  assert.equal((await dana.api("save_sitter", { id: maya, ...fields })).status, 200);
  const mine = (await dana.api("family")).data.sitters.find((s) => s.id === maya);
  assert.equal(mine.grade, 8);
  assert.equal(mine.rate, 11);
  assert.deepEqual(mine.ages, ["school"], "a value that is not on the list is dropped");
  assert.deepEqual([mine.level, mine.avatar, mine.color, mine.pronouns, mine.rate_extra, mine.travel_miles], ["with_adult", "owl", "mint", "they", 3, 1.5]);
  await dana.api("save_sitter", { id: maya, ...fields, helps: ["bedtime", "laundry"], skills: "  Plays   piano  " });
  const again = (await dana.api("family")).data.sitters.find((s) => s.id === maya);
  assert.deepEqual([again.helps, again.skills], [["bedtime"], "Plays piano"]);
  assert.deepEqual(mine.zips, ["11215"], "only 5 digit ZIP codes are kept");
  assert.equal((await dana.api("save_sitter", { ...fields, rate_extra: 99 })).data.reason, "rate_extra");
  assert.equal((await dana.api("save_sitter", { ...fields, avatar: "dragon", color: "black" })).status, 200);
  const plain = (await dana.api("family")).data.sitters.at(-1);
  assert.deepEqual([plain.avatar, plain.color], ["bear", "sky"], "an avatar that is not on the list becomes the first one");
  assert.equal((await dana.api("save_sitter", { ...fields, travel_miles: "", zips: [] })).data.reason, "travel", "a distance or a ZIP code");
  assert.equal((await dana.api("save_sitter", { ...fields, travel_miles: 90 })).data.reason, "travel");
  assert.equal((await dana.api("save_sitter", { ...fields, first_name: "Kit", travel_miles: "", zips: ["11217"] })).status, 200);
  assert.equal((await dana.api("save_sitter", { ...fields, grade: 4 })).data.reason, "grade");
  assert.equal((await dana.api("save_sitter", { ...fields, rate: 500 })).data.reason, "rate");
  assert.equal((await dana.api("save_sitter", { ...fields, first_name: "Ana" })).status, 200);
});

test("the search takes where, when and who, and prices it", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const names = (r) => r.data.sitters.map((s) => s.first_name);
  for (const n of ["dana", "marcus", "leah", "tomas"]) await letSee(w, n, "priya");
  // A Saturday evening, for two kids, at Priya's own address.
  const day = saturday();
  const q = { where: "288 12th St, Brooklyn, NY 11215", day, start: "18:00", end: "21:30", kids: 2 };
  const r = await priya.api("sitters", q);
  assert.deepEqual(names(r), ["Leo", "Nora", "Zoe"], "Maya is done by 4 and Eli goes only to two other ZIP codes");
  assert.equal(r.data.hours, 3.5);
  const leo = r.data.sitters.find((s) => s.first_name === "Leo");
  assert.deepEqual([leo.price, leo.total], [21, 74]);
  assert.equal(w.looked.length, 0, "a member's own address is not looked up again");
  // Three kids is one more than Zoe watches. Six hours is one more than she sits.
  assert.deepEqual(names(await priya.api("sitters", { ...q, kids: 3 })), ["Leo", "Nora"]);
  assert.deepEqual(names(await priya.api("sitters", { ...q, start: "13:00", end: "19:00" })), ["Leo", "Nora"]);
  assert.deepEqual(names(await priya.api("sitters", { ...q, start: "08:00", end: "11:00" })), [], "before anyone starts");
  assert.deepEqual(names(await priya.api("sitters", { ...q, ages: ["infant"] })), ["Nora"]);
  assert.deepEqual(names(await priya.api("sitters", { ...q, start: "13:00", end: "15:00", kids: 1, ages: ["older"] })), ["Leo", "Nora", "Zoe"]);
  // Another address is looked up once. Eli is found there by ZIP code, the others by distance.
  const away = { ...q, where: "30 Clinton St, Brooklyn, NY 11201", start: "13:00", end: "16:00" };
  assert.deepEqual(names(await priya.api("sitters", away)), ["Eli", "Leo", "Nora", "Zoe"]);
  await priya.api("sitters", away);
  assert.deepEqual(w.looked, ["30 Clinton St, Brooklyn, NY 11201"]);
  assert.deepEqual(names(await priya.api("sitters", { ...q, where: "1 Main St, Buffalo, NY" })), []);
  assert.equal((await priya.api("sitters", { ...q, where: "nowhere at all" })).data.reason, "address");
  // A point sent by the page is dropped. Only an address counts.
  assert.equal((await priya.api("sitters", { lat: 42.8779, lng: -78.8767, zip: "14203" })).data.sitters.length, 4);
  // Once Leo is booked that evening he drops out, and is back for the afternoon.
  const hannah = await signedIn(w, "hannah@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const id = (await hannah.api("send_request", { sitter_id: leo.id, day, start: "19:00", end: "22:00", who: { school: 1 } })).data.id;
  assert.deepEqual(names(await priya.api("sitters", q)), ["Leo", "Nora", "Zoe"], "a request that is only sent holds nothing");
  await dana.api("decide_request", { id, accept: true });
  assert.deepEqual(names(await priya.api("sitters", q)), ["Nora", "Zoe"]);
  assert.ok(names(await priya.api("sitters", { ...q, start: "13:00", end: "16:00" })).includes("Leo"));
  assert.equal((await priya.api("send_request", { sitter_id: leo.id, day, start: "20:00", end: "22:30", who: { school: 1 } })).data.reason, "not_free");
  // Bad input is ignored and never an error.
  assert.equal((await priya.api("sitters", { day: "2026-99-99", start: "25:00", kids: "many" })).data.sitters.length, 4);
  // Thirty addresses a day, so nobody can walk a map to find where a sitter lives.
  await w.db.query("update accounts set lookups = 30, lookups_day = current_date where email = 'priya@example.com'");
  assert.equal((await priya.api("sitters", { where: "75 Prospect Park West, Brooklyn, NY" })).status, 429);
  assert.equal((await priya.api("sitters", q)).status, 200, "home still works");
});

test("how far a sitter goes and their hours stay with their parent", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const day = saturday();
  const list = await priya.api("sitters", { where: "288 12th St, Brooklyn, NY 11215", day });
  assert.doesNotMatch(JSON.stringify(list.data), /travel_miles|zips|"hours":\{|3rd St|"lat"|"lng"/);
  let page = (await priya.api("sitter", { id: leo, where: "288 12th St, Brooklyn, NY 11215" })).data.sitter;
  assert.equal(page.in_area, true);
  assert.doesNotMatch(JSON.stringify(page), /travel_miles|zips|3rd St|"lat"|"lng"/);
  assert.equal((await priya.api("sitter", { id: leo, where: "1 Main St, Buffalo, NY" })).data.sitter.in_area, false);
  assert.equal((await priya.api("sitter", { id: leo })).data.sitter.in_area, null);
  // The calendar: the dates Leo is free, each with its hours.
  const slot = page.calendar.find((c) => c.day === day);
  assert.deepEqual([slot.start, slot.end], ["10:00", "23:00"]);
  assert.equal(page.max_hours, 6);
  // Dana takes that Saturday off, then gives it other hours, then goes back to the usual week.
  assert.equal((await priya.api("set_days", { id: leo, from: day, to: day, mode: "off" })).status, 404, "only their own parent");
  assert.equal((await dana.api("set_days", { id: leo, from: day, to: day, mode: "off" })).status, 200);
  page = (await priya.api("sitter", { id: leo })).data.sitter;
  assert.ok(!page.calendar.some((c) => c.day === day));
  assert.equal((await priya.api("send_request", { sitter_id: leo, day, start: "18:00", end: "20:00", who: { school: 1 } })).data.reason, "not_free");
  await dana.api("set_days", { id: leo, from: day, to: day, mode: "hours", start: "12:00", end: "15:00" });
  page = (await priya.api("sitter", { id: leo })).data.sitter;
  assert.deepEqual(page.calendar.find((c) => c.day === day).end, "15:00");
  assert.equal((await dana.api("set_days", { id: leo, from: day, to: day, mode: "hours", start: "15:00", end: "12:00" })).data.reason, "hours");
  await dana.api("set_days", { id: leo, from: day, to: day, mode: "week" });
  // The ordinary week, and the longest sit.
  assert.equal((await priya.api("set_hours", { id: leo, hours: {}, max_hours: 2 })).status, 404);
  await dana.api("set_hours", { id: leo, hours: { 6: ["17:00", "21:00"], 2: ["21:00", "17:00"], 9: ["10:00", "11:00"] }, max_hours: 2 });
  const mine = (await dana.api("family")).data.sitters.find((s) => s.id === leo);
  assert.deepEqual(mine.hours, { 6: ["17:00", "21:00"] }, "a day that ends before it starts is dropped");
  assert.equal((await priya.api("send_request", { sitter_id: leo, day, start: "17:00", end: "20:00", who: { school: 1 } })).data.reason, "not_free", "longer than he sits");
  assert.equal((await priya.api("send_request", { sitter_id: leo, day, start: "17:00", end: "19:00", who: { school: 1 } })).status, 200);
  assert.equal((await priya.api("send_request", { sitter_id: leo, day, who: { school: 1 } })).data.reason, "when");
  // A member's address is theirs alone, and is looked up when it changes.
  const home = { street: "75 Prospect Park West", apt: "3R", city: "Brooklyn", state: "ny", zip: "11215" };
  const moves = async (more, name = "Dana Rivera") => (await dana.api("update_account", { name, home: { ...home, ...more }, lat: 1, lng: 1 })).data;
  for (const k of ["street", "city", "state", "zip"]) assert.equal((await moves({ [k]: " " })).reason, "home", k);
  assert.equal((await moves({ state: "ZZ" })).reason, "home");
  assert.equal((await moves({ zip: "00000" })).reason, "zip");
  // A street the maps do not know is put in the middle of its ZIP code.
  assert.equal((await moves({ street: "9999 Brand New Rd" })).me.located, true);
  assert.equal((await w.one("select lat from accounts where email = 'dana@example.com'")).lat.toFixed(1), "40.7");
  const moved = (await moves()).me;
  assert.deepEqual([moved.address, moved.home, moved.located], ["75 Prospect Park West, 3R, Brooklyn, NY 11215", { ...home, state: "NY" }, true]);
  // The same home again is not looked up again, and a save without one keeps it.
  const looks = w.looked.length;
  await moves({ apt: "4L" });
  assert.equal(w.looked.length, looks);
  assert.doesNotMatch(w.looked.at(-1), /3R/, "the apartment is not sent to the maps");
  assert.equal((await dana.api("update_account", { name: "Dana Rivera", address: "elsewhere" })).data.me.address, "75 Prospect Park West, 4L, Brooklyn, NY 11215");
  const kept = await w.one("select lat, lng, zip from accounts where email = 'dana@example.com'");
  assert.deepEqual([kept.lat, kept.lng, kept.zip], [40.669, -73.974, "11215"], "rounded to about a block");
  assert.doesNotMatch(JSON.stringify((await priya.api("member", { id: moved.id })).data), /Prospect Park/);
});

test("a paused or hidden sitter is seen only by their own parent", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const priya = await signedIn(w, "priya@example.com");
  const admin = await signedIn(w, ADMIN_EMAIL);
  const leo = await sitterId(w, "Leo");
  await dana.api("save_sitter", { id: leo, first_name: "Leo", grade: 10, rate: 18, level: "sitter", travel_miles: 2, paused: true });
  assert.ok(!(await priya.api("sitters")).data.sitters.some((s) => s.id === leo));
  assert.equal((await priya.api("sitter", { id: leo })).status, 404);
  assert.equal((await priya.api("send_request", { sitter_id: leo })).status, 404);
  assert.equal((await dana.api("sitter", { id: leo })).status, 200);
  const maya = await sitterId(w, "Maya");
  assert.equal((await admin.api("admin_set_sitter", { id: maya, hidden: true })).status, 200);
  assert.equal((await priya.api("sitter", { id: maya })).status, 404);
  assert.equal((await dana.api("family")).data.sitters.find((s) => s.id === maya).hidden, true);
});

test("a recommendation carries its author's name, and nobody recommends their own", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const hannah = await signedIn(w, "hannah@example.com");
  const leo = await sitterId(w, "Leo");
  assert.equal((await dana.api("recommend", { sitter_id: leo, relation: "hired" })).data.reason, "own");
  assert.equal((await hannah.api("recommend", { sitter_id: leo, relation: "famous" })).data.reason, "relation");
  assert.equal((await hannah.api("recommend", { sitter_id: leo, relation: "neighbor", note: "Great with ours." })).status, 200);
  assert.equal((await hannah.api("recommend", { sitter_id: leo, relation: "hired", note: "Twice now." })).status, 200);
  const recs = (await dana.api("sitter", { id: leo })).data.sitter.recommendations;
  assert.equal(recs.length, 2, "one each");
  assert.ok(recs.some((r) => r.author.name === "Hannah Goldberg" && r.relation === "hired"));
  await hannah.api("unrecommend", { sitter_id: leo });
  assert.equal((await dana.api("sitter", { id: leo })).data.sitter.recommendations.length, 1);
});

test("a family's referrals are read by the family and by a sitter's parent they ask, and by nobody else", async () => {
  const w = await makeWorld();
  const [dana, hannah, marcus] = [await signedIn(w, "dana@example.com"), await signedIn(w, "hannah@example.com"), await signedIn(w, "marcus@example.com")];
  const at = async (to, status, days) => (await w.one("insert into requests (id, from_id, to_id, sitter_id, sitter_name, day, start_time, end_time, status) select sbs_id('rqst'), f.id, t.id, s.id, s.first_name, sbs_today() + $3::int, '15:00', '17:00', $2 from accounts f, accounts t join sitters s on s.account_id = t.id where f.email = 'hannah@example.com' and t.email = $1 limit 1 returning id", [to, status, days])).id;
  await w.db.query("delete from requests where from_id = (select id from accounts where email = 'hannah@example.com')");
  const ahead = await at("marcus@example.com", "sent", 9);
  assert.equal((await dana.api("refer_family", { id: await at("dana@example.com", "sent", 9), note: "Lovely" })).status, 404, "not before babysitting for them");
  const past = await at("dana@example.com", "accepted", -3);
  const seen = async (b, id) => (await b.api("request", { id })).data.request;
  assert.equal((await seen(dana, past)).may_refer, true);
  assert.equal((await hannah.api("refer_family", { id: past, note: "I am great" })).status, 404, "not one's own family");
  assert.equal((await dana.api("refer_family", { id: past, note: "Call 212 555 0100" })).data.reason, "reach");
  for (const note of ["Kind", "Kind and on time"]) assert.equal((await dana.api("refer_family", { id: past, note })).status, 200);
  // A kid's name, of either family, is asked about before it is saved. A name that is also a word counts only as a name.
  await w.db.query("update accounts set kids = '[{\"id\": \"k1\", \"name\": \"will\"}]' where email = 'hannah@example.com'");
  for (const note of ["Leo had fun", "Lovely, and Will is a joy"]) assert.equal((await dana.api("refer_family", { id: past, note })).data.named, true);
  for (const note of ["Leonard had fun", "He will go back", "Leo had fun"]) assert.equal((await dana.api("refer_family", { id: past, note, sure: note === "Leo had fun" })).data.named, undefined);
  await dana.api("refer_family", { id: past, note: "Kind and on time" });
  const { referrals } = await seen(marcus, ahead);
  assert.deepEqual(referrals.list.map((r) => r.note), ["Kind and on time"], "one each");
  assert.equal((await seen(hannah, ahead)).referrals, null);
  assert.equal((await seen(dana, past)).referrals, null, "not once it is over");
  const me = (await hannah.get("/auth/me")).data.me.id;
  assert.equal((await marcus.api("member", { id: me })).data.member.referrals, null, "nor on their page");
  assert.equal((await hannah.api("member", { id: me })).data.member.referrals.list.length, 1);
  assert.ok((await hannah.api("notices")).data.notices.some((n) => n.kind === "family"));
  // Once the request is declined they are gone from it.
  await w.db.query("update requests set status = 'declined' where id = $1", [ahead]);
  assert.equal((await seen(marcus, ahead)).referrals, null);
  await w.db.query("update requests set status = 'sent' where id = $1", [ahead]);
  // Only the family removes one, for good.
  const { id } = referrals.list[0];
  assert.equal((await marcus.api("drop_family_referral", { id })).status, 404);
  assert.equal((await hannah.api("drop_family_referral", { id })).status, 200);
  assert.deepEqual((await seen(marcus, ahead)).referrals, { list: [], dropped: 1 });
  assert.equal((await seen(dana, past)).may_refer, false);
  assert.equal((await dana.api("refer_family", { id: past, note: "Again" })).status, 404);
});

test("a request is between two parents and nobody else", async () => {
  const w = await makeWorld();
  const hannah = await signedIn(w, "hannah@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const marcus = await signedIn(w, "marcus@example.com");
  const leo = await sitterId(w, "Leo");
  const day = saturday();
  const sent = await hannah.api("send_request", { sitter_id: leo, day, start: "18:00", end: "21:00", who: { preschool: 1, school: 1, dragon: 4 }, pets: { cat: 2, small_dog: "x" }, note: "Could Leo sit on Friday?" });
  assert.equal(sent.status, 200);
  assert.equal((await hannah.api("send_request", { sitter_id: leo, who: { school: 4 } })).data.reason, "too_many_kids");
  // A count with no ages would get past the ages a sitter watches.
  assert.equal((await hannah.api("send_request", { sitter_id: leo, kids: 1, day: saturday(), start: "18:00", end: "20:00" })).data.reason, "kids");
  assert.equal(sent.data._mail, undefined, "the email is sent from the server and not handed to the page");
  const mail = w.outbox.at(-1);
  assert.equal(mail.to, "dana@example.com");
  assert.equal(mail.subject, "Hannah Goldberg would like to hire Leo");
  assert.doesNotMatch(mail.html, /Could Leo sit/, "an email never carries what was written");
  const id = sent.data.id;

  assert.equal((await marcus.api("request", { id })).status, 404);
  assert.equal((await marcus.api("send_message", { id, body: "Hello" })).status, 404);
  assert.equal((await marcus.api("decide_request", { id, accept: true })).status, 404);
  assert.equal((await hannah.api("decide_request", { id, accept: true })).status, 404, "only the sitter's parent decides");

  let seen = (await dana.api("request", { id })).data.request;
  assert.equal(seen.other.name, "Hannah Goldberg");
  assert.equal(seen.phone, "", "no phone number before it is accepted");
  assert.equal(seen.rate, 21, "18 an hour for one kid and 3 more for the second");
  assert.ok(seen.note, "what she wrote with it");
  assert.equal((await dana.api("decide_request", { id, accept: true })).status, 200);
  seen = (await hannah.api("request", { id })).data.request;
  assert.equal(seen.status, "accepted");
  assert.equal(seen.phone, "718 555 0142");

  assert.equal((await hannah.api("feedback", { id, hire_again: true })).status, 404, "not before the day");
  await w.db.query("update requests set day = sbs_today() where id = $1", [id]);
  assert.equal((await dana.api("feedback", { id, hire_again: true })).status, 404, "only the parent who hired");
  assert.equal((await hannah.api("feedback", { id, hire_again: true })).status, 200);
  assert.equal((await dana.api("request", { id })).data.request.hire_again, true, "his parent sees it");

  // His parent says whether he would babysit for her again, and only she is told.
  assert.equal((await hannah.api("feedback", { id, sit_again: true })).status, 404, "only the sitter's parent");
  assert.equal((await dana.api("feedback", { id, sit_again: "maybe" })).status >= 400, true);
  assert.equal((await dana.api("feedback", { id, sit_again: true })).status, 200);
  for (const b of [dana, hannah]) assert.equal((await b.api("request", { id })).data.request.sit_again, true);

  await w.db.query("update requests set day = current_date + 7 where id = $1", [id]);
  assert.equal((await hannah.api("cancel_request", { id })).status, 200);
  assert.equal((await dana.api("send_message", { id, body: "Too bad" })).data.reason, "closed");
});

test("messages mark the other parent's list, with one email for a run of them", async () => {
  const w = await makeWorld();
  const hannah = await signedIn(w, "hannah@example.com");
  const marcus = await signedIn(w, "marcus@example.com");
  const news = async (b) => (await b.get("/auth/me")).data.me.unread;
  assert.deepEqual(await news(marcus), { notices: 0, bookings: 1, messages: 1 }, "what came with a request is a message too");
  const { id, other } = (await marcus.api("requests")).data.requests[0];
  // It is shown with the request, so seeing that reads it. Looking is not answering, so the booking goes on counting.
  assert.deepEqual((await marcus.api("request", { id })).data.unread, { notices: 0, bookings: 1, messages: 0 });
  const before = w.outbox.length;
  await marcus.api("send_message", { account_id: other.id, body: "She is free." });
  await marcus.api("send_message", { account_id: other.id, body: "I can drop her off." });
  assert.equal(w.outbox.length, before + 1);
  assert.match(w.outbox.at(-1).plain, /\/messages\/acct_/);
  // Messages do not touch the booking, and the booking does not read the messages.
  assert.deepEqual(await news(hannah), { notices: 0, bookings: 0, messages: 1 });
  assert.equal((await hannah.api("requests")).data.requests.find((r) => r.id === id).unread, false);
  await hannah.api("request", { id });
  assert.equal((await news(hannah)).messages, 1);
  const line = (await hannah.api("talks")).data.talks[0];
  assert.deepEqual([line.other.name, line.preview, line.mine, line.unread], ["Marcus C.", "I can drop her off.", false, true]);
  // A search finds words in one's own conversations, and nobody else's.
  assert.deepEqual((await hannah.api("talks", { q: "DROP her" })).data.talks.map((t) => t.preview), ["I can drop her off."]);
  assert.deepEqual((await hannah.api("talks", { q: "100%" })).data.talks, []);
  const { talk, unread } = (await hannah.api("talk", { id: line.other.id })).data;
  assert.equal(unread.messages, 0);
  assert.deepEqual([talk.messages.length, talk.messages[0].about.booking, talk.messages[1].about, talk.bookings[0].id], [3, id, null, id]);
  // The answer is news on the booking alone.
  await marcus.api("decide_request", { id, accept: true });
  assert.deepEqual([await news(hannah), (await news(marcus)).bookings], [{ notices: 0, bookings: 1, messages: 0 }, 0]);
  await hannah.api("request", { id });
  assert.equal((await news(hannah)).bookings, 0);
  // Nobody else has this conversation, and a stranger to both has none.
  const dana = await signedIn(w, "dana@example.com");
  const tomas = await signedIn(w, "tomas@example.com");
  assert.doesNotMatch(JSON.stringify((await dana.api("talks")).data), /drop her off/);
  assert.deepEqual((await tomas.api("talks", { q: "drop her" })).data.talks, []);
  assert.equal((await tomas.api("talk", { id: line.other.id })).status, 404);
  assert.equal((await tomas.api("send_message", { account_id: other.id, body: "Hi" })).status, 404);
});

test("one parent can write to another without asking for a date", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const tomas = await signedIn(w, "tomas@example.com");
  const hannah = await signedIn(w, "hannah@example.com");
  const eli = await sitterId(w, "Eli");
  await letSee(w, "tomas", "priya");
  assert.equal((await priya.api("message_parent", { sitter_id: eli, body: " " })).data.reason, "body");
  const first = await priya.api("message_parent", { sitter_id: eli, body: "Does Eli sit on Sundays?" });
  assert.equal(first.status, 200);
  assert.equal(w.outbox.at(-1).to, "tomas@example.com");
  assert.equal(w.outbox.at(-1).subject, "Priya Shah sent a message about Eli");
  const id = first.data.id;
  const seen = (await tomas.api("request", { id })).data.request;
  assert.deepEqual([seen.status, seen.sitter, seen.other.name, seen.phone], ["chat", "Eli", "Priya Shah", ""]);
  assert.equal((await tomas.api("send_message", { id, body: "Most of them." })).status, 200);
  assert.equal((await priya.api("message_parent", { sitter_id: eli, body: "Thank you." })).data.id, id, "the same conversation");
  assert.equal((await priya.api("talk", { id: await accountId(w, "tomas@example.com") })).data.talk.messages.length, 3);
  assert.ok(!(await priya.api("requests")).data.requests.some((r) => r.id === id), "and it is no booking");
  // Nobody else reads it, nothing in it can be accepted, and it is not a sit.
  assert.equal((await hannah.api("request", { id })).status, 404);
  assert.equal((await tomas.api("decide_request", { id, accept: true })).status, 404);
  assert.equal((await priya.api("sitter", { id: eli })).data.sitter.sits, 0);
  // To a parent with no sitter in mind.
  const plain = await hannah.api("message_parent", { account_id: await accountId(w, "priya@example.com"), body: "Hello from the third grade." });
  assert.equal(plain.status, 200);
  assert.equal(w.outbox.at(-1).subject, "Hannah Goldberg sent a message");
  assert.equal((await hannah.api("message_parent", { account_id: await accountId(w, "hannah@example.com"), body: "Me" })).data.reason, "self");
  assert.equal((await hannah.api("message_parent", { account_id: "acct_doesnotexist0000", body: "Hi" })).status, 404);
});

test("ids are a 4 letter prefix and a nano id", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const me = (await priya.get("/auth/me")).data.me;
  assert.match(me.id, /^acct_[0-9A-Za-z]{16}$/);
  const list = (await priya.api("sitters")).data.sitters;
  for (const s of list) assert.match(s.id, /^sitr_[0-9A-Za-z]{16}$/);
  assert.equal(new Set(list.map((s) => s.id)).size, list.length);
  const sent = await priya.api("send_request", { sitter_id: list[0].id, day: saturday(), start: "10:00", end: "12:00", who: { school: 1 } });
  assert.match(sent.data.id, /^rqst_[0-9A-Za-z]{16}$/);
  // Something that is not an id finds nothing and is never an error.
  assert.equal((await priya.api("sitter", { id: "1; drop table sitters" })).status, 404);
  assert.equal((await priya.api("sitter", { id: "3ab1c2de-0000-4000-8000-000000000000" })).status, 404);
});

test("inviting names the inviter, and someone already here is not invited again", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  assert.equal((await priya.api("invite", { email: "not an email", name: "X" })).data.reason, "email");
  assert.equal((await priya.api("invite", { email: "priya@example.com" })).data.reason, "self");
  const r = await priya.api("invite", { email: "New.Parent@Example.com", name: "Noa Parent" });
  assert.equal(r.status, 200);
  assert.equal(w.outbox.at(-1).to, "new.parent@example.com");
  assert.match(w.outbox.at(-1).subject, /^Priya Shah invited you/);
  const there = await priya.api("invite", { email: "tomas@example.com" });
  assert.equal(there.data.member.name, "Tomas O.");
  const people = (await priya.api("people")).data;
  assert.ok(people.known.some((p) => p.name === "Tomas O."));
  assert.ok(people.invited.some((i) => i.email === "new.parent@example.com" && !i.account_id));
  assert.equal((await w.one("select sbs_invited_by($1) x", [there.data.member.id])).x.length, 1, "Priya is not added as one who invited him");
});

test("an invitation's name cannot inject markup into the email", async () => {
  const w = await makeWorld();
  const admin = await signedIn(w, ADMIN_EMAIL);
  await admin.api("update_account", { name: 'Evan <img src=x onerror="x">' });
  await admin.api("invite", { email: "z@example.com", name: "Z" });
  assert.doesNotMatch(w.outbox.at(-1).html, /<img/);
});

test("the admin pages are the platform admin's alone", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  for (const a of ["admin_home", "admin_reports", "admin_people", "admin_bookings", "admin_person", "admin_booking", "admin_sitter", "admin_cancel_booking"]) assert.equal((await dana.api(a, { id: await accountId(w, "priya@example.com") })).status, 404, a);
  assert.equal((await dana.api("admin_set_account", { id: await accountId(w, "priya@example.com"), status: "suspended" })).status, 404);
  const admin = await signedIn(w, ADMIN_EMAIL);
  assert.equal((await admin.get("/auth/me")).data.admin, true);
  const o = (await admin.api("admin_home")).data;
  assert.deepEqual(o.waiting, { joining: 0, reports: 1, messages: 0 });
  assert.deepEqual([o.totals.parents, o.totals.sitters, o.points.length >= 12, o.points[0].parents, o.points.reduce((n, x) => n + x.done, 0) <= o.totals.done], [8, 5, true, 8, true]);
  // Another range of dates: what there was at its end, and nothing from after it.
  const past = (await admin.api("admin_home", { from: "2020-01-01", to: "2020-03-01" })).data;
  assert.deepEqual([past.from, past.to, past.totals.parents, past.totals.done, past.parents, past.points.length], ["2020-01-01", "2020-03-01", 0, 0, [], 9]);
  // A month or less has a point for each day of it.
  // The days are those of the time zone asked for, so what came this evening is in today.
  const ago = (n, zone) => new Date(Date.now() - n * 864e5).toLocaleDateString("en-CA", { timeZone: zone });
  for (const zone of ["Pacific/Kiritimati", "Pacific/Pago_Pago", "America/New_York"]) {
    const days = (await admin.api("admin_home", { from: ago(6, zone), to: ago(0, zone), zone })).data;
    // The parents came when this world was made, which is today, or yesterday if midnight there has passed since.
    assert.deepEqual([days.points.length, days.points[0].day, days.points[6].day, days.totals.parents, days.points[0].parents + days.points[1].parents], [7, ago(0, zone), ago(6, zone), 8, 8], zone);
  }
  assert.equal((await admin.api("admin_home", { zone: "'; drop table accounts" })).status, 200, "a time zone that is not one is New York");
  assert.equal((await admin.api("admin_home", { from: "2030-01-01", to: "1999-01-01" })).status, 200, "dates that make no range are put right");
  assert.deepEqual([{ ...o.schools[0], id: /^schl_/.test(o.schools[0].id) }, o.parents[0].name, o.parents[0].hired + o.parents[0].sat > 0, Object.keys(o.totals).sort()], [{ id: true, name: "Maple Street School", families: 5, sitters: 2 }, "Dana Rivera", true, ["canceled", "done", "parents", "sitters"]]);
  assert.equal((await admin.api("admin_reports")).data.reports.length, 1);
  assert.equal((await admin.api("admin_people")).data.people.length, 8);
  assert.equal((await admin.api("admin_set_account", { id: await accountId(w, ADMIN_EMAIL), status: "suspended" })).data.reason, "self");
});

/** Someone new, let in and signed in. */
const join = async (w, email, role = "family") => {
  const b = w.browser();
  await w.db.query("insert into join_requests (email, approved_at) values ($1, now())", [email]);
  assert.equal((await b.post("/auth/start", { email })).status, 200);
  assert.equal((await b.post("/auth/verify", { email, code: w.otps.get(email).code })).status, 200);
  await w.db.query("update accounts set role = $2 where email = $1", [email, role]);
  return b;
};

test("someone let in sees a whole page once its parent says they know them", async () => {
  const w = await makeWorld();
  const v = await signedIn(w, "priya@example.com");
  const schools = (await v.api("schools", { near: "11215" })).data.schools;
  assert.deepEqual(schools.map((s) => s.name), ["Lincoln Middle School", "Maple Street School", "Roosevelt High School", "Parkside Elementary", "Harbor Hill School"], "nearest first, none from Buffalo");
  assert.deepEqual((await v.api("schools", { near: "14201" })).data.schools.map((s) => s.name), ["Lakeside School"]);
  assert.deepEqual((await v.api("schools", { near: "11215", only: "faith" })).data.schools, []);
  // A member finds one by name however far it is.
  const finder = await signedIn(w, "dana@example.com");
  const find = async (text) => (await finder.api("schools", { find: text })).data.schools.map((s) => s.name);
  assert.deepEqual(await find("lakeside"), ["Lakeside School"]);
  assert.deepEqual(await find("Buffalo LAKE"), ["Lakeside School"]);
  assert.deepEqual([await find("x"), await find("%"), await find("no such school")], [[], [], []]);
  // One school, however it is written.
  await w.db.exec("insert into schools (name, city, state, zip, lat, lng) values ('P.S. 107', 'Brooklyn', 'NY', '11215', 40.67, -73.98), ('PS 1070', 'Brooklyn', 'NY', '11215', 40.671, -73.978), ('St. Ann''s School', 'Brooklyn', 'NY', '11201', 40.69, -73.99)");
  for (const text of ["PS 107", "PS107", "ps107", "P.S. 107", "P.S.107", "P S 107", "PS #107", "Public School 107", "107"]) assert.equal((await find(text)).find((n) => /107/.test(n)), "P.S. 107", text);
  assert.deepEqual(await find("PS 107 John W. Kimball"), ["P.S. 107"]);
  // The other way around, whichever way the site has it.
  for (const recorded of ["PS 107", "PS107", "Public School 107", "P.S. 107 John W. Kimball"]) {
    await w.db.query("update schools set name = $1 where name like '%107' or name like '%Kimball'", [recorded]);
    for (const text of ["PS 107", "PS107", "P.S. 107", "P.S.107", "Public School 107"]) assert.equal((await find(text))[0], recorded, text + " for " + recorded);
  }
  await w.db.exec("update schools set name = 'P.S. 107' where name like '%Kimball'");
  await w.db.exec("insert into schools (name, city, state, zip, lat, lng) values ('Saint Mary HS', 'Brooklyn', 'NY', '11201', 40.69, -73.99)");
  for (const text of ["St. Mary High School", "st mary", "Saint Mary", "St Mary H.S."]) assert.deepEqual(await find(text), ["Saint Mary HS"], text);
  assert.deepEqual([await find("saint anns"), await find("Lincoln MS"), await find("lincoln midd")], [["St. Ann's School"], ["Lincoln Middle School"], ["Lincoln Middle School"]]);
  const ps = (await w.one("select id from schools where name = 'P.S. 107'")).id;
  for (const [school, city] of [["PS107", "Brooklyn"], ["Public School 107", "New York"]]) assert.equal((await finder.api("add_school", { school, city, state: "NY", school_zip: "11215" })).data.school.id, ps, "adding it again gives the one there");
  assert.notEqual((await finder.api("add_school", { school: "PS 107", city: "Queens", state: "NY", school_zip: "11427" })).data.school.id, ps, "another town's is another school");
  const maple = schools.find((s) => s.name === "Maple Street School").id;
  const b = await join(w, "new@example.com");
  const me = (await b.get("/auth/me")).data.me;
  assert.deepEqual([me.newcomer, me.role, me.schools], [true, "family", []]);
  assert.equal((await b.api("save_school", { id: maple })).status, 200);
  await b.api("update_account", { name: "Nina New", home: { street: "1 Elm St", apt: "", city: "Brooklyn", state: "NY", zip: "11215" } });
  assert.deepEqual(w.outbox.filter((m) => m.to === ADMIN_EMAIL && /Nina/.test(m.html)), [], "the admin is not written to about each one");
  const [daily] = (await w.one("select sbs_digests($1, date_trunc('day', now()) + interval '16 hours') d", [[ADMIN_EMAIL]])).d;
  assert.deepEqual([daily.kind, daily.period, daily.who.slice(0, 1)], ["digest", "daily", [{ name: "Nina New", school: "Maple Street School" }]]);
  // She is in at once. Of families nobody has joined her to she sees that there is a student, and not who.
  const near = (await b.api("sitters")).data.sitters;
  assert.ok(near.length > 1 && near.every((s) => s.limited));
  const id = await sitterId(w, "Leo");
  const leo = await b.api("sitter", { id });
  assert.deepEqual([leo.status, leo.data.sitter.limited, leo.data.sitter.grade, leo.data.sitter.parent], [200, true, 10, undefined]);
  assert.doesNotMatch(JSON.stringify([near, leo.data]), /Leo|Dana|acct_|Rivera|Lincoln Middle|first_name|about|skills|calendar|address|@example|"zip/);
  for (const [action, body] of [["save", { sitter_id: id, on: true }], ["recommend", { sitter_id: id, relation: "friend", note: "" }]])
    assert.equal((await b.api(action, body)).status, 404, action);
  // Saying she knows Dana shows on the site for Dana, sends nothing, and opens nothing until Dana says so too.
  const dana = await signedIn(w, "dana@example.com");
  const danaId = await accountId(w, "dana@example.com");
  w.outbox.length = 0;
  await b.api("know", { id: danaId, on: true });
  await b.api("know", { id: danaId, on: false });
  await b.api("know", { id: danaId, on: true });
  assert.equal((await b.api("sitter", { id })).data.sitter.limited, true);
  assert.equal((await dana.api("sitters")).data.unread.notices >= 1, true);
  await dana.api("know", { id: me.id, on: true });
  assert.equal((await b.get("/auth/me")).data.me.unread.notices, 1);
  assert.deepEqual(w.outbox, [], "nobody is sent an email for either");
  assert.equal((await b.api("sitter", { id })).data.sitter.first_name, "Leo");
  assert.equal((await b.get("/auth/me")).data.me.newcomer, false);
  assert.equal((await b.api("send_request", { sitter_id: id, day: saturday(), start: "18:00", end: "20:00", who: { school: 1 } })).status, 200);
});

test("inviting someone already here says they are known, and sends nothing", async () => {
  const w = await makeWorld();
  const b = await join(w, "new@example.com");
  await b.api("update_account", { name: "Nina New" });
  const marcus = await signedIn(w, "marcus@example.com");
  assert.equal((await marcus.api("people")).data.left, 100);
  w.outbox.length = 0;
  const r = await marcus.api("invite", { email: "new@example.com", name: "Nina" });
  assert.deepEqual([r.data.member.name, r.data._mail], ["Nina New", undefined]);
  assert.equal((await b.get("/auth/me")).data.me.newcomer, false);
  await marcus.api("invite", { email: "new@example.com", name: "Nina" });
  assert.deepEqual(w.outbox, []);
});

test("a parent says who babysits, and changing their mind takes away only a page never published", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const kid = { name: "Lucy", born: "2014-03", usual: false };
  assert.equal((await priya.api("save_kids", { ...kid, grade: 5, babysits: true })).data.reason, "kid_young");
  const save = async (more) => { const r = await priya.api("save_kids", { ...kid, ...more }); return r.status === 200 ? r.data.kids.find((k) => k.name === "Lucy") : r.data.reason; };
  const lucy = await save({ grade: 7, babysits: true });
  // What was chosen in place of a school is given back, and nothing else is taken for it.
  for (const [no_school, kept] of [["private", "private"], ["none", "none"], ["other", null], [null, null]]) assert.equal((await save({ id: lucy.id, grade: 7, no_school })).no_school, kept);
  assert.deepEqual([lucy.babysits, lucy.sitter, lucy.draft], [true, null, false]);
  assert.equal((await save({ id: lucy.id, grade: 7 })).babysits, true, "kept when nothing is said of it");
  const begin = async () => (await priya.api("save_sitter", { kid_id: lucy.id, parent_is: "mom", draft: true, step: "name" })).data.id;
  const first = await begin();
  assert.equal((await save({ id: lucy.id, grade: 7, babysits: true })).draft, true);
  assert.equal(await save({ id: lucy.id, grade: 5, babysits: true }), "kid_grade");
  const stopped = await save({ id: lucy.id, grade: 5, babysits: false });
  assert.deepEqual([stopped.babysits, stopped.sitter, stopped.grade], [false, null, 5]);
  assert.equal(Number((await w.one("select count(*) n from sitters where id = $1", [first])).n), 0);
  await save({ id: lucy.id, grade: 7, babysits: true });
  const again = await begin();
  await w.db.query("update sitters set draft = false, rate = 10 where id = $1", [again]);
  assert.equal(await save({ id: lucy.id, grade: 7, babysits: false }), "kid_page");
  assert.equal((await priya.api("save_kids", { id: lucy.id, remove: true })).data.reason, "kid_page");
  await w.db.query("update sitters set draft = true where id = $1", [again]);
  assert.equal((await priya.api("save_kids", { id: lucy.id, remove: true })).status, 200);
  assert.equal(Number((await w.one("select count(*) n from sitters where id = $1", [again])).n), 0);
});

test("a family with no connection asks without learning who or when, and a parent says whether they come along", async () => {
  const w = await makeWorld();
  const id = await sitterId(w, "Leo");
  const danaId = await accountId(w, "dana@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const b = await join(w, "new@example.com");
  await b.api("update_account", { name: "Nina New", home: { street: "1 Elm St", apt: "", city: "Brooklyn", state: "NY", zip: "11215" } });
  const day = saturday();
  const ask = (more = {}) => b.api("send_request", { sitter_id: id, day, start: "18:00", end: "21:00", who: { school: 1 }, note: "We moved here in May.", ...more });
  const all = async (rid) => JSON.stringify([(await b.api("request", { id: rid })).data, (await b.api("requests")).data, (await b.api("talk", { id })).data, (await b.api("talks")).data, (await b.api("sitters")).data, (await b.api("sitter", { id })).data, w.outbox.filter((m) => m.to === "new@example.com")]);
  // Only families we know closes the page, and with it the asking.
  await dana.api("save_sitter", { id, visible_to: "known" });
  assert.equal((await ask()).status, 404);
  await dana.api("save_sitter", { id, visible_to: "everyone" });
  // Leo starts at 10 that day. She is not told, and Dana is.
  assert.equal((await ask({ start: "08:00", end: "15:00" })).data.reason, "too_long");
  w.outbox.length = 0;
  const first = (await ask({ start: "08:00", end: "11:00", repeat: 4 })).data;
  assert.equal(first.skipped.length, 0);
  assert.match(w.outbox.at(-1).html, /Nina New is a parent on Student Babysitters\. You have no connection to them yet\. Before you accept, you say whether you will go along\./);
  const seen = (await dana.api("request", { id: first.id })).data.request;
  assert.deepEqual([seen.sitter, seen.stranger, !seen.with_adult, seen.usual, seen.dates.length, seen.about.hired, seen.about.schools, seen.tie.mutual], ["Leo", true, true, false, 0, 0, [], 0]);
  assert.equal((await b.api("sitter", { id })).data.sitter.my_request, first.id);
  assert.equal((await b.api("sitter", { id })).data.sitter.limited, true, "asking opens nothing");
  assert.equal((await ask()).data.reason, "asked", "one at a time");
  assert.equal((await b.api("change_request", { id: first.id, day, start: "07:00", end: "10:00" })).status, 200, "nor does moving it say anything");
  const mine = (await b.api("request", { id: first.id })).data.request;
  assert.deepEqual([mine.sitter, mine.parent_is, mine.usual, mine.about], ["the 10th grader", null, null, null]);
  // Nor whose student it is, wherever she looks, though she can name Dana and says she knows her.
  assert.deepEqual(mine.other, { id: null, key: id, name: "the 10th grader's parent", newcomer: false });
  const before = JSON.stringify((await b.api("sitter", { id })).data);
  await b.api("know", { id: danaId, on: true });
  assert.equal(JSON.stringify((await b.api("sitter", { id })).data), before, "saying she knows Dana changes nothing on the page");
  assert.doesNotMatch(await all(first.id), /Dana|acct_/);
  assert.deepEqual((await b.api("member", { id: danaId })).data.member.sitters, [], "nor does Dana's page say she has a student who babysits");
  assert.deepEqual((await b.api("member", { id: danaId })).data.member.activity.map((x) => x.kind), ["said"], "nor that she was asked for one");
  assert.deepEqual((await dana.api("member", { id: await accountId(w, "new@example.com") })).data.member.activity.map((x) => x.kind).sort(), ["booking", "says"], "while Dana sees both");
  assert.equal((await b.api("talk", { id: danaId })).status, 404, "nor that there is a conversation with her");
  // She writes to Dana by name as well. That is another conversation.
  const wrote = await b.api("message_parent", { sitter_id: id, body: "Hello from a new family" });
  assert.equal(wrote.data.with, id);
  await b.api("message_parent", { account_id: danaId, body: "Are you the Dana from the garden?" });
  assert.equal((await b.api("send_message", { thread: id, body: "We live close by" })).status, 200);
  const lines = (await b.api("talks")).data.talks;
  assert.deepEqual(lines.map((t) => t.other.id).sort(), [danaId, null].sort());
  assert.deepEqual((await b.api("talk", { id })).data.talk.messages.map((m) => m.body), ["We moved here in May.", "Hello from a new family", "We live close by"]);
  assert.deepEqual((await b.api("talk", { id: danaId })).data.talk.messages.map((m) => m.body), ["Are you the Dana from the garden?"]);
  assert.equal((await dana.api("talks")).data.talks.filter((t) => t.other.id === seen.other.id).length, 1, "Dana, who can name her, has one");
  await dana.api("decide_request", { id: first.id, accept: false });
  const refused = w.outbox.filter((m) => m.to === "new@example.com").at(-1);
  assert.equal(refused.subject, "The 10th grader cannot babysit for you");
  assert.match(refused.html, /The 10th grader(?:'|&#39;)s parent declined your request/);
  assert.doesNotMatch(refused.html, /Dana|acct_/);
  // A message from Dana gives her name, and the two conversations are one.
  await dana.api("send_message", { id: first.id, body: "Not that early, sorry." });
  await dana.api("message_parent", { account_id: seen.other.id, body: "Another day?" });
  await dana.api("send_message", { id: wrote.data.id, body: "Ask about a Sunday." });
  assert.equal((await b.api("talk", { id })).data.talk.other.id, danaId);
  assert.equal((await b.api("talks")).data.talks.length, 1);
  assert.equal((await b.api("request", { id: first.id })).data.request.other.name, "Dana R.");
  assert.ok(w.outbox.some((m) => m.to === "new@example.com" && m.subject === "The 10th grader cannot babysit for you"));
  assert.doesNotMatch(await all(first.id), /Leo\b|Rivera|"calendar"|swim|lifeguard/i);
  // Once accepted she knows who is coming.
  const next = (await ask()).data.id;
  assert.equal((await dana.api("decide_request", { id: next, accept: true })).data.reason, "going", "she says first whether she goes along");
  assert.equal((await dana.api("decide_request", { id: next, accept: true, with_adult: "yes" })).data.reason, "going");
  assert.equal((await dana.api("decide_request", { id: next, accept: true, with_adult: true })).status, 200);
  assert.match(w.outbox.find((m) => m.to === "new@example.com" && /can babysit/.test(m.subject)).html, /They will come along\./);
  const booked = (await b.api("request", { id: next })).data.request;
  assert.deepEqual([booked.sitter, booked.with_adult, booked.parent_is, booked.other.name], ["Leo", true, "mom", "Dana Rivera"]);
  // After it has happened the two know each other, and nobody comes along.
  await w.db.query("update requests set day = current_date - 2 where id = $1", [next]);
  const again = (await ask({ day: saturday() })).data.id;
  assert.deepEqual([(await dana.api("request", { id: again })).data.request].map((r) => [r.stranger, r.with_adult, r.tie.known]), [[false, false, true]]);
});

test("a parent is found by whole name, unless they hold it back", async () => {
  const w = await makeWorld();
  await w.db.exec("update accounts set initial_only = false");
  const b = await join(w, "new@example.com");
  await b.api("update_account", { name: "Nina New" });
  const find = async (name) => (await b.api("find_parent", { name })).data;
  const danaId = await accountId(w, "dana@example.com");
  for (const name of ["Dana Rivera", "  dána   M. RIVERA "]) assert.deepEqual((await find(name)).people.map((p) => [p.id, p.name, p.why, p.common]), [[danaId, "Dana Rivera", "", 0]], name);
  assert.deepEqual((await find("Dana Riv")).people, [], "not by part of a name");
  assert.equal((await find("Dana")).reason, "full_name");
  assert.doesNotMatch(JSON.stringify(await find("Dana Rivera")), /Leo|sitter|miles|@example|address/);
  const maple = (await w.one("select id from schools where name = 'Maple Street School'")).id;
  await b.api("save_school", { id: maple });
  assert.deepEqual((await find("Dana Rivera")).people.map((p) => [p.why, p.at]), [["school", "Maple Street School"]]);
  await w.db.query("update accounts set initial_only = true where id = $1", [danaId]);
  assert.deepEqual((await find("Dana Rivera")).people, []);
  await w.db.query("update accounts set initial_only = false where id = $1", [danaId]);
  await w.db.query("insert into blocks (account_id, other_id) select $1, id from accounts where email = 'new@example.com'", [danaId]);
  assert.deepEqual((await find("Dana Rivera")).people, []);
  for (let i = 0; i < 30; i++) await find("No Body");
  assert.equal((await find("Dana Rivera")).reason, "slow_down");
});

test("a new account cannot go through schools or block one parent after another, and the admin hears of several schools", async () => {
  const w = await makeWorld();
  const b = await join(w, "new@example.com");
  await b.api("update_account", { name: "Nina New" });
  await w.db.exec("insert into schools (kind, name, city, state, zip) select 'school', 'Test School ' || n, 'Brooklyn', 'NY', '11215' from generate_series(1, 12) n");
  const ids = (await w.db.query("select id from schools where name like 'Test School %' order by name")).rows.map((r) => r.id);
  w.outbox.length = 0;
  const add = async (id) => (await b.api("save_school", { id })).status;
  for (const id of ids.slice(0, 5)) assert.equal(await add(id), 200);
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]), [[ADMIN_EMAIL, "Nina New is new and has added several schools"]]);
  assert.notEqual(await add(ids[5]), 200);
  assert.notEqual((await b.api("add_school", { school: "Test School 7", city: "Brooklyn", state: "NY", school_zip: "11215" })).status, 200, "nor by typing the name");
  // Taking one off and adding the next runs out too.
  let more = 0;
  for (const id of ids.slice(5)) { await b.api("save_school", { id: ids[more], remove: true }); if (await add(id) === 200) more++; }
  assert.equal(more, 3);
  // Blocks of parents with whom there is nothing between.
  await w.db.exec("insert into accounts (email, name, welcomed_at) select 'p' || n || '@example.com', 'Parent ' || n, now() from generate_series(1, 7) n");
  const parents = (await w.db.query("select id from accounts where email like 'p_@example.com' order by email")).rows.map((r) => r.id);
  const block = async (id) => (await b.api("block", { id, on: true })).status;
  for (const id of parents.slice(0, 5)) assert.equal(await block(id), 200);
  assert.equal(await block(parents[5]), 429);
  await w.db.query("insert into connections (account_id, other_id) select $1, id from accounts where email = 'new@example.com'", [parents[6]]);
  assert.equal(await block(parents[6]), 200, "one who has reached out can always be blocked");
});

test("one degree away opens the whole page only through a parent the sitter's own parent knows", async () => {
  const w = await makeWorld();
  await w.db.exec("delete from connections; delete from invitations; delete from requests; delete from link_visits; delete from referral_asks");
  const [dana, priya, tomas] = [await signedIn(w, "dana@example.com"), await signedIn(w, "priya@example.com"), await signedIn(w, "tomas@example.com")];
  const [d, p, t] = [await accountId(w, "dana@example.com"), await accountId(w, "priya@example.com"), await accountId(w, "tomas@example.com")];
  const leo = await sitterId(w, "Leo");
  const whole = async () => (await tomas.api("sitter", { id: leo })).data.sitter.limited !== true;
  // Whatever Tomas says, and whoever says they know Dana, opens nothing.
  await tomas.api("know", { id: p, on: true });
  await tomas.api("know", { id: d, on: true });
  await priya.api("know", { id: d, on: true });
  await priya.api("know", { id: t, on: true });
  assert.equal(await whole(), false, "Dana has not said she knows Priya");
  await dana.api("know", { id: p, on: true });
  assert.equal(await whole(), true);
  const s = (await tomas.api("sitter", { id: leo })).data.sitter;
  assert.equal(s.tie.mutual, 1);
  assert.doesNotMatch(JSON.stringify(s.tie), /Priya/, "who it is is not said");
  const { id } = (await tomas.api("send_request", { sitter_id: leo, day: saturday(), start: "18:00", end: "21:00", who: { school: 1 } })).data;
  const r = (await dana.api("request", { id })).data.request;
  assert.deepEqual([r.stranger, r.with_adult, r.tie.mutual], [false, false, 1]);
  await dana.api("decide_request", { id, accept: false });
  // It ends with either of the two, with a block, and for a page kept for families they know.
  await priya.api("know", { id: t, on: false });
  assert.equal(await whole(), false);
  await priya.api("know", { id: t, on: true });
  await dana.api("block", { id: p, on: true });
  assert.equal(await whole(), false);
  await dana.api("block", { id: p, on: false });
  await dana.api("know", { id: p, on: true });
  assert.equal(await whole(), true);
  await dana.api("save_sitter", { id: leo, visible_to: "known" });
  assert.equal((await tomas.api("sitter", { id: leo })).status, 404);
});

test("a group is shown only to the families in it, and is never a kid's school", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const priya = await signedIn(w, "priya@example.com");
  const admin = await signedIn(w, ADMIN_EMAIL);
  const add = async (b, school, what) => (await b.api("add_school", { school, what, city: "Brooklyn", state: "NY", school_zip: "11215" })).data;
  const church = (await add(dana, "Saint Ann", "faith")).school;
  assert.equal(church.kind, "faith");
  assert.match(w.outbox.at(-1).html, /Place of worship/);
  assert.notEqual((await add(dana, "Saint Ann", "school")).school.id, church.id, "its school may have the same name");
  assert.equal((await add(priya, "St Ann", "faith")).school.id === church.id || (await add(priya, "Saint Ann", "faith")).school.id === church.id, true);
  const near = async (only) => (await dana.api("schools", { near: "11215", ...(only ? { only } : {}) })).data.schools.map((s) => s.id).includes(church.id);
  assert.deepEqual([await near(), await near("school")], [true, false]);
  const kid = { name: "Ivy", born: "2018-03", grade: 2, usual: true };
  assert.equal((await dana.api("save_kids", { ...kid, school_id: church.id })).status >= 400, true);
  const seenBy = async (b) => (await b.api("member", { id: await accountId(w, "dana@example.com") })).data.member.schools.map((s) => s.id).includes(church.id);
  assert.equal(await seenBy(priya), true, "both have it");
  assert.equal((await priya.api("save_school", { id: church.id, remove: true })).status, 200);
  await w.db.query("select sbs_open_to($1, $2)", [await accountId(w, "priya@example.com"), await accountId(w, "dana@example.com")]).then((x) => assert.equal(x.rows[0].sbs_open_to, true, "they know each other"));
  assert.equal(await seenBy(priya), false, "and still do not see a group they are not in");
  assert.equal((await dana.api("save_kids", { ...kid, school_id: (await w.one("select id from schools where name = 'Maple Street School'")).id })).status, 200);
  const maple = (await admin.api("admin_schools")).data.schools.find((s) => s.name === "Maple Street School");
  const edit = (what) => admin.api("admin_edit_school", { id: maple.id, name: maple.name, city: maple.city, state: maple.state, school_zip: maple.zip, what });
  assert.equal((await edit("sports")).data.reason, "kids_school");
  assert.equal((await edit("school")).status, 200);
});

test("asking to join puts someone on the list, and never says who is a member or invited", async () => {
  const w = await makeWorld();
  const b = w.browser();
  const ask = (body) => b.post("/auth/join", { name: "Nina New", email: "x@example.com", zip: "11215", wants: "family", agree: true, ...body });
  for (const bad of [{ name: "" }, { email: "x" }, { zip: " " }, { zip: "1121" }, { zip: "00000" }, { wants: "" }, { wants: "x" }, { agree: false }, { name: "Student Babysitters" }, { name: "call 555 123 4567" }]) assert.equal((await ask(bad)).status, 400, JSON.stringify(bad));
  assert.equal((await ask({ website: "http://spam" })).status, 200);
  assert.equal(w.outbox.length, 0, "a script gets nothing");
  const said = await ask();
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]), [[ADMIN_EMAIL, "Nina New asked to join"]]);
  // Again, under another name, changes nothing and sends nothing.
  await ask({ name: "Someone Else" });
  assert.equal(w.outbox.length, 1);
  assert.equal((await w.one("select name from join_requests")).name, "Nina New");
  assert.equal(w.users.has("x@example.com"), false, "nobody waiting has a sign-in");
  await b.post("/auth/start", { email: "x@example.com" });
  assert.equal(w.outbox.length, 1, "and cannot sign in");
  // A member gets a way in, and is not put on the list. So does someone invited.
  const dana = await signedIn(w, "dana@example.com");
  await dana.api("invite", { email: "guest@example.com", name: "Gus Guest" });
  w.outbox.length = 0;
  for (const email of ["leah@example.com", "guest@example.com"]) assert.deepEqual([(await ask({ email })).status, (await ask({ email })).data], [200, said.data]);
  assert.deepEqual([...new Set(w.outbox.map((m) => m.to + ": " + m.subject))], ["leah@example.com: Sign in to Student Babysitters", "guest@example.com: Sign in to Student Babysitters"]);
  assert.equal((await w.one("select count(*)::int n from join_requests")).n, 1);
  assert.deepEqual((await b.post("/auth/start", { email: "nobody@example.com" })).data, (await b.post("/auth/start", { email: "dana@example.com" })).data);
  await w.db.query("update accounts set status = 'suspended' where email = 'priya@example.com'");
  const n = w.outbox.length;
  await ask({ email: "priya@example.com" });
  assert.equal(w.outbox.length, n);
});

test("the admin lets people in, and their sign-up has what they wrote", async () => {
  const w = await makeWorld();
  const b = w.browser();
  for (const [name, email, zip, wants] of [["Nina New", "nina@example.com", "11215", "both"], ["Omar Old", "omar@example.com", "14201", "family"], ["Pia Past", "pia@example.com", "14201", "sitter"]]) assert.equal((await b.post("/auth/join", { name, email, zip, wants, agree: true })).status, 200);
  const admin = await signedIn(w, ADMIN_EMAIL);
  const dana = await signedIn(w, "dana@example.com");
  for (const action of ["admin_list", "admin_let_in", "admin_drop_asker", "admin_school_link"]) assert.equal((await dana.api(action, { emails: ["nina@example.com"] })).status, 404, "the admin alone");
  const list = (await admin.api("admin_list")).data;
  assert.deepEqual([list.waiting.joining, list.people.map((p) => [p.name, p.zip, p.wants])], [3, [["Nina New", "11215", "both"], ["Omar Old", "14201", "family"], ["Pia Past", "14201", "sitter"]]]);
  assert.equal((await w.one("select sbs_digest(now()) d")).d.open.joining, 3);
  w.outbox.length = 0;
  assert.equal((await admin.api("admin_let_in", { emails: [] })).status, 404);
  assert.equal((await admin.api("admin_let_in", { emails: Array(11).fill("nina@example.com") })).status, 404, "ten at a time");
  assert.equal((await admin.api("admin_let_in", { emails: ["nina@example.com", "omar@example.com"] })).data.waiting.joining, 1);
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]).sort(), [["nina@example.com", "Your spot on Student Babysitters is ready!"], ["omar@example.com", "Your spot on Student Babysitters is ready!"]]);
  assert.match(w.outbox.find((m) => m.to === "nina@example.com").plain, /Hi Nina,[\s\S]*14 days[\s\S]*Set up my account: http[\s\S]*Just reply to this email\.\n\nEvan\nStudent Babysitters/);
  assert.match(w.outbox[0].html, /\/login#email=/);
  assert.equal((await admin.api("admin_drop_asker", { email: "pia@example.com" })).status, 200);
  assert.equal((await admin.api("admin_drop_asker", { email: "pia@example.com" })).status, 404);
  const nina = await signedIn(w, "nina@example.com");
  const { me } = (await nina.get("/auth/me")).data;
  assert.deepEqual([me.name, me.zip, me.role, me.located, me.schools, me.newcomer, me.welcomed], ["Nina New", "11215", "sitter", false, [], true, false]);
  assert.deepEqual((await admin.api("admin_list")).data.people.map((p) => p.name), ["Omar Old"], "until they sign in");
  // Two weeks on Omar's spot is gone.
  await w.db.exec("update join_requests set approved_at = now() - interval '15 days'");
  w.outbox.length = 0;
  await b.post("/auth/start", { email: "omar@example.com" });
  assert.equal(w.outbox.length, 0);
  await b.post("/auth/join", { name: "Omar Old", email: "omar@example.com", zip: "14201", wants: "family", agree: true });
  assert.deepEqual([w.outbox.map((m) => m.to), (await admin.api("admin_list")).data.waiting.joining], [[ADMIN_EMAIL], 1]);
  // One who does not ask again goes to the end of the list by himself, with no sign-in, and may be let in once more.
  await b.post("/auth/join", { name: "Wanda Waits", email: "wanda@example.com", zip: "14201", wants: "family", agree: true });
  await admin.api("admin_let_in", { emails: ["omar@example.com"] });
  await b.post("/auth/start", { email: "omar@example.com" });
  assert.ok(w.users.has("omar@example.com"));
  await w.db.exec("update join_requests set approved_at = now() - interval '15 days' where approved_at is not null");
  await b.post("/tasks/daily");
  assert.deepEqual((await admin.api("admin_list")).data.people.map((p) => [p.name, p.approved_at]), [["Wanda Waits", null], ["Omar Old", null]]);
  assert.equal(w.users.has("omar@example.com"), false);
  await admin.api("admin_let_in", { emails: ["omar@example.com"] });
  w.outbox.length = 0;
  await b.post("/auth/start", { email: "omar@example.com" });
  assert.deepEqual(w.outbox.map((m) => m.to), ["omar@example.com"]);
  await w.db.exec("delete from join_requests where email = 'wanda@example.com'");
  // An invitation from a member skips the list.
  await dana.api("invite", { email: "omar@example.com", name: "" });
  assert.equal((await (await signedIn(w, "omar@example.com")).get("/auth/me")).data.me.name, "Omar Old");
});

test("a question from the contact page goes to the admin, who can reply to it", async () => {
  const w = await makeWorld();
  const v = w.browser();
  const ask = (b, more = {}) => b.post("/auth/ask", { name: "Vera Visitor", email: "Vera@example.com", topic: "press", text: "Line one <b>\nLine two", ...more });
  for (const bad of [{ name: "" }, { email: "vera" }, { text: " " }]) assert.equal((await ask(v, bad)).status, 400, JSON.stringify(bad));
  assert.equal((await ask(v, { website: "x" })).status, 200);
  assert.equal(w.outbox.length, 0);
  assert.equal((await ask(v)).status, 200);
  const [m] = w.outbox;
  assert.deepEqual([m.to, m.subject, m.headers["Reply-To"]], [ADMIN_EMAIL, "Question from Vera Visitor", ["<vera@example.com>"]]);
  assert.ok(m.html.includes("Line one &lt;b&gt;<br>Line two") && m.html.includes("Schools, press or partnerships"));
  // A member is who their account says, whatever the page sent.
  const dana = await signedIn(w, "dana@example.com");
  w.outbox.length = 0;
  assert.equal((await ask(dana, { topic: "nonsense" })).status, 200);
  assert.deepEqual([w.outbox[0].headers["Reply-To"], /Vera/.test(w.outbox[0].html), /\/admin\/parents\//.test(w.outbox[0].html), /Something else/.test(w.outbox[0].html)], [["<dana@example.com>"], false, true, true]);
  // An admin who stopped emails still gets it, one that cannot leave is said, and there is an end to it.
  w.trouble = (url) => (url.includes("cloudmailin") ? 500 : 0);
  const quiet = console.error;
  console.error = () => {};
  assert.equal((await ask(v)).status, 503);
  console.error = quiet;
  w.trouble = null;
  for (let i = 0; i < 3; i++) assert.equal((await ask(v)).status, 200);
  assert.match((await ask(v)).data.error, /Try again tomorrow/);
  assert.equal((await w.one("select count(*)::int n from audit_log where action = 'ask_us' and actor_id like '%@%'")).n, 0);
  await w.db.exec("update audit_log set created_at = now() - interval '91 days'");
  await v.post("/tasks/daily");
  assert.equal((await w.one("select count(*)::int n from audit_log where action = 'ask_us'")).n, 0);
});

test("a school's link lets people in with that school, until it is replaced or turned off", async () => {
  const w = await makeWorld();
  const admin = await signedIn(w, ADMIN_EMAIL);
  const maple = (await admin.api("admin_schools")).data.schools.find((s) => s.name === "Maple Street School");
  assert.equal(maple.link, null);
  const set = async (on) => (await admin.api("admin_school_link", { id: maple.id, on })).data.token;
  const first = await set(true);
  const v = w.browser();
  const card = async (token) => (await v.get("/auth/school?token=" + token)).data;
  assert.deepEqual([await card(first), await card("0000000000000000"), await card("no")], [{ school: { name: "Maple Street School" } }, { school: null }, { school: null }]);
  // Someone waiting skips the list, and keeps the name they gave.
  await v.post("/auth/join", { name: "Nina New", email: "nina@example.com", zip: "11215", wants: "both", agree: true });
  await v.post("/auth/start", { email: "nina@example.com", link: first });
  await v.post("/auth/verify", { email: "nina@example.com", code: w.otps.get("nina@example.com").code });
  const { me } = (await v.get("/auth/me")).data;
  assert.deepEqual([me.name, me.schools.map((s) => s.name), me.newcomer], ["Nina New", ["Maple Street School"], true]);
  // A member who opens it has nothing changed.
  await w.browser().post("/auth/start", { email: "priya@example.com", link: first });
  assert.equal((await w.one("select count(*)::int n from join_requests")).n, 0);
  const second = await set(true);
  assert.notEqual(second, first);
  w.outbox.length = 0;
  await w.browser().post("/auth/start", { email: "late@example.com", link: first });
  assert.deepEqual([w.outbox.length, (await card(first)).school], [0, null]);
  await set(false);
  await w.browser().post("/auth/start", { email: "late@example.com", link: second });
  assert.equal(w.outbox.length, 0);
  // A link outlives a merge.
  const third = await set(true);
  const other = (await admin.api("admin_schools")).data.schools.find((s) => s.name === "Parkside Elementary");
  assert.equal((await admin.api("admin_merge_school", { id: maple.id, into: other.id })).status, 200);
  assert.deepEqual(await card(third), { school: { name: "Parkside Elementary" } });
  // So many a day by one link.
  await w.db.query("insert into audit_log (actor_id, action) select $1, 'school_link' from generate_series(1, 300)", [other.id]);
  await w.browser().post("/auth/start", { email: "late@example.com", link: third });
  assert.equal(w.outbox.length, 0);
});

test("a new school counts at once, and the admin merges or removes it after", async () => {
  const w = await makeWorld();
  const rae = await join(w, "rae@example.com", "sitter");
  await rae.api("update_account", { name: "Rae Brooks" });
  const dana = await signedIn(w, "dana@example.com");
  const admin = await signedIn(w, ADMIN_EMAIL);
  const add = async (b, school) => (await b.api("add_school", { school, city: "Queens", state: "ny", school_zip: "11427" })).data.school.id;
  const kid = (b, name, school_id, id) => b.api("save_kids", { ...(id ? { id } : {}), name, born: "2016-03", grade: 4, usual: true, school_id });
  const oak = await add(rae, "Oak Lane School");
  assert.ok((await dana.api("schools", { near: "11427" })).data.schools.some((s) => s.id === oak), "offered to everyone");
  assert.equal((await w.one("select sbs_digest(now() - interval '1 hour') d")).d.new.schools, 2, "the summary counts it and the sample one");
  const other = await add(dana, "Oak Ln Elementary");
  await kid(rae, "Kit", oak);
  await kid(dana, "Ana", other);
  const schoolsOf = async (b) => { const { me } = (await b.get("/auth/me")).data; return [me.kids.at(-1).school && me.kids.at(-1).school.name, me.schools.some((s) => s.id === oak), me.schools.some((s) => s.id === other)]; };
  assert.deepEqual(await schoolsOf(dana), ["Oak Ln Elementary", false, true]);
  const listed = (await admin.api("admin_schools")).data.schools.find((s) => s.id === oak);
  assert.deepEqual([listed.by.name, listed.families, !!listed.at], ["Rae Brooks", 1, true]);
  for (const action of ["admin_merge_school", "admin_remove_school"]) assert.equal((await dana.api(action, { id: other, into: oak })).status, 404, "the admin alone");
  assert.equal((await admin.api("admin_merge_school", { id: other, into: other })).status, 404);
  const church = (await dana.api("add_school", { school: "Saint Ann", what: "faith", city: "Queens", state: "NY", school_zip: "11427" })).data.school.id;
  assert.equal((await admin.api("admin_merge_school", { id: other, into: church })).data.reason, "kids_school");
  assert.equal((await admin.api("admin_merge_school", { id: other, into: oak })).status, 200);
  assert.deepEqual(await schoolsOf(dana), ["Oak Lane School", true, false]);
  assert.equal((await rae.api("may_know")).data.people.filter((p) => p.why === "class").length, 1, "two kids in one grade find each other");
  assert.equal((await admin.api("admin_remove_school", { id: oak })).status, 200);
  assert.deepEqual([await schoolsOf(dana), await schoolsOf(rae)], [[null, false, false], [null, false, false]]);
  assert.equal((await rae.get("/auth/me")).data.me.newcomer, true, "adding a school vouches for nobody");
});

test("a new parent shares a link, and confirms who came by it", async () => {
  const w = await makeWorld();
  const rae = await join(w, "rae@example.com", "sitter");
  await rae.api("update_account", { name: "Rae Brooks" });
  const id = (await rae.api("save_sitter", { first_name: "Kit", grade: 9, rate: 10, draft: true, step: "name" })).data.id;
  for (const step of ["kind", "kids", "price"]) await rae.api("save_sitter", { id, step });
  await rae.api("set_hours", { id, hours: { 6: ["10:00", "22:00"] }, max_hours: 6 });
  assert.equal((await rae.api("save_sitter", { id, draft: false, visible_to: "everyone" })).status, 200);
  const priya = await signedIn(w, "priya@example.com");
  assert.equal((await priya.api("sitter", { id })).data.sitter.limited, true, "others do not see whose it is");
  const { token } = (await rae.api("sitter_link", { id })).data;
  const fam = w.browser();
  await fam.post("/auth/start", { email: "fam@example.com", link: token });
  await fam.post("/auth/verify", { email: "fam@example.com", code: w.otps.get("fam@example.com").code });
  await fam.api("update_account", { name: "Fay Family" });
  const asked = (await fam.api("send_request", { sitter_id: id, day: saturday(), start: "18:00", end: "21:00", who: { school: 1 } })).data;
  const who = joinedOf(await rae.api("notices"))[0].id;
  assert.equal((await rae.api("confirm", { id: who, yes: true })).status, 200);
  assert.equal(joinedOf(await rae.api("notices")).length, 0);
  assert.equal((await rae.api("decide_request", { id: asked.id, accept: true })).status, 200);
  const me = (await fam.get("/auth/me")).data.me;
  assert.equal(me.newcomer, true, "someone nobody knows does not make another known");
  assert.equal((await rae.api("people")).data.known.length, 1, "confirming is saying they know them");
  assert.equal((await fam.api("sitter", { id })).data.sitter.first_name, "Kit");
  // Priya is known here, so once she says she knows Rae, Rae is too.
  await priya.api("know", { id: (await rae.get("/auth/me")).data.me.id, on: true });
  assert.equal((await rae.get("/auth/me")).data.me.newcomer, false);
});

test("the admin writes to a parent as the site, who answers, and nobody is connected by it", async () => {
  const w = await makeWorld();
  const [admin, priya, marcus] = [await signedIn(w, ADMIN_EMAIL), await signedIn(w, "priya@example.com"), await signedIn(w, "marcus@example.com")];
  const [me, id] = [await accountId(w, ADMIN_EMAIL), await accountId(w, "priya@example.com")];
  assert.equal((await priya.api("support")).status, 404, "there is nothing until the site writes");
  assert.equal((await priya.api("support_send", { body: "Hello?" })).status, 404);
  assert.equal((await priya.api("admin_message", { id, body: "x" })).status, 404);
  assert.equal((await admin.api("admin_message", { id, body: "" })).data.reason, "body");
  const ties = async () => (await w.one("select (select count(*) from requests)::int r, (select count(*) from connections)::int c, sbs_knows($1, $2) k", [me, id]));
  const before = await ties();
  await w.db.query("insert into blocks (account_id, other_id) values ($1, $2)", [id, me]);
  await priya.api("save_mail", { key: "all", on: false });
  w.outbox.length = 0;
  assert.equal((await admin.api("admin_message", { id, body: "Can you tell us more about Zoe?" })).status, 200);
  await admin.api("admin_message", { id, body: "Any day is fine." });
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]), [["priya@example.com", "A message from Student Babysitters"]], "one email for both, though she blocked him and stopped emails");
  assert.doesNotMatch(w.outbox[0].html, /Zoe|Evan/);
  assert.equal((await priya.get("/auth/me")).data.me.unread.messages >= 1, true);
  const { support } = (await priya.api("talks")).data;
  assert.deepEqual([support.unread, support.mine, support.preview], [true, false, "Any day is fine."]);
  const read = (await priya.api("support")).data;
  assert.deepEqual(read.messages.map((m) => [m.mine, m.signed]), [[false, "Student Babysitters"], [false, "Student Babysitters"]]);
  assert.doesNotMatch(JSON.stringify(read), /Evan|acct_/, "which admin wrote is not said");
  assert.equal((await priya.api("talks")).data.support.unread, false);
  w.outbox.length = 0;
  await priya.api("support_send", { body: "She left at eight." });
  assert.deepEqual([w.outbox[0].to, w.outbox[0].subject], ["evan@example.com", "Priya Shah answered your message"]);
  assert.doesNotMatch(w.outbox[0].html, /left at eight/);
  assert.equal((await admin.api("admin_talks")).data.talks[0].unread, true);
  assert.deepEqual((await admin.api("admin_talk", { id })).data.messages.map((m) => m.mine), [true, true, false]);
  assert.equal((await admin.api("admin_talks")).data.talks[0].unread, false);
  assert.equal((await marcus.api("support")).status, 404);
  assert.deepEqual(await ties(), before);
  await admin.api("admin_set_account", { id, status: "suspended" });
  assert.equal((await admin.api("admin_message", { id, body: "Hello" })).data.reason, "suspended");
});

test("an admin sees who, when and how a booking stands, and nothing the two parents keep to themselves", async () => {
  const w = await makeWorld();
  const [admin, priya, dana] = [await signedIn(w, ADMIN_EMAIL), await signedIn(w, "priya@example.com"), await signedIn(w, "dana@example.com")];
  const leo = await sitterId(w, "Leo");
  await w.db.exec("update accounts set address = '1 Secret Way', phone = '555 000 1111', sit_info = '{\"health\": \"Secret peanut\"}', home = '{\"street\": \"1 Secret Way\", \"city\": \"Brooklyn\", \"state\": \"NY\", \"zip\": \"11215\"}', kids = '[{\"id\": \"kidd_0000000000000001\", \"name\": \"Secretkid\", \"born\": \"2020-01\"}]' where email = 'priya@example.com'");
  const day = saturday();
  const { id } = (await priya.api("send_request", { sitter_id: leo, day, start: "19:00", end: "22:00", who: { school: 1 }, address: "9 Hidden Lane, Brooklyn, NY 11215", note: "Secret words to Dana" })).data;
  await dana.api("decide_request", { id, accept: true });
  const priyaId = await accountId(w, "priya@example.com");
  const seen = [];
  for (const [a, b] of [["admin_home"], ["admin_people"], ["admin_person", { id: priyaId }], ["admin_sitters"], ["admin_bookings"], ["admin_booking", { id }], ["admin_reports"], ["admin_sitter", { id: leo }], ["admin_talks"], ["admin_schools"]]) {
    const r = await admin.api(a, b);
    assert.equal(r.status, 200, a);
    seen.push(JSON.stringify(r.data));
  }
  assert.doesNotMatch(seen.join(), /Secret|Hidden Lane|555 000|kidd_/);
  const person = (await admin.api("admin_person", { id: priyaId })).data.person;
  assert.deepEqual([person.town, person.kids, person.bookings.some((b) => b.id === id)], ["Brooklyn, NY 11215", 1, true]);
  const b = (await admin.api("admin_booking", { id })).data.booking;
  assert.deepEqual([b.sitter, b.hirer.name, b.parent.name, b.status, b.kids, b.address, b.note], ["Leo", "Priya Shah", "Dana Rivera", "accepted", 1, undefined, undefined]);
  // The site moves it, and cancels it, and both parents hear that it was the site.
  w.outbox.length = 0;
  const later = new Date(new Date(day + "T12:00:00").getTime() + 7 * 864e5).toISOString().slice(0, 10);
  assert.equal((await admin.api("admin_move_booking", { id, day, start: "19:00", end: "22:00" })).data.reason, "same");
  assert.equal((await admin.api("admin_move_booking", { id, day: later, start: "13:00", end: "12:00" })).data.reason, "when");
  assert.equal((await admin.api("admin_move_booking", { id, day: later, start: "13:00", end: "16:00" })).status, 200);
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]).sort(), [["dana@example.com", "Student Babysitters changed Leo's booking"], ["priya@example.com", "Student Babysitters changed Leo's booking"]]);
  assert.doesNotMatch(w.outbox.map((m) => m.html).join(), /Hidden Lane|Secret/);
  assert.deepEqual([(await priya.api("request", { id })).data.request].map((r) => [r.day, r.start, r.status]), [[later, "13:00", "accepted"]]);
  assert.equal((await priya.get("/auth/me")).data.me.unread.bookings >= 1 && (await dana.get("/auth/me")).data.me.unread.bookings >= 1, true, "it is news to both");
  w.outbox.length = 0;
  assert.equal((await admin.api("admin_cancel_booking", { id })).status, 200);
  assert.deepEqual(w.outbox.map((m) => m.subject), ["Student Babysitters canceled Leo's booking", "Student Babysitters canceled Leo's booking"]);
  assert.equal((await dana.api("request", { id })).data.request.status, "canceled");
  assert.equal((await admin.api("admin_cancel_booking", { id })).status, 404);
  // The booking's page says what happened to it, the latest first, and names a parent where one did it.
  assert.deepEqual((await admin.api("admin_booking", { id })).data.booking.activity.map((x) => [x.what, x.by]), [["admin_cancel_booking", null], ["admin_move_booking", null], ["accepted", "Dana Rivera"], ["asked", "Priya Shah"]]);
  const again = (await priya.api("send_request", { sitter_id: leo, day, start: "19:00", end: "22:00", who: { school: 1 }, address: "9 Hidden Lane, Brooklyn, NY 11215" })).data.id;
  await priya.api("cancel_request", { id: again });
  assert.deepEqual((await admin.api("admin_booking", { id: again })).data.booking.activity.map((x) => [x.what, x.by]), [["canceled", "Priya Shah"], ["asked", "Priya Shah"]]);
  // One the site called off, by suspending a parent, is not put down to that parent.
  const third = (await priya.api("send_request", { sitter_id: leo, day, start: "19:00", end: "22:00", who: { school: 1 }, address: "9 Hidden Lane, Brooklyn, NY 11215" })).data.id;
  await dana.api("decide_request", { id: third, accept: true });
  await admin.api("admin_set_account", { id: priyaId, status: "suspended" });
  assert.deepEqual((await admin.api("admin_booking", { id: third })).data.booking.activity.map((x) => [x.what, x.by])[0], ["canceled", null]);
  assert.deepEqual((await admin.api("admin_find", { text: "priya" })).data.people, [], "nor can a suspended parent be written to");
  await admin.api("admin_set_account", { id: priyaId, status: "active" });
  assert.deepEqual((await admin.api("admin_find", { text: "PRI shah" })).data.people.map((x) => x.name), ["Priya Shah"]);
  assert.equal((await admin.api("admin_find", { text: "example.com" })).data.people.length, 5);
  // A word begins a name and is not inside one, and a whole name comes before one it begins.
  await w.db.exec("insert into accounts (email, name, welcomed_at) select lower(n) || '@people.test', n || ' Aaron', now() from unnest(array['Adrian', 'Brian', 'Christian', 'Damian', 'Fabian']) n; insert into accounts (email, name, welcomed_at) values ('i@people.test', 'Ian Zorn', now()), ('l@people.test', 'Ann Leeson', now()), ('m@people.test', 'Ann Lee', now())");
  const found = async (text) => (await admin.api("admin_find", { text })).data.people.map((x) => x.name);
  assert.deepEqual([await found("ian"), await found("ann lee"), await found("Ann Lee, m@people.test"), await found(" ")], [["Ian Zorn"], ["Ann Lee", "Ann Leeson"], ["Ann Lee"], []]);
  await w.db.exec("insert into accounts (email, name, welcomed_at) select 'annie' || n || '@gmail.test', 'Annie ' || n, now() from generate_series(1, 6) n; insert into accounts (email, name, welcomed_at) values ('ann@gmail.test', 'Zed Lee-Smith', now())");
  assert.deepEqual([await found("ann@gmail.test"), await found("smith")], [["Zed Lee-Smith"], ["Zed Lee-Smith"]]);
  // A student has a page in Admin, and parents and students are found by school.
  const page = (await admin.api("admin_sitter", { id: leo })).data.sitter;
  assert.deepEqual([page.first_name, page.parent.name, page.hidden, [id, again].every((x) => page.bookings.some((b) => b.id === x)), page.schools.length > 0], ["Leo", "Dana Rivera", false, true, true]);
  const { people, schools } = (await admin.api("admin_people")).data;
  const danaIs = people.find((p) => p.name === "Dana Rivera");
  assert.equal(danaIs.sitters > 0 && danaIs.schools.every((s) => schools.some((x) => x.id === s)) && danaIs.schools.length > 0, true);
  assert.equal((await admin.api("admin_sitters")).data.sitters.find((s) => s.id === leo).schools.length > 0, true);
  for (const a of ["admin_log", "admin_invitations"]) assert.equal((await admin.api(a)).status, 404, a);
});

const marcusSays = async (w, body) => (await signedIn(w, "marcus@example.com")).api("support_send", { body });
test("a report reaches the admin, who can hide the sitter and close it", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const zoe = await sitterId(w, "Zoe");
  assert.equal((await priya.api("report", { sitter_id: zoe, reason: "" })).data.reason, "reason");
  assert.equal((await priya.api("report", { sitter_id: zoe, reason: "Left early without telling me." })).status, 200);
  assert.equal(w.outbox.at(-1).to, "evan@example.com");
  const admin = await signedIn(w, ADMIN_EMAIL);
  assert.match(w.outbox.find((m) => /reported a concern/.test(m.subject)).html, /\/admin\/reports\/rprt_/);
  const listed = (await admin.api("admin_reports")).data.reports.find((r) => r.about === "Zoe");
  const open = async (more) => (await admin.api("admin_report", { id: listed.id, with: more })).data.report;
  const report = await open();
  // Who it is from and about, where it was sent from when the page says, and a conversation with each of the two.
  assert.deepEqual([report.reporter.name, report.sitter.parent.name, report.sent_from, report.parties.map((p) => [p.as, p.person.name])], ["Priya Shah", "Marcus Chen", "", [["reporter", "Priya Shah"], ["about", "Marcus Chen"]]]);
  await priya.api("report", { sitter_id: zoe, reason: "Again.", from: "/sitters/" + zoe });
  await priya.api("report", { sitter_id: zoe, reason: "Again.", from: "https://evil.test/<b>" });
  assert.deepEqual((await w.db.query("select sent_from from reports where reason = 'Again.' order by created_at")).rows.map((r) => r.sent_from), ["/sitters/" + zoe, ""]);
  await w.db.exec("delete from reports where reason = 'Again.'");
  await admin.api("admin_message", { id: report.parties[1].person.id, body: "Can we ask about last week?" });
  // One conversation is given at a time, and an answer is read only once it is.
  await marcusSays(w, "It was a misunderstanding.");
  assert.deepEqual((await open()).parties.map((p) => [p.messages, p.unread]), [[null, false], [null, true]]);
  assert.equal((await admin.api("admin_reports")).data.waiting.messages, 1, "opening the report alone reads nothing");
  await open(await accountId(w, "hannah@example.com"));
  assert.equal((await admin.api("admin_reports")).data.waiting.messages, 1, "nor does naming someone else");
  assert.equal((await open(report.parties[1].person.id)).parties[1].messages.length, 2);
  assert.equal((await admin.api("admin_reports")).data.waiting.messages, 0);
  assert.equal((await admin.api("admin_close_report", { id: report.id, note: "Spoke with both parents." })).status, 200);
  const all = (await admin.api("admin_reports")).data.reports;
  assert.equal(all.filter((r) => r.open).length, 1);
  assert.deepEqual([(await open()).note, (await open()).open], ["Spoke with both parents.", false], "what was done can be read again");
  assert.equal((await admin.api("admin_close_report", { id: report.id, reopen: true })).status, 200);
  assert.deepEqual([(await open()).note, (await open()).open], ["Spoke with both parents.", true]);
  const log = await w.one("select count(*)::int n from audit_log where action = 'admin_close_report'");
  assert.equal(log.n, 1);
});

test("nothing is readable with Supabase's public keys", async () => {
  const w = await makeWorld();
  for (const role of ["anon", "authenticated"]) {
    await w.db.exec("set role " + role);
    await assert.rejects(w.db.query("select * from accounts"), /permission denied/);
    await assert.rejects(w.db.query("select sbs_sitters(null, '{}')"), /permission denied/);
    await assert.rejects(w.db.query("select sbs_me('acct_0000000000000000')"), /permission denied/);
    await w.db.exec("reset role");
  }
});

test("a member saves sitters, and nobody else is told", async () => {
  const w = await makeWorld();
  const hannah = await signedIn(w, "hannah@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const saved = async (b) => (await b.api("sitters", { saved: true })).data.sitters.map((s) => s.first_name);
  assert.deepEqual(await saved(hannah), []);
  assert.deepEqual((await hannah.api("save", { sitter_id: leo, on: true })).data, { ok: true, saved: true });
  await hannah.api("save", { sitter_id: leo, on: true });
  assert.deepEqual(await saved(hannah), ["Leo"]);
  assert.equal((await hannah.api("sitter", { id: leo })).data.sitter.saved, true);
  // Leo's parent sees nothing of it, and cannot save their own sitter.
  assert.equal((await dana.api("save", { sitter_id: leo, on: true })).data.reason, "own");
  assert.doesNotMatch(JSON.stringify((await dana.api("family")).data), /"saved":true/);
  assert.equal((await dana.api("sitter", { id: leo })).data.sitter.saved, false);
  // A paused sitter drops off the list, and cannot be saved.
  await dana.api("save_sitter", { id: leo, first_name: "Leo", grade: 10, rate: 18, level: "sitter", travel_miles: 2, paused: true });
  assert.deepEqual(await saved(hannah), []);
  assert.equal((await hannah.api("save", { sitter_id: leo, on: true })).status, 404);
  await dana.api("save_sitter", { id: leo, first_name: "Leo", grade: 10, rate: 18, level: "sitter", travel_miles: 2 });
  await hannah.api("save", { sitter_id: leo, on: false });
  assert.deepEqual(await saved(hannah), []);
});

test("the invitations page says how many are left today", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  assert.equal((await priya.api("people")).data.left, 100);
  await priya.api("invite", { email: "one@example.com", name: "One" });
  await priya.api("invite", { email: "two@example.com", name: "Two" });
  const people = (await priya.api("people")).data;
  assert.equal(people.left, 98);
  assert.equal(people.invited.filter((i) => !i.account_id).length, 2);
});

test("a member's own picture comes through the site, and only theirs", async () => {
  const w = await makeWorld();
  const none = await w.handle(new Request(w.origin + "/auth/avatar"));
  assert.equal(none.headers.get("Content-Type"), "image/gif");
  assert.equal(w.pictures.length, 0, "a visitor is not looked up");
  const send = async (b) => w.handle(new Request(w.origin + "/auth/avatar", { headers: { Cookie: [...b.jar].map(([k, v]) => k + "=" + v).join("; ") } }));
  const admin = await signedIn(w, ADMIN_EMAIL);
  const mine = await send(admin);
  assert.equal(mine.headers.get("Content-Type"), "image/png");
  assert.match(mine.headers.get("Cache-Control"), /private/);
  assert.match(w.pictures[0], /^[0-9a-f]{64}$/, "the email goes to Gravatar only as a hash");
  // Someone with no picture gets a clear image, never an error.
  const priya = await signedIn(w, "priya@example.com");
  const hers = await send(priya);
  assert.equal(hers.status, 200);
  assert.equal(hers.headers.get("Content-Type"), "image/gif");
  assert.doesNotMatch(JSON.stringify((await priya.get("/auth/me")).data), /[0-9a-f]{64}/);
});

test("a parent limits who sees their sitter", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const who = {};
  for (const name of ["evan", "priya", "hannah", "marcus", "tomas", "leah"]) who[name] = await signedIn(w, name + "@example.com");
  const seenBy = async () => {
    const out = [];
    for (const [name, b] of Object.entries(who)) { const x = await b.api("sitter", { id: leo }); if (x.status === 200 && !x.data.sitter.limited) out.push(name); }
    return out;
  };
  const listed = async (name) => (await who[name].api("sitter", { id: leo })).status === 200;
  const save = (visible_to) => dana.api("save_sitter", { id: leo, first_name: "Leo", grade: 10, rate: 18, level: "sitter", travel_miles: 2, visible_to });
  assert.deepEqual(await seenBy(), ["priya", "hannah", "marcus", "tomas", "leah"], "Dana invited two of them, has had bookings with two others, and Tomas is one degree away");
  assert.ok(await listed("tomas") && await listed("evan"), "every other sees that he is there");
  const asked = (await who.leah.api("send_request", { sitter_id: leo, day: saturday(), start: "13:00", end: "15:00", who: { school: 1 } })).data.id;

  // Parents at Dana's schools, Maple Street and Lincoln, and the parents she knows. Tomas is neither.
  await save("school");
  assert.deepEqual(await seenBy(), ["priya", "hannah", "marcus", "leah"]);
  assert.ok(await listed("evan"));
  assert.equal((await who.tomas.api("sitter", { id: leo })).status, 404);
  assert.equal((await who.tomas.api("save", { sitter_id: leo, on: true })).status, 404);
  assert.equal((await who.tomas.api("send_request", { sitter_id: leo, day: saturday(), start: "16:00", end: "18:00", who: { school: 1 } })).status, 404);
  assert.equal((await who.tomas.api("message_parent", { sitter_id: leo, body: "Hello" })).status, 404);
  assert.equal((await who.tomas.api("recommend", { sitter_id: leo, relation: "neighbor", note: "" })).status, 404);

  // Only the parents Dana knows: she invited Priya and Hannah, Marcus has hired Leo, and she has hired Leah's Nora. Evan invited her, which was his doing.
  await save("known");
  assert.equal(await listed("evan"), false);
  await dana.api("know", { id: (await who.evan.get("/auth/me")).data.me.id, on: true });
  await who.leah.api("cancel_request", { id: asked });
  assert.deepEqual(await seenBy(), ["evan", "priya", "hannah", "marcus", "leah"]);
  // Tomas cannot let himself in by saying he knows Dana.
  const idOf = async (b) => (await b.get("/auth/me")).data.me.id;
  await who.tomas.api("know", { id: await idOf(dana), on: true });
  assert.deepEqual(await seenBy(), ["evan", "priya", "hannah", "marcus", "leah"]);
  // Dana lets him in by saying she knows him.
  await dana.api("know", { id: await idOf(who.tomas), on: true });
  assert.deepEqual(await seenBy(), ["evan", "priya", "hannah", "marcus", "tomas", "leah"]);
  assert.equal((await dana.api("family")).data.sitters.find((s) => s.id === leo).visible_to, "known");
  assert.doesNotMatch(JSON.stringify((await who.priya.api("sitter", { id: leo })).data), /visible_to/);
  // Anything else means the school and parents they know.
  await save("nobody");
  assert.equal((await dana.api("family")).data.sitters.find((s) => s.id === leo).visible_to, "school");
  await save("everyone");
  assert.ok(await listed("leah"));
});

test("a tile carries another parent's words and the hours free that day", async () => {
  const w = await makeWorld();
  const tomas = await signedIn(w, "tomas@example.com");
  for (const n of ["dana", "marcus"]) await letSee(w, n, "tomas");
  const day = saturday();
  const list = async (q) => new Map((await tomas.api("sitters", { where: "11215", ...q })).data.sitters.map((s) => [s.first_name, s]));
  const leo = (await list({ day })).get("Leo").id;
  const dana = await signedIn(w, "dana@example.com");
  const { id } = (await tomas.api("send_request", { sitter_id: leo, day, start: "18:00", end: "20:00", who: { school: 1 } })).data;
  await dana.api("decide_request", { id, accept: true });
  // Once part of the day is taken, a search finds the sitter for the rest of it alone.
  assert.equal((await list({ day, start: "12:00", end: "14:00" })).has("Leo"), true);
  assert.equal((await list({ day, start: "17:00", end: "19:00" })).has("Leo"), false);
});

test("a ZIP code alone is a place, and typing an address gets suggestions", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const names = (r) => r.data.sitters.map((s) => s.first_name);
  await letSee(w, "tomas", "priya");
  // A ZIP code needs no outside service. Eli goes only to 11201 and one other, by name.
  assert.ok(names(await priya.api("sitters", { where: "11201" })).includes("Eli"));
  assert.ok(!names(await priya.api("sitters", { where: "Brooklyn, NY 11215" })).includes("Eli"));
  assert.deepEqual(names(await priya.api("sitters", { where: "90210" })), []);
  assert.equal(w.looked.length, 0);
  assert.equal((await priya.api("sitters", { where: "00000" })).data.reason, "address");
  assert.equal((await priya.api("update_account", { name: "Priya Shah", home: { street: "412 7th St", apt: "", city: "Brooklyn", state: "NY", zip: "11215" } })).data.me.located, true);

  // Suggestions are whole addresses, to the borough, and never a point.
  let s = await priya.api("suggest", { text: "412 7t" });
  assert.deepEqual(s.data, { suggestions: ["412 7th Street, Brooklyn, NY 11215"], from: "osm" });
  assert.deepEqual((await priya.api("suggest", { text: "412" })).data.suggestions, [], "too short to ask about");
  assert.deepEqual((await priya.api("suggest", { text: "11215" })).data.suggestions, ["11215"]);
  assert.equal((await w.browser().api("suggest", { text: "412 7th" })).status, 401);
  // What the Census cannot place, the suggestion service can.
  const beyond = await priya.api("sitters", { where: "412 7th Street, Brooklyn" });
  assert.equal(beyond.status, 200);
  // One member cannot use up the whole site's allowance, and typing never shows an error.
  await w.db.query("update accounts set suggests = 300, suggests_day = current_date where email = 'priya@example.com'");
  s = await priya.api("suggest", { text: "412 7th" });
  assert.deepEqual([s.status, s.data.suggestions], [200, []]);
});

test("a sitter's page is filled in a step at a time and shows only once published", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const hannah = await signedIn(w, "hannah@example.com");
  const mine = async () => (await priya.api("family")).data.sitters[0];
  const { id } = (await priya.api("save_sitter", { first_name: "Asha", grade: "8", parent_is: "guardian", draft: true, step: "name" })).data;
  let s = await mine();
  assert.deepEqual([s.draft, s.rate, s.steps, s.parent_is], [true, null, ["name"], "guardian"]);
  // One step leaves the others as they were.
  await priya.api("save_sitter", { id, ages: ["school"], max_kids: "3", step: "kids" });
  await priya.api("set_hours", { id, hours: { 6: ["10:00", "18:00"] }, max_hours: 3 });
  s = await mine();
  assert.deepEqual([s.first_name, s.grade, s.ages, s.max_kids, s.max_hours, s.steps], ["Asha", 8, ["school"], 3, 3, ["name", "kids", "hours"]]);
  // Nobody else sees a draft, and it cannot be published without a price.
  const seen = async () => (await hannah.api("sitters")).data.sitters.some((x) => x.id === id);
  assert.equal(await seen(), false);
  assert.equal((await hannah.api("sitter", { id })).status, 404);
  assert.equal((await priya.api("save_sitter", { id, draft: false })).data.reason, "unfinished");
  await priya.api("save_sitter", { id, rate: "14", rate_extra: "2", step: "price" });
  assert.equal((await priya.api("save_sitter", { id, draft: false })).data.reason, "unfinished", "the kind is still missing");
  await priya.api("save_sitter", { id, level: "sitter", step: "kind" });
  assert.equal((await priya.api("save_sitter", { id, draft: false, step: "seen" })).status, 200);
  assert.equal(await seen(), true);
  assert.equal((await hannah.api("save_sitter", { id, first_name: "Not mine" })).status, 404);
  assert.equal((await priya.api("save_sitter", { id, rate: "" })).data.reason, "rate");
});

test("a member sees every sit they are part of, and only theirs", async () => {
  const w = await makeWorld();
  const priya = await signedIn(w, "priya@example.com");
  const sits = (await priya.api("sits")).data.sits;
  assert.deepEqual([...new Set(sits.map((x) => x.sitter))].sort(), ["Leo", "Maya", "Nora"]);
  assert.deepEqual(sits.map((x) => x.day), sits.map((x) => x.day).sort().reverse(), "newest first");
  assert.doesNotMatch(JSON.stringify(sits), /example\.com|555/);
  const leo = await sitterId(w, "Leo");
  assert.equal((await priya.api("sitter", { id: leo })).data.sitter.hired, sits.filter((x) => x.sitter_id === leo).length);
  // A sitter who is paused stays in the history, without a page to open.
  await w.db.query("update sitters set paused = true where id = $1", [leo]);
  const again = (await priya.api("sits")).data.sits.filter((x) => x.sitter_id === leo);
  assert.ok(again.length && again.every((x) => x.open === false));
  assert.ok(sits.every((x) => x.asked), "she hired for all of them");
  // Leah hires nobody. Hers are Nora's.
  const leah = await signedIn(w, "leah@example.com");
  const hers = (await leah.api("sits")).data.sits;
  assert.ok(hers.length && hers.every((x) => !x.asked && x.sitter === "Nora" && x.for), "each says who hired her");
  assert.ok(sits.every((x) => x.for === null));
});

test("a request says who the kids are and what animals there are, and the past stays as it was", async () => {
  const w = await makeWorld();
  const hannah = await signedIn(w, "hannah@example.com");
  const dana = await signedIn(w, "dana@example.com");
  const maya = await sitterId(w, "Maya");
  const ask = (more) => hannah.api("send_request", { sitter_id: maya, day: saturday(), start: "11:00", end: "13:00", ...more });
  // Maya watches preschoolers and kids 5 to 7, two at once, with an adult at home.
  assert.equal((await ask({ who: { infant: 1 } })).data.reason, "ages");
  assert.equal((await ask({ who: { preschool: 2, school: 1 } })).data.reason, "too_many_kids");
  const { id } = (await ask({ who: { preschool: 1, school: 1, dragon: 3 }, pets: { cat: 2, large_dog: 1, small_dog: "many" } })).data;
  const r = (await dana.api("request", { id })).data.request;
  assert.deepEqual([r.kids, r.who, r.pets, r.parent_home, r.rate], [2, { preschool: 1, school: 1 }, { cat: 2, large_dog: 1 }, true, 12]);
  assert.equal((await dana.api("decide_request", { id, accept: true })).status, 200);

  // Three days on, neither side can cancel it.
  await w.db.query("update requests set day = current_date - 3 where id = $1", [id]);
  assert.equal((await hannah.api("cancel_request", { id })).data.reason, "past");
  assert.equal((await dana.api("cancel_request", { id })).data.reason, "past");
  // Nor can one that was never answered be accepted afterward. It can be declined.
  await w.db.query("update requests set status = 'sent' where id = $1", [id]);
  assert.equal((await dana.api("decide_request", { id, accept: true })).data.reason, "past");
  assert.equal((await dana.api("decide_request", { id, accept: false })).status, 200);
  // No animals and not saying are different answers.
  const pets = async (more) => (await hannah.api("request", { id: (await ask({ who: { school: 1 }, ...more })).data.id })).data.request.pets;
  assert.deepEqual([await pets({ pets: {} }), await pets({})], [{}, null]);
  // The list carries the sitter's avatar for both sides.
  const row = (await dana.api("requests")).data.requests.find((x) => x.id === id);
  assert.deepEqual([row.sitter_id, row.avatar, row.color], [maya, "fox", "peach"]);
});

test("a sitter's link lets someone join and see that sitter alone", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const maya = await sitterId(w, "Maya");
  const marcus = await signedIn(w, "marcus@example.com");
  assert.equal((await marcus.api("sitter_link", { id: leo })).status, 404, "only their own parent shares a sitter");
  const { token } = (await dana.api("sitter_link", { id: leo })).data;
  assert.equal((await dana.api("sitter_link", { id: leo })).data.token, token);

  const b = w.browser();
  assert.deepEqual((await b.get("/auth/link?token=" + token)).data, { sitter: { first_name: "Leo", avatar: "bear", color: "sky" } });
  assert.equal((await b.get("/auth/link?token=AAAAAAAAAAAAAAAA")).data.sitter, null);
  const sent = w.outbox.length;
  await b.post("/auth/start", { email: "new@example.com" });
  await b.post("/auth/start", { email: "new@example.com", link: "AAAAAAAAAAAAAAAA" });
  assert.equal(w.outbox.length, sent, "nothing without a live link");
  await b.post("/auth/start", { email: "new@example.com", link: token });
  assert.equal(w.outbox.length, sent + 1);
  const r = await b.post("/auth/verify", { email: "new@example.com", code: w.otps.get("new@example.com").code });
  assert.equal(r.status, 200);
  let me = (await b.get("/auth/me")).data.me;
  assert.equal(me.newcomer, true);
  assert.equal(me.start, "/sitters/" + leo);
  assert.equal((await b.api("open_link", { token })).data.id, leo);
  const school = (await w.one("select school_id from account_schools where account_id = $1", [await accountId(w, "dana@example.com")])).school_id;
  await setSchools(b, [school]);
  await b.api("update_account", { name: "Nina New" });

  assert.deepEqual((await b.api("sitters")).data.sitters.filter((s) => !s.limited).map((s) => s.first_name), ["Leo"]);
  assert.equal((await b.api("sitter", { id: leo })).data.sitter.first_name, "Leo");
  await w.db.query("update sitters set visible_to = 'school' where id = $1", [maya]);
  assert.equal((await b.api("sitter", { id: maya })).data.sitter.limited, true, "a school they say is theirs opens no whole page");
  assert.equal((await b.api("recommend", { sitter_id: leo, relation: "friend", note: "Great" })).data.reason, "newcomer");
  assert.equal((await b.api("people")).data.left, 10);
  // Someone nobody has said they know can write to fewer addresses a day.
  for (const n of [1, 2]) assert.equal((await b.api("add_partner", { name: "Noel", email: "noel" + n + "@example.com" })).status, 200);
  assert.equal((await b.api("add_partner", { name: "Noel", email: "noel3@example.com" })).data.reason, "slow_down");
  const own = (await b.api("save_sitter", { first_name: "Kit", grade: 9, rate: 10, draft: true, step: "name" })).data.id;
  for (const step of ["kind", "kids", "price"]) await b.api("save_sitter", { id: own, step });
  assert.equal((await b.api("save_sitter", { id: own, draft: false, visible_to: "everyone" })).status, 200);
  assert.equal((await marcus.api("sitter", { id: own })).data.sitter.limited, true);

  // The sitter's parent is told, and confirms them before a request can be accepted.
  assert.deepEqual(w.outbox.filter((m) => m.to === "dana@example.com" && /Nina/.test(m.subject)).map((m) => m.subject), ["Nina New joined from Leo's link"], "told once");
  const asked = await b.api("send_request", { sitter_id: leo, day: saturday(), start: "18:00", end: "21:00", who: { school: 1 } });
  assert.equal(asked.status, 200);
  const joined = joinedOf(await dana.api("notices"));
  assert.deepEqual(joined.map((c) => [c.name, c.sitters]), [["Nina New", "Leo"]]);
  assert.deepEqual([(await dana.api("member", { id: joined[0].id })).data.member.joined, (await marcus.api("member", { id: joined[0].id })).data.member.joined], ["Leo", null]);
  assert.equal((await marcus.api("confirm", { id: joined[0].id, yes: true })).status, 404, "only that sitter's parent");
  assert.equal((await dana.api("confirm", { id: joined[0].id, yes: true })).status, 200);
  assert.equal(joinedOf(await dana.api("notices")).length, 0);
  assert.equal((await dana.api("decide_request", { id: asked.data.id, accept: true })).status, 200);
  me = (await b.get("/auth/me")).data.me;
  assert.equal(me.newcomer, false);
  assert.ok((await b.api("sitters")).data.sitters.length > 1);
  assert.equal((await b.api("sitter", { id: maya })).data.sitter.first_name, "Maya", "and now her other student too");
});

test("a new link ends the old one and what it opened", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const { token } = (await dana.api("sitter_link", { id: leo })).data;
  const b = w.browser();
  await b.post("/auth/start", { email: "new@example.com", link: token });
  await b.post("/auth/verify", { email: "new@example.com", code: w.otps.get("new@example.com").code });
  assert.equal((await b.api("sitter", { id: leo })).status, 200);
  // A paused page's link opens nothing.
  const again = (await dana.api("sitter_link", { id: leo })).data.token;
  await dana.api("save_sitter", { id: leo, paused: true });
  assert.equal((await b.get("/auth/link?token=" + again)).data.sitter, null);
});

test("a member's link to a sitter only parents they know may see works for whoever holds it", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  await dana.api("save_sitter", { id: leo, visible_to: "known" });
  const tomas = await signedIn(w, "tomas@example.com");
  assert.equal((await tomas.api("sitter", { id: leo })).status, 404);
  await tomas.api("open_link", { token: (await dana.api("sitter_link", { id: leo })).data.token });
  assert.equal((await tomas.api("sitter", { id: leo })).status, 200);
});

test("a parent asks people they know for a referral", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const maya = await sitterId(w, "Maya");
  const people = (await dana.api("referral_people", { id: maya })).data.people;
  assert.equal(people.find((p) => p.name === "Priya Shah").state, "done");
  assert.ok(!people.some((p) => p.name === "Tomas Okafor"), "not someone she does not know");
  assert.equal((await dana.api("ask_referral", { id: maya, account_id: await accountId(w, "tomas@example.com") })).status, 404);
  const evan = await signedIn(w, ADMIN_EMAIL);
  assert.equal((await evan.api("ask_referral", { id: maya, account_id: await accountId(w, "dana@example.com") })).status, 404, "only their own sitter");

  await letSee(w, "dana", "evan");
  const before = (await evan.get("/auth/me")).data.me.unread.notices;
  assert.equal((await dana.api("ask_referral", { id: maya, account_id: await accountId(w, ADMIN_EMAIL) })).status, 200);
  const mail = w.outbox.at(-1);
  assert.equal(mail.to, ADMIN_EMAIL);
  assert.match(mail.html, new RegExp("/sitters/" + maya + "/refer"));
  const n = w.outbox.length;
  const sent = w.outbox.length;
  assert.equal((await dana.api("ask_referral", { id: maya, account_id: await accountId(w, ADMIN_EMAIL) })).status, 200);
  assert.equal(w.outbox.length, sent, "nobody is asked twice");
  assert.equal(w.outbox.length, n, "asked once, emailed once");
  assert.equal((await evan.get("/auth/me")).data.me.unread.notices, before + 1);
  assert.deepEqual((await evan.api("notices")).data.notices.filter((n) => n.kind === "ask").map((n) => n.sitter.name), ["Maya"]);
  await evan.api("recommend", { sitter_id: maya, relation: "neighbor", note: "Kind." });
  assert.equal((await evan.api("notices")).data.notices.filter((n) => n.kind === "ask").length, 0);

  // Someone not here yet is invited with it, and lands on the page to write one.
  await dana.api("ask_referral", { id: maya, name: "Coach Bell", email: "bell@example.com" });
  assert.match(w.outbox.at(-1).subject, /referral for Maya/);
  const bell = await signedIn(w, "bell@example.com");
  const me = (await bell.get("/auth/me")).data.me;
  assert.equal(me.newcomer, false);
  assert.equal(me.start, "/sitters/" + maya + "/refer");
  assert.deepEqual((await dana.api("notices")).data.notices.filter((n) => n.kind === "referral").map((n) => [n.person.id, n.sitter.name])[0], [await accountId(w, ADMIN_EMAIL), "Maya"], "and who wrote one is told of");
  await bell.api("decline_ask", { id: maya });
  assert.equal((await bell.api("notices")).data.notices.some((n) => n.kind === "ask"), false);
});

test("a range of dates is set at once, on the days chosen", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const maya = await sitterId(w, "Maya");
  const from = saturday();
  const d = new Date(from + "T12:00:00Z");
  d.setUTCDate(d.getUTCDate() + 13);
  const to = d.toISOString().slice(0, 10);
  const set = (body) => dana.api("set_days", { id: maya, from, to, days: ["1", "2"], mode: "hours", start: "09:00", end: "17:00", ...body });
  const count = async () => Number((await w.one("select count(*) n from sitter_days where sitter_id = $1 and day between $2 and $3", [maya, from, to])).n);
  assert.equal((await set()).status, 200);
  assert.equal(await count(), 4);
  assert.equal((await set({ days: [] })).data.reason, "days");
  assert.equal((await set({ to: "2020-01-01" })).data.reason, "range");
  assert.equal((await set({ end: "08:00" })).data.reason, "hours");
  await set({ mode: "off", days: ["1"] });
  assert.equal(await count(), 4);
  await set({ mode: "week", days: ["0", "1", "2", "3", "4", "5", "6"] });
  assert.equal(await count(), 0);
  const marcus = await signedIn(w, "marcus@example.com");
  assert.equal((await marcus.api("set_days", { id: maya, from, to, days: ["1"], mode: "off" })).status, 404);
});

test("training keeps its dates and any other kind", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const maya = await sitterId(w, "Maya");
  await dana.api("save_sitter", { id: maya, training: ["cpr", "epinephrine", "bad"], training_on: { cpr: "2026-03-01", epinephrine: "2026-05-01", course: "2026-03-01", bad: "x" },
    training_other: [{ name: "  Water   safety ", on: "2026-04-01" }, { name: "", on: "2026-04-01" }, { name: "Later", on: "2099-01-01" }, 7] });
  await dana.api("save_sitter", { id: maya, about: "Still here" });
  const s = (await dana.api("sitter", { id: maya })).data.sitter;
  assert.deepEqual(s.training, ["cpr", "epinephrine"]);
  assert.deepEqual(s.training_on, { cpr: "2026-03-01", epinephrine: "2026-05-01" });
  assert.deepEqual(s.training_other, [{ name: "Water safety", on: "2026-04-01" }, { name: "Later", on: null }]);
});

test("the sign-in email goes through CloudMailin, and is refused to everyone when that is not set up", async () => {
  const w = await makeWorld();
  const b = w.browser();
  // Five in a quarter of an hour is the most one address is sent.
  for (let i = 0; i < 12; i++) await b.post("/auth/start", { email: "dana@example.com" });
  assert.equal(w.outbox.length, 5);
  assert.match(w.outbox[0].html, /token_hash=/);
  assert.ok(w.outbox.at(-1).html.includes(w.otps.get("dana@example.com").code));
  delete w.env.CLOUDMAILIN_API_KEY;
  const member = await b.post("/auth/start", { email: "priya@example.com" });
  const stranger = await b.post("/auth/start", { email: "nobody@example.com" });
  assert.equal(member.status, 503);
  assert.deepEqual(member.data, stranger.data);
});

test("the site works with either kind of Supabase key", async () => {
  const w = await makeWorld();
  w.env.SUPABASE_SERVICE_ROLE_KEY = "sb_secret_abc";
  const dana = await signedIn(w, "dana@example.com");
  assert.equal((await dana.api("family")).status, 200);
  assert.equal((await dana.post("/auth/logout")).status, 200);
});

test("a parent turned away loses the page and cannot come back by the link", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  const { token } = (await dana.api("sitter_link", { id: leo })).data;
  const b = w.browser();
  await b.post("/auth/start", { email: "new@example.com", link: token });
  await b.post("/auth/verify", { email: "new@example.com", code: w.otps.get("new@example.com").code });
  await b.api("update_account", { name: "Nina New" });
  const { id } = (await b.api("send_request", { sitter_id: leo, day: saturday(), start: "18:00", end: "21:00", who: { school: 1 } })).data;
  const before = (await dana.get("/auth/me")).data.me.unread.bookings;
  const who = joinedOf(await dana.api("notices"))[0].id;
  assert.equal((await dana.api("confirm", { id: who })).data.unread.bookings, before - 1, "the request is answered with it");
  assert.equal((await b.api("request", { id })).data.request.status, "declined");
  assert.equal((await b.api("sitter", { id: leo })).status, 404);
  assert.equal((await b.api("open_link", { token })).data.reason, "link");
  assert.equal((await b.get("/auth/me")).data.me.newcomer, true);
});

/** A mail server that answers as Gmail does, and keeps what it was told. */
function gmail({ password = "abcdefghijklmnop" } = {}) {
  const heard = [];
  const connect = (to, how) => {
    assert.deepEqual([to.hostname, to.port, how.secureTransport], ["smtp.gmail.com", 465, "on"]);
    let out;
    let body = null;
    const answer = (t) => out.enqueue(new TextEncoder().encode(t + "\r\n"));
    const readable = new ReadableStream({ start(c) { out = c; answer("220 smtp.gmail.com ready"); } });
    const writable = new WritableStream({ write(chunk) {
      const t = new TextDecoder().decode(chunk);
      heard.push(t);
      if (body !== null) { body = null; return answer(t.endsWith("\r\n.\r\n") ? "250 2.0.0 OK" : "500 no end"); }
      if (t.startsWith("EHLO")) { answer("250-smtp.gmail.com at your service"); return answer("250 AUTH LOGIN PLAIN"); }
      if (t.startsWith("AUTH")) return answer(Buffer.from(t.split(" ")[2], "base64").toString() === "\0site@gmail.com\0" + password ? "235 2.7.0 Accepted" : "535-5.7.8 Username and Password not accepted.\r\n535 5.7.8 See support");
      if (t.startsWith("DATA")) { body = ""; return answer("354 Go ahead"); }
      if (!t.startsWith("QUIT")) answer("250 2.1.0 OK");
    } });
    return { readable, writable, close: async () => {} };
  };
  return { heard, connect };
}

test("Gmail sends the email until CloudMailin is set up", async () => {
  const w = await makeWorld();
  const g = gmail();
  const { CLOUDMAILIN_API_KEY } = w.env;
  delete w.env.CLOUDMAILIN_API_KEY;
  Object.assign(w.env, { GMAIL_USER: "site@gmail.com", GMAIL_APP_PASSWORD: "abcd efgh ijkl mnop", CONNECT: g.connect });
  const b = w.browser();
  assert.equal((await b.post("/auth/start", { email: "dana@example.com" })).status, 200);
  assert.equal(w.outbox.length, 0);
  assert.ok(g.heard.includes("RCPT TO:<dana@example.com>\r\n"));
  const sent = g.heard.find((t) => t.startsWith("From:"));
  assert.match(sent, /^From: Student Babysitters <site@gmail\.com>\r\nTo: <dana@example\.com>\r\n/);
  const words = Buffer.from(sent.split("base64\r\n\r\n")[1].split("--")[0], "base64").toString();
  assert.ok(words.includes(w.otps.get("dana@example.com").code));
  assert.equal((await b.post("/auth/verify", { email: "dana@example.com", code: w.otps.get("dana@example.com").code })).status, 200);
  // A wrong password looks the same on the page, and never reaches the log.
  const said = [];
  const log = console.error;
  console.error = (t) => said.push(t);
  w.env.GMAIL_APP_PASSWORD = "wrong";
  assert.deepEqual((await b.post("/auth/start", { email: "dana@example.com" })).data, { ok: true });
  console.error = log;
  assert.match(said[0], /Gmail answered 535/);
  assert.doesNotMatch(said.join(), /wrong|dana@/);
  w.env.CLOUDMAILIN_API_KEY = CLOUDMAILIN_API_KEY;
  await b.post("/auth/start", { email: "dana@example.com" });
  assert.equal(w.outbox.length, 1, "CloudMailin takes over once it is filled in");
});

test("nothing in an email can end the message or add a header", () => {
  const m = mime({ from: "site@gmail.com", to: "a@example.com", subject: "Zoë\r\nBcc: x@example.com " + "ñ".repeat(90), html: "<p>\r\n.\r\nQUIT</p>", plain: "\r\n.\r\n" });
  assert.doesNotMatch(m, /^\.|^Bcc|^QUIT/m);
  assert.ok(m.split("\r\n").every((l) => l.length <= 78 || l.startsWith("Content-Type: multipart")), "no line is too long");
});

test("a member adds a school that is not listed, and it is theirs at once", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const add = (b, more) => b.api("add_school", { school: "Oak Lane School", city: "Queens", state: "NY", school_zip: "11427", ...more });
  assert.equal((await add(dana, { school_zip: "00000" })).data.reason, "zip");
  assert.equal((await add(dana, { school: "" })).data.reason, "school");
  const { school } = (await add(dana, { lat: 1, lng: 1 })).data;
  assert.equal(Math.round((await w.one("select lat from schools where id = $1", [school.id])).lat), 41, "placed by its ZIP code, not by the page");
  assert.equal(w.outbox.at(-1).subject, "Dana Rivera added Oak Lane School");
  // Saving the profile keeps it.
  await dana.api("update_account", { name: "Dana Rivera" });
  assert.ok((await dana.get("/auth/me")).data.me.schools.some((s) => s.id === school.id));
  const priya = await signedIn(w, "priya@example.com");
  // Someone who types the same one joins it, with no second email.
  const n = w.outbox.length;
  assert.equal((await add(priya, { school: "oak lane school" })).data.school.id, school.id);
  assert.equal(w.outbox.length, n);
  await w.db.query("insert into account_schools (account_id, school_id) select $1, id from schools on conflict do nothing", [await accountId(w, "dana@example.com")]);
  await w.db.exec("insert into schools (name, city, state, zip) select 'Extra ' || g, 'Queens', 'NY', '11427' from generate_series(1, 4) g");
  await w.db.query("insert into account_schools (account_id, school_id) select $1, id from schools on conflict do nothing", [await accountId(w, "dana@example.com")]);
  assert.equal((await add(dana, { school: "One more" })).data.reason, "schools");
});

test("Join and Log in take a Turnstile token made for that form, once", async () => {
  const w = await makeWorld();
  const b = w.browser();
  assert.equal((await b.get("/auth/me")).data.turnstile, null);
  Object.assign(w.env, { TURNSTILE_SITE_KEY: "site", TURNSTILE_SECRET_KEY: "secret" });
  assert.equal((await b.get("/auth/me")).data.turnstile, "site");
  const login = (bot) => b.post("/auth/start", { email: "dana@example.com", bot });
  const joins = (bot) => b.post("/auth/join", { name: "Nina New", email: "new@example.com", zip: "11215", wants: "both", agree: true, bot });
  const log = console.error;
  console.error = () => {};
  for (const bad of [undefined, "", "robot", "person-join-1", 7]) assert.equal((await login(bad)).status, 400);
  for (const bad of [undefined, "person-login-1"]) assert.equal((await joins(bad)).status, 400);
  assert.equal(w.outbox.length, 0);
  assert.equal(Number((await w.one("select count(*) n from join_requests")).n), 0, "and nothing is written");
  assert.equal((await login("person-login-2")).status, 200);
  assert.equal((await login("person-login-2")).status, 400);
  console.error = log;
  assert.equal((await joins("person-join-2")).status, 200, "one token is enough");
  assert.equal(w.outbox.length, 2);
});

test("Continue with Google signs in whoever an emailed code would, and nobody else", async () => {
  const w = await makeWorld();
  const out = w.browser();
  assert.equal((await out.get("/auth/me")).data.google, false);
  assert.equal((await out.get("/auth/google")).status, 404, "not without its keys");
  Object.assign(w.env, { GOOGLE_CLIENT_ID: "client", GOOGLE_CLIENT_SECRET: "secret" });
  assert.equal((await out.get("/auth/me")).data.google, true);
  const log = console.error;
  console.error = () => {};
  const leave = async (b, link = "") => (await b.get("/auth/google" + link)).headers.get("location");
  const come = async (b, email, { link, claims } = {}) => (await b.get(backFromGoogle(await leave(b, link), email, claims))).headers.get("location");
  const to = new URL(await leave(out));
  assert.equal(to.origin, "https://accounts.google.com");
  assert.equal(to.searchParams.get("scope"), "openid email", "the address and nothing else");
  assert.equal(to.searchParams.get("redirect_uri"), w.origin + "/auth/google/back");

  const dana = w.browser();
  assert.equal(await come(dana, "Dana@example.com"), "/login?in=google");
  assert.equal((await dana.get("/auth/me")).data.me.login, "dana@example.com");
  assert.equal(dana.jar.has("sbs_g"), false);
  assert.equal(w.outbox.length, 0, "and no email goes out");

  // Someone who was not invited does not become a user, and a suspended member stays out.
  const nobody = w.browser();
  assert.equal(await come(nobody, "nobody@example.com"), "/login?google=uninvited");
  assert.equal(nobody.jar.size, 0);
  assert.equal(w.users.has("nobody@example.com"), false);
  assert.equal(Number((await w.one("select count(*) n from accounts where email = 'nobody@example.com'")).n), 0);
  // A link lets them in, as it does by email.
  const token = "abcdefghijklmnop";
  await w.db.query("insert into school_links (school_id, token) select id, $1 from schools limit 1", [token]);
  assert.equal(await come(nobody, "nobody@example.com", { link: "?link=" + token }), "/login?in=google");
  await w.db.exec("update accounts set status = 'suspended' where email = 'priya@example.com'");
  assert.equal(await come(w.browser(), "priya@example.com"), "/login?google=suspended");

  // What Google says has to be for this site, for this try, and of an address it can speak for.
  for (const [claims, why] of [[{ aud: "other" }, "failed"], [{ nonce: "other" }, "failed"], [{ iss: "https://evil.example" }, "failed"], [{ exp: 1 }, "failed"],
    [{ email_verified: false }, "unsure"], [{ hd: undefined }, "unsure"], [{ hd: undefined, email: "someone@gmail.com" }, "uninvited"]]) {
    assert.equal(await come(w.browser(), "hannah@example.com", { claims }), "/login?google=" + why, JSON.stringify(claims));
  }
  // The answer to one browser opens nothing in another, nor twice in the same.
  const hannah = w.browser();
  const answer = backFromGoogle(await leave(hannah), "hannah@example.com");
  const other = w.browser();
  assert.equal((await other.get(answer)).headers.get("location"), "/login?google=failed");
  await leave(other);
  assert.equal((await other.get(answer)).headers.get("location"), "/login?google=failed");
  assert.equal((await hannah.get(answer)).headers.get("location"), "/login?in=google");
  assert.equal((await hannah.get(answer)).headers.get("location"), "/login?google=failed");
  await leave(hannah);
  assert.equal((await hannah.get("/auth/google/back?error=access_denied")).headers.get("location"), "/login?google=stopped");
  console.error = log;
});

test("the admin corrects a school, and everyone who has it keeps it", async () => {
  const w = await makeWorld();
  const admin = await signedIn(w, ADMIN_EMAIL);
  const dana = await signedIn(w, "dana@example.com");
  const { id } = (await admin.api("admin_schools")).data.schools.find((s) => s.name === "Maple Street School");
  const edit = (b, more) => b.api("admin_edit_school", { id, name: "Maple Street Elementary", city: "Brooklyn", state: "NY", school_zip: "11201", ...more });
  assert.equal((await edit(dana)).status, 404, "the admin alone");
  assert.equal((await edit(admin, { school_zip: "00000" })).data.reason, "zip");
  assert.equal((await edit(admin, { name: "" })).data.reason, "school");
  assert.equal((await edit(admin, { name: "lincoln middle school" })).data.reason, "same_school");
  assert.equal((await edit(admin)).status, 200);
  assert.ok((await dana.get("/auth/me")).data.me.schools.some((s) => s.id === id && s.name === "Maple Street Elementary"));
  assert.equal(Math.round((await w.one("select lat from schools where id = $1", [id])).lat * 100), 4069, "and it moves with its ZIP code");
});

test("someone who logs out can log in again without loading the page again", async () => {
  const w = await makeWorld();
  Object.assign(w.env, { TURNSTILE_SITE_KEY: "site", TURNSTILE_SECRET_KEY: "secret" });
  const dana = w.browser();
  const before = (await dana.get("/auth/me")).data;
  assert.deepEqual(before, { me: null, reason: "signed_out", turnstile: "site", google: false });
  Object.assign(w.env, { TURNSTILE_SITE_KEY: "", TURNSTILE_SECRET_KEY: "" });
  await dana.signIn("dana@example.com");
  Object.assign(w.env, { TURNSTILE_SITE_KEY: "site", TURNSTILE_SECRET_KEY: "secret" });
  // The page keeps this after she logs out, and needs the key for the form.
  assert.equal((await dana.get("/auth/me")).data.turnstile, "site");
});

test("an address given and never used is deleted, and may be given again", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const { token } = (await dana.api("sitter_link", { id: await sitterId(w, "Leo") })).data;
  const v = w.browser();
  await v.post("/auth/start", { email: "late@example.com", link: token });
  await w.db.exec("insert into join_requests (email, approved_at) values ('gone@example.com', now())");
  await v.post("/auth/start", { email: "gone@example.com" });
  // One who waits is kept for half a year.
  for (const email of ["old@example.com", "waits@example.com"]) await v.post("/auth/join", { name: "Nina New", email, zip: "11215", wants: "both", agree: true });
  assert.ok(w.users.has("late@example.com") && w.users.has("gone@example.com"));
  // Eight days on, before the night's work, the link still sends an email.
  await w.db.exec("update link_visits set created_at = now() - interval '8 days' where email = 'late@example.com'; update join_requests set approved_at = now() - interval '15 days' where approved_at is not null; update join_requests set created_at = now() - interval '181 days' where email = 'old@example.com'; update join_requests set created_at = now() - interval '179 days' where email = 'waits@example.com'");
  const n = w.outbox.length;
  await v.post("/auth/start", { email: "late@example.com", link: token });
  assert.equal(w.outbox.length, n + 1);
  await w.db.exec("update link_visits set created_at = now() - interval '8 days' where email = 'late@example.com'");
  // Someone else joining does not lose track of who has to go.
  await v.post("/auth/join", { name: "Olga Other", email: "other@example.com", zip: "11215", wants: "both", agree: true });
  // One that cannot be deleted is tried again.
  const quiet = console.error;
  console.error = () => {};
  w.trouble = (url) => (url.includes("admin/users/") ? 500 : 0);
  assert.equal((await v.post("/tasks/daily")).status, 200);
  w.trouble = null;
  console.error = quiet;
  assert.ok(w.users.has("late@example.com"));
  assert.equal((await v.post("/tasks/daily")).status, 200);
  assert.equal((await w.one("select count(*)::int n from login_drops")).n, 0);
  assert.equal((await w.one("select (select count(*) from link_visits where email = 'late@example.com') + (select count(*) from join_requests where email = 'gone@example.com') as n")).n, 0);
  assert.deepEqual((await w.db.query("select email from join_requests order by email")).rows.map((r) => r.email), ["other@example.com", "waits@example.com"]);
  assert.ok(!w.users.has("late@example.com") && !w.users.has("gone@example.com") && w.users.has("dana@example.com"));
});

test("opening a link does not hand a member's name over, and tells the parent of someone waiting", async () => {
  const w = await makeWorld();
  const leah = await signedIn(w, "leah@example.com");
  const { token } = (await leah.api("sitter_link", { id: await sitterId(w, "Nora") })).data;
  const tomas = await signedIn(w, "tomas@example.com");
  const id = await accountId(w, "tomas@example.com");
  await tomas.api("open_link", { token });
  assert.equal((await leah.api("member", { id })).data.member.name, "Tomas O.");
  const b = await join(w, "new@example.com");
  await b.api("update_account", { name: "Nina New" });
  w.outbox.length = 0;
  await b.api("open_link", { token });
  await b.api("open_link", { token });
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]), [["leah@example.com", "Nina New joined from Nora's link"]]);
  // Someone who opened it signed out, and signed in from there, counts as new too.
  const c = await join(w, "rosa@example.com");
  await c.api("update_account", { name: "Rosa New" });
  const out = w.browser();
  await out.post("/auth/start", { email: "rosa@example.com", link: token });
  await out.post("/auth/verify", { email: "rosa@example.com", code: w.otps.get("rosa@example.com").code });
  w.outbox.length = 0;
  await out.api("open_link", { token });
  assert.deepEqual(w.outbox.map((m) => m.subject), ["Rosa New joined from Nora's link"]);
  // Confirming her does not hand over her address.
  await leah.api("confirm", { id: await accountId(w, "new@example.com"), yes: true });
  assert.doesNotMatch(JSON.stringify((await leah.api("people")).data), /new@example\.com/);
});

test("a refused profile leaves a new member new, so whoever approves them still hears", async () => {
  const w = await makeWorld();
  const leah = await signedIn(w, "leah@example.com");
  const { token } = (await leah.api("sitter_link", { id: await sitterId(w, "Nora") })).data;
  const b = w.browser();
  await b.post("/auth/start", { email: "new@example.com", link: token });
  await b.post("/auth/verify", { email: "new@example.com", code: w.otps.get("new@example.com").code });
  assert.equal((await b.api("update_account", { name: "" })).data.reason, "name");
  await b.api("update_account", { name: "Nina New" });
  assert.equal(w.outbox.at(-1).subject, "Nina New joined from Nora's link");
});

test("a page can be paused after 12th grade, and a grade past it cannot be given", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const leo = await sitterId(w, "Leo");
  await w.db.query("update sitters set class_year = sbs_school_year() - 1 where id = $1", [leo]);
  assert.equal((await dana.api("save_sitter", { id: leo, paused: true })).status, 200);
  assert.equal((await dana.api("save_sitter", { id: leo, grade: 14 })).data.reason, "grade");
});

test("trouble at Supabase is said to be trouble, and signs nobody out", async () => {
  const w = await makeWorld();
  const dana = await signedIn(w, "dana@example.com");
  const failing = async (part, status, run) => {
    w.trouble = (url) => (url.includes(part) ? status : 0);
    const quiet = console.error;
    console.error = () => {};
    try { return await run(); } finally { w.trouble = null; console.error = quiet; }
  };
  w.forget();
  const r = await failing("/auth/v1/user", 503, () => dana.get("/auth/me"));
  assert.equal(r.status, 503);
  assert.equal((await dana.get("/auth/me")).data.me.name, "Dana Rivera", "and her session is still there");
  w.forget();
  await failing("/auth/v1/", 401, () => dana.get("/auth/me"));
  assert.equal((await dana.get("/auth/me")).data.me, null, "one that is over is over");
  const v = w.browser();
  const { token } = (await (await signedIn(w, "dana@example.com")).api("sitter_link", { id: await sitterId(w, "Leo") })).data;
  await v.post("/auth/start", { email: "dana@example.com" });
  const { code } = w.otps.get("dana@example.com");
  assert.equal((await failing("/auth/v1/verify", 500, () => v.post("/auth/verify", { email: "dana@example.com", code }))).status, 503, "not that the code is wrong");
  await failing("/rest/v1/rpc/", 500, async () => {
    assert.equal((await v.get("/auth/link?token=" + token)).status, 503);
    assert.equal((await v.post("/auth/start", { email: "dana@example.com" })).status, 503);
    assert.equal((await v.post("/auth/verify", { email: "dana@example.com", code: "12345678" })).status, 503);
  });
});

test("every family whose link someone came by is told, and an address left behind goes with the sitter", async () => {
  const w = await makeWorld();
  const [dana, leah] = [await signedIn(w, "dana@example.com"), await signedIn(w, "leah@example.com")];
  const link = async (b, name) => (await b.api("sitter_link", { id: await sitterId(w, name) })).data.token;
  const [leo, nora] = [await link(dana, "Leo"), await link(leah, "Nora")];
  const b = w.browser();
  for (const l of [leo, nora]) await b.post("/auth/start", { email: "nina@example.com", link: l });
  await b.post("/auth/verify", { email: "nina@example.com", code: w.otps.get("nina@example.com").code });
  w.outbox.length = 0;
  await b.api("update_account", { name: "Nina New" });
  assert.deepEqual(w.outbox.map((m) => m.to).sort(), ["dana@example.com", "leah@example.com"]);
  await b.post("/auth/start", { email: "never@example.com", link: leo });
  assert.ok(w.users.has("never@example.com"));
  await dana.api("remove_sitter", { id: await sitterId(w, "Leo") });
  await b.post("/tasks/daily");
  assert.ok(!w.users.has("never@example.com") && w.users.has("nina@example.com"));
});

// Blocking, what a sitter is told, reminders, leaving, late nights, days
// partly taken, changes, repeats, and a second parent. See ADR 20.

import test from "node:test";
import assert from "node:assert/strict";
import { makeWorld, ADMIN_EMAIL, setSchools } from "./world.mjs";

const at = (n) => { const d = new Date(Date.now() + n * 864e5); return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); };
const saturday = (n = 21) => { while (new Date(at(n) + "T12:00").getDay() !== 6) n++; return at(n); };
const plus = (day, n) => new Date(Date.parse(day + "T12:00Z") + n * 864e5).toISOString().slice(0, 10);
async function scene() {
  const w = await makeWorld();
  const who = {};
  for (const n of ["dana", "priya", "marcus", "hannah", "leah"]) { who[n] = w.browser(); assert.equal((await who[n].signIn(n + "@example.com")).status, 200); }
  w.outbox.length = 0;
  const sitter = async (name) => (await w.one("select id from sitters where first_name = $1", [name])).id;
  const ok = async (b, action, body = {}) => { const r = await b.api(action, body); assert.equal(r.status, 200, action + ": " + JSON.stringify(r.data)); return r.data; };
  const no = async (b, action, body, reason) => assert.equal((await b.api(action, body)).data.reason, reason, action);
  return { w, ...who, leo: await sitter("Leo"), nora: await sitter("Nora"), maya: await sitter("Maya"), ok, no };
}

test("a sit may run past midnight, up to 4 in the morning", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const day = saturday();
  const sit = { sitter_id: leo, day, start: "19:00", end: "01:00", who: { school: 1 } };
  await no(priya, "send_request", sit, "not_free");
  const hours = { 6: ["10:00", "02:00"], 0: ["10:00", "20:00"] };
  await ok(dana, "set_hours", { id: leo, hours, max_hours: "6" });
  assert.deepEqual((await ok(dana, "family")).sitters.find((s) => s.id === leo).hours, { 0: ["10:00", "20:00"], 6: ["10:00", "02:00"] });
  const found = await ok(priya, "sitters", { day, start: "19:00", end: "01:00", kids: 1 });
  assert.equal(found.hours, 6);
  assert.deepEqual(found.sitters.map((s) => s.first_name), ["Leo"]);
  await no(priya, "send_request", { ...sit, start: "18:00" }, "not_free");
  await no(priya, "send_request", { ...sit, start: "12:00", end: "05:00" }, "when");
  const { id } = await ok(priya, "send_request", sit);
  await ok(dana, "decide_request", { id, accept: true });
  // It is over only once the next morning has come.
  await w.db.query("update requests set day = (now() at time zone 'America/New_York')::date, start_time = '06:00', end_time = '04:00' where id = $1", [id]);
  assert.equal((await w.one("select sbs_over(r) o from requests r where id = $1", [id])).o, false);
  await ok(dana, "set_days", { id: leo, from: day, to: day, mode: "hours", start: "18:00", end: "00:30" });
  await no(dana, "set_days", { id: leo, from: day, to: day, mode: "hours", start: "18:00", end: "17:00" }, "hours");
});

test("a date partly taken keeps the rest of its hours, and nobody is booked twice", async () => {
  const { dana, priya, hannah, leo, ok, no } = await scene();
  const day = saturday();
  const ask = (b, start, end) => ok(b, "send_request", { sitter_id: leo, day, start, end, who: { school: 1 } });
  const one = await ask(priya, "12:00", "15:00");
  const two = await ask(hannah, "14:00", "16:00");
  await ok(dana, "decide_request", { id: one.id, accept: true });
  await no(dana, "decide_request", { id: two.id, accept: true }, "taken");
  const c = (await ok(priya, "sitter", { id: leo })).sitter.calendar.find((x) => x.day === day);
  assert.deepEqual(c, { day, start: "10:00", end: "23:00", spans: [["10:00", "12:00"], ["15:00", "23:00"]] });
  const three = await ask(hannah, "17:00", "20:00");
  await ok(dana, "decide_request", { id: three.id, accept: true });
  await no(hannah, "send_request", { sitter_id: leo, day, start: "19:00", end: "21:00", who: { school: 1 } }, "not_free");
});

test("a change to an accepted sit waits for the other parent", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  const seen = async (b) => (await ok(b, "request", { id })).request;
  // Before an answer it is simply changed, by the one who asked.
  assert.equal((await ok(priya, "change_request", { id, day, start: "13:00", end: "15:00" })).asked, false);
  assert.equal((await seen(dana)).start, "13:00");
  await no(dana, "change_request", { id, day, start: "14:00", end: "15:00" }, "not_found");
  await ok(dana, "decide_request", { id, accept: true });
  await no(priya, "change_request", { id, day, start: "13:00", end: "15:00" }, "same");
  await no(priya, "change_request", { id, day, start: "08:00", end: "10:00" }, "not_free");
  assert.equal((await ok(priya, "change_request", { id, day, start: "13:30", end: "15:30" })).asked, true, "its own time does not stand in its way");
  assert.deepEqual([(await seen(dana)).start, (await seen(dana)).change.mine, (await seen(priya)).change.mine], ["13:00", false, true]);
  assert.equal((await ok(dana, "requests")).requests.find((r) => r.id === id).change, "theirs");
  assert.match(w.outbox.at(-1).plain, /1-3 PM\nNew: .*\n1:30-3:30 PM/);
  await no(priya, "answer_change", { id, accept: true }, "not_found");
  await no(marcus, "answer_change", { id, accept: true }, "not_found");
  await ok(dana, "answer_change", { id, accept: true });
  assert.deepEqual([(await seen(priya)).start, (await seen(priya)).change], ["13:30", null]);
  // Taken back, the booking stays as it was.
  await ok(priya, "change_request", { id, day, start: "14:00", end: "16:00" });
  await ok(priya, "answer_change", { id, accept: false });
  assert.deepEqual([(await seen(dana)).status, (await seen(dana)).start, (await seen(dana)).change], ["accepted", "13:30", null]);
  // The sitter's parent asks for another, and it does not work, so there is no booking.
  await ok(dana, "change_request", { id, day, start: "08:00", end: "10:00" });
  await ok(priya, "answer_change", { id, accept: false });
  assert.equal((await seen(dana)).status, "canceled");
  assert.match(w.outbox.at(-1).plain, /Priya Shah cannot make the new date or time, so the booking is canceled/);
  const subjects = w.outbox.map((m) => m.to.split("@")[0] + ": " + m.subject);
  for (const s of ["dana: Priya Shah would like to change Leo's booking", "priya: Leo's booking has a new date or time", "dana: Leo's booking is canceled"]) assert.ok(subjects.includes(s), s);
});

test("sits that repeat are one request, one conversation and one answer", async () => {
  const { w, dana, priya, hannah, leo, ok } = await scene();
  const day = saturday();
  await ok(dana, "set_days", { id: leo, from: plus(day, 7), to: plus(day, 7), mode: "off" });
  const sent = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 }, repeat: "4", note: "Every Saturday?" });
  assert.match(w.outbox.at(-1).plain, /, and 2 more dates\nTime: 12-3 PM/);
  assert.deepEqual(sent.skipped, [plus(day, 7)]);
  assert.equal(w.outbox.length, 1, "one email");
  const line = async (b) => (await ok(b, "requests")).requests.filter((r) => r.day >= day);
  assert.deepEqual((await line(dana)).map((r) => [r.id, r.more, r.unread]), [[sent.id, 2, true]]);
  const over = (await ok(priya, "talk", { id: (await ok(priya, "request", { id: sent.id })).request.other.id })).talk.bookings.filter((b) => b.series);
  assert.deepEqual([over.length, new Set(over.map((b) => b.series)).size], [3, 1], "all three dates are among the messages, as one");
  assert.deepEqual([...new Set(over.map((b) => [b.status, b.over, b.at === b.state_at].join()))], ["sent,false,true"]);
  // Someone else is taken on for the third date in the meantime.
  const other = await ok(hannah, "send_request", { sitter_id: leo, day: plus(day, 14), start: "14:00", end: "16:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id: other.id, accept: true });
  await ok(dana, "decide_request", { id: sent.id, accept: true });
  const r = (await ok(priya, "request", { id: sent.id })).request;
  assert.deepEqual(r.dates.map((x) => x.status), ["accepted", "declined", "accepted"]);
  const last = r.dates[2].id;
  await ok(priya, "send_message", { id: last, body: "Thank you" });
  assert.deepEqual((await ok(dana, "talk", { id: (await ok(dana, "request", { id: sent.id })).request.other.id })).talk.messages.map((m) => m.body).slice(-2), ["Every Saturday?", "Thank you"]);
  assert.equal((await ok(priya, "request", { id: last })).request.note, "Every Saturday?");
  assert.equal((await ok(dana, "requests")).requests.filter((x) => x.unread).length, 0);
  await ok(priya, "cancel_request", { id: sent.id });
  assert.equal((await ok(priya, "request", { id: last })).request.status, "accepted", "one date alone");
  await ok(dana, "cancel_request", { id: last, all: true });
  assert.equal((await ok(priya, "request", { id: last })).request.status, "canceled");
});

test("where a sit is and what the sitter needs to know are shown once it is accepted, and not for long", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 }, address: "288 12th St, bell 2" });
  const house = { contact: "Ana 555 0101\nGrandma 555 0102", wifi: "Guest", wifi_password: "pan cakes", health: "Peanuts", routine: "", other: "" };
  await ok(priya, "save_house", house);
  assert.deepEqual((await ok(priya, "house")).house, house);
  assert.deepEqual((await ok(marcus, "house")).house, Object.fromEntries(Object.keys(house).map((k) => [k, ""])), "each family has its own");
  const sit = async (b) => (await ok(b, "request", { id })).request.sit;
  assert.equal(await sit(dana), null, "not before it is accepted");
  await no(marcus, "request", { id }, "not_found");
  await ok(dana, "decide_request", { id, accept: true });
  assert.deepEqual(await sit(dana), { address: "288 12th St, bell 2", house: { ...house, kids: "" } });
  // A change is on every booking at once, and nothing of it is kept with one.
  await ok(priya, "save_house", { ...house, wifi_password: "waffles" });
  assert.equal((await sit(dana)).house.wifi_password, "waffles");
  const next = await ok(priya, "send_request", { sitter_id: leo, day: plus(day, 7), start: "12:00", end: "15:00", who: { school: 1 } });
  assert.equal((await ok(priya, "request", { id: next.id })).request.sit.house.health, "Peanuts");
  assert.equal(await sit(dana) && (await ok(dana, "request", { id: next.id })).request.sit, null, "the next is not accepted yet");
  assert.ok(!w.outbox.some((m) => /Peanuts|bell 2|waffles/.test(m.html)), "and no email carries it");
  await w.db.query("update requests set day = current_date - 3 where id = $1", [id]);
  assert.equal(await sit(dana), null, "gone for the sitter's parent after the sit");
  await w.db.query("update requests set day = current_date - 9 where id = $1", [id]);
  await w.db.query("select sbs_daily()");
  assert.deepEqual(await w.one("select address, info from requests where id = $1", [id]), { address: "", info: {} });
});

test("both parents are reminded the day before, and the one who hired is asked after, once each", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.query("update requests set reminded_at = now(), asked_at = now()");
  // Leo has never babysat for Priya.
  await w.db.query("delete from requests where sitter_id = $1", [leo]);
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  const run = async (when) => (await w.one("select sbs_daily($1) m", [when])).m.mail.map((m) => [m.kind, m.to.split("@")[0]]);
  const eve = plus(day, -1);
  assert.deepEqual(await run(plus(day, -2) + "T16:00Z"), []);
  assert.deepEqual(await run(eve + "T11:00Z"), [], "not before morning");
  assert.deepEqual((await run(eve + "T16:00Z")).sort(), [["remind", "dana"], ["remind", "priya"]]);
  assert.deepEqual(await run(eve + "T17:00Z"), []);
  assert.deepEqual((await run(plus(day, 1) + "T16:00Z")).sort(), [["after", "dana"], ["after", "priya"]], "both are asked how it went");
  assert.deepEqual(await run(plus(day, 1) + "T17:00Z"), []);
  // The second time Leo babysits for her nobody asks.
  const later = plus(day, 14);
  const { id: next } = await ok(priya, "send_request", { sitter_id: leo, day: later, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id: next, accept: true });
  assert.deepEqual((await run(plus(later, 1) + "T16:00Z")).filter(([k]) => k === "after"), []);
  await w.db.query("delete from requests where id = $1", [next]);
  // The scheduler's own way in, which needs no key and says nothing.
  await w.db.query("update requests set reminded_at = null, day = (now() at time zone 'utc')::date + 1 where id = $1", [id]);
  w.outbox.length = 0;
  const r = await w.browser().post("/tasks/daily");
  assert.deepEqual([r.status, r.data], [200, { ok: true }]);
  assert.equal(w.outbox.filter((m) => !/summary/.test(m.subject)).length, new Date().getUTCHours() >= 15 ? 2 : 0);
  assert.equal((await w.browser().get("/tasks/daily")).status, 404);
});

test("blocking works both ways, cancels what is ahead, and can be taken back", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  const [d, p] = [(await dana.get("/auth/me")).data.me.id, (await priya.get("/auth/me")).data.me.id];
  w.outbox.length = 0;
  const r = await ok(dana, "block", { id: p, on: true });
  assert.deepEqual(r.me.blocked, [{ id: p, name: "Priya Shah" }]);
  assert.ok(w.outbox.length && w.outbox.every((m) => m.to === "priya@example.com" && /canceled/.test(m.subject)), "Priya hears only that it is off");
  assert.equal((await ok(priya, "request", { id })).request.status, "canceled");
  assert.ok(!(await ok(priya, "sitters")).sitters.some((s) => s.id === leo || (s.parent && s.parent.id === d)));
  await no(priya, "sitter", { id: leo }, "not_found");
  await no(priya, "member", { id: d }, "not_found");
  await no(priya, "message_parent", { account_id: d, body: "Why?" }, "blocked");
  await no(dana, "message_parent", { account_id: p, body: "Hi" }, "blocked");
  assert.deepEqual((await priya.get("/auth/me")).data.me.blocked, [], "and is not told of the block");
  assert.equal((await ok(dana, "member", { id: p })).member.blocked, true);
  // Priya cannot undo it. Dana can.
  await ok(priya, "block", { id: d, on: false });
  await no(priya, "sitter", { id: leo }, "not_found");
  await ok(dana, "block", { id: p, on: false });
  assert.equal((await priya.api("sitter", { id: leo })).status, 200);
});

test("a second parent signs in to the same account, hears what the first does, and cannot take it over", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const sam = w.browser();
  assert.equal((await sam.signIn("sam@example.net")).status, 0);
  await no(priya, "add_partner", { name: "Dana", email: "dana@example.com" }, "has_account");
  await ok(dana, "add_partner", { name: "Sam Rivera", email: "Sam@example.net" });
  assert.equal(w.outbox.at(-1).to, "sam@example.net");
  await no(priya, "add_partner", { name: "Sam", email: "sam@example.net" }, "has_account");
  assert.equal((await sam.signIn("sam@example.net")).status, 200);
  const me = async (b) => (await b.get("/auth/me")).data.me;
  assert.deepEqual([(await me(sam)).id === (await me(dana)).id, (await me(sam)).owner, (await me(sam)).agreed, (await me(sam)).called], [true, false, false, "Sam Rivera"]);
  const mail = async () => { w.outbox.length = 0; const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } }); return [id, w.outbox.map((m) => m.to.split("@")[0]).sort()]; };
  assert.deepEqual((await mail())[1], ["dana"], "nothing before agreeing");
  await ok(sam, "partner_agree");
  assert.equal((await me(sam)).agreed, true);
  const [id, to] = await mail();
  assert.deepEqual(to, ["dana", "sam"]);
  await ok(sam, "send_message", { id, body: "He is free", _by: "dana@example.com" });
  assert.deepEqual((await ok(priya, "talk", { id: (await ok(priya, "request", { id })).request.other.id })).talk.messages.slice(-1).map((m) => [m.body, m.signed]), [["He is free", "Sam Rivera"]]);
  // Blocking gives back who is signed in, and not the parent whose account it is.
  const other = (await me(priya)).id;
  for (const on of [true, false]) assert.deepEqual([(await ok(sam, "block", { id: other, on })).me].map((x) => [x.owner, x.called]), [[false, "Sam Rivera"]]);
  await no(sam, "delete_account", {}, "owner");
  await no(sam, "add_partner", { name: "X", email: "x@example.net" }, "owner");
  await no(sam, "delete_account", { _by: "dana@example.com" }, "owner");
  await ok(dana, "remove_partner");
  w.forget();
  assert.equal((await sam.api("family")).status, 401);
});

test("a deleted account leaves nothing behind but the report about it", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  await ok(priya, "report", { sitter_id: leo, reason: "Something" });
  await ok(dana, "add_partner", { name: "Sam", email: "sam@example.net" });
  await w.browser().signIn("sam@example.net");
  w.outbox.length = 0;
  const r = await dana.api("delete_account");
  assert.deepEqual([r.status, r.data, dana.jar.size], [200, { ok: true }, 0]);
  assert.ok(w.outbox.some((m) => m.to === "priya@example.com" && m.subject === "Leo's booking is canceled"));
  for (const t of ["accounts", "invitations", "referral_asks", "partners"]) assert.equal((await w.one("select count(*)::int n from " + t + " where email in ('dana@example.com', 'sam@example.net')")).n, 0, t);
  assert.equal((await w.one("select count(*)::int n from sitters where first_name = 'Leo'")).n, 0);
  assert.ok(!w.users.has("dana@example.com") && !w.users.has("sam@example.net"), "nor a sign-in");
  const evan = w.browser();
  await evan.signIn(ADMIN_EMAIL);
  const notes = [];
  for (const x of (await ok(evan, "admin_reports")).reports) notes.push((await ok(evan, "admin_report", { id: x.id })).report.note);
  assert.match(notes.join(), /About Dana Rivera, dana@example\.com/);
});

test("each email says when, and what is asked", async () => {
  const { letter, plainOf } = await import("../functions/_mail.js");
  const text = (m) => letter({ SUPERADMIN_EMAILS: "evan@example.com" }, "https://x.test", { to: "p+1@example.com", from: "Priya Shah", sitter: "Leo", id: "rqst_1", school: "Lincoln Middle School",
    day: "2027-01-09", start: "18:00", end: "21:30", ...m }).html;
  const plain = (m) => plainOf(text(m));
  assert.match(plain({ kind: "request", more: 1 }), /Priya Shah would like to hire Leo\n\nDate: Saturday, January 9, and 1 more date\nTime: 6-9:30 PM\n/);
  assert.match(plain({ kind: "change", change: { day: "2027-01-10", start: "17:00", end: "20:00", until: "2027-01-08 16:00" } }), /Old: Saturday, January 9\n6-9:30 PM\nNew: Sunday, January 10\n5-8 PM\n\nAccept by Friday, January 8, 4 PM, or the booking is canceled\./);
  assert.match(text({ kind: "changed", asked: true }), /changed their request/);
  for (const kind of ["invite", "partner"]) assert.match(text({ kind }), /\/login#email=p%2B1%40example\.com"/, kind + " fills in the address");
  assert.match(text({ kind: "referral", joins: true }), /refer#email=/);
  assert.doesNotMatch(text({ kind: "referral" }), /#email/);
  const sum = plain({ kind: "digest", period: "weekly", new: { members: 1, booked: 2, reports: 0 }, open: { reports: 3 }, who: [{ name: "Nina <b>New", school: null }] });
  for (const says of ["The past week", "New members: 1\nBookings accepted: 2\n", "Nina bNew: No school yet", "Reports to read: 3", "Email settings"]) assert.ok(sum.includes(says), says);
});

test("a request for several dates is answered though the first has passed or is taken", async () => {
  const { w, dana, priya, hannah, leo, ok, no } = await scene();
  const day = saturday();
  const ask = (b, d, repeat) => ok(b, "send_request", { sitter_id: leo, day: d, start: "12:00", end: "15:00", who: { school: 1 }, repeat });
  // Taken: another family has the first one.
  const many = await ask(priya, day, "3");
  await ok(dana, "decide_request", { id: (await ask(hannah, day, "1")).id, accept: true });
  w.outbox.length = 0;
  await ok(dana, "decide_request", { id: many.id, accept: true });
  const dates = (await ok(priya, "request", { id: many.id })).request.dates.map((x) => x.status);
  assert.deepEqual(dates, ["declined", "accepted", "accepted"]);
  assert.match(w.outbox.at(-1).plain, /and 1 more date\n/);
  // Passed: the line and the page are the next one's.
  const late = await ask(priya, plus(day, 28), "3");
  await w.db.query("update requests set day = current_date - 2 where id = $1", [late.id]);
  const line = (await ok(dana, "requests")).requests.find((r) => r.status === "sent");
  assert.deepEqual([line.day, line.more], [plus(day, 35), 1]);
  const page = (await ok(dana, "request", { id: late.id })).request;
  assert.equal(page.day, plus(day, 35));
  await ok(dana, "decide_request", { id: page.id, accept: true });
  assert.deepEqual((await ok(priya, "request", { id: page.id })).request.dates.map((x) => x.status), ["declined", "accepted", "accepted"]);
  // One that asks for a change stands on its own.
  await ok(priya, "change_request", { id: page.dates[2].id, day: plus(day, 42), start: "13:00", end: "15:00" });
  assert.deepEqual((await ok(dana, "requests")).requests.filter((r) => r.change).map((r) => r.id), [page.dates[2].id]);
  await no(dana, "decide_request", { id: late.id, accept: true }, "not_found");
  // The emails lead to the first date, which stands for the ones that are on.
  assert.equal((await ok(priya, "request", { id: late.id })).request.status, "accepted");
});

test("that a sit is off is told to a parent who turned emails off", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.query("update accounts set mail_off = '{requests,messages,reminders,after,referrals,links}' where email = 'priya@example.com'");
  const book = async (day) => { const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } }); await ok(dana, "decide_request", { id, accept: true }); return id; };
  const id = await book(saturday());
  await book(plus(saturday(), 7));
  w.outbox.length = 0;
  const off = async () => (await ok(priya, "sitter", { id: leo })).sitter.canceled;
  assert.equal(await off(), 0);
  await ok(dana, "cancel_request", { id });
  assert.equal(await off(), 1, "his page counts what his parent called off");
  await ok(dana, "delete_account");
  assert.deepEqual(w.outbox.map((m) => [m.to, m.subject]).filter(([, s]) => /Leo/.test(s)), [["priya@example.com", "Dana Rivera canceled Leo's booking"], ["priya@example.com", "Leo's booking is canceled"]]);
});

test("a block stops referral requests too, and the blocked parent is not told", async () => {
  const { w, dana, priya, ok } = await scene();
  await w.db.query("delete from referral_asks");
  const kai = await ok(priya, "save_sitter", { first_name: "Kai", grade: 9, rate: 10, draft: true, step: "name" });
  for (const step of ["kind", "kids", "price"]) await ok(priya, "save_sitter", { id: kai.id, step });
  await ok(priya, "save_sitter", { id: kai.id, draft: false, visible_to: "known" });
  const p = (await priya.get("/auth/me")).data.me.id;
  const d = (await dana.get("/auth/me")).data.me.id;
  // A parent asked for a referral may open the page, though it is kept for parents they know.
  await ok(priya, "ask_referral", { id: kai.id, account_id: d });
  await ok(dana, "sitter", { id: kai.id });
  await ok(dana, "block", { id: p, on: true });
  await w.db.query("delete from referral_asks");
  w.outbox.length = 0;
  await ok(priya, "ask_referral", { id: kai.id, name: "Dana", email: "dana@example.com" });
  assert.deepEqual([w.outbox.length, (await ok(dana, "notices")).notices.filter((n) => n.kind === "ask")], [0, []]);
  assert.equal((await ok(priya, "talk", { id: d })).talk.open, false);
});

test("nobody accepts a date or a time they were not shown", async () => {
  const { dana, priya, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(priya, "change_request", { id, day: plus(day, 1), start: "13:00", end: "16:00" });
  await no(dana, "decide_request", { id, accept: true, day, start: "12:00", end: "15:00" }, "moved");
  await ok(dana, "decide_request", { id, accept: true, day: plus(day, 1), start: "13:00", end: "16:00" });
  await ok(priya, "change_request", { id, day, start: "13:00", end: "15:00" });
  await ok(priya, "change_request", { id, day, start: "17:00", end: "23:00" });
  await no(dana, "answer_change", { id, accept: true, day, start: "13:00", end: "15:00" }, "moved");
  await ok(dana, "answer_change", { id, accept: true, day, start: "17:00", end: "23:00" });
});

test("a change cannot be agreed to once another family has that time", async () => {
  const { dana, priya, hannah, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "14:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  await ok(priya, "change_request", { id, day, start: "18:00", end: "20:00" });
  const other = await ok(hannah, "send_request", { sitter_id: leo, day, start: "18:00", end: "20:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id: other.id, accept: true });
  await no(dana, "answer_change", { id, accept: true }, "taken");
});

test("a sitter's page removed or an account suspended calls off what is ahead and says so", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.query("delete from requests");
  const day = saturday();
  const book = async (d) => { const { id } = await ok(priya, "send_request", { sitter_id: leo, day: d, start: "12:00", end: "15:00", who: { school: 1 }, repeat: "2" }); await ok(dana, "decide_request", { id, accept: true }); return id; };
  const id = await book(day);
  await ok(priya, "request", { id });
  const evan = w.browser();
  await evan.signIn("evan@example.com");
  w.outbox.length = 0;
  const d = (await dana.get("/auth/me")).data.me.id;
  assert.equal((await evan.api("admin_set_account", { id: d, status: "suspended" })).status, 200);
  assert.deepEqual(w.outbox.map((m) => m.to), ["priya@example.com"]);
  assert.match(w.outbox[0].plain, /The other dates are canceled too\./);
  assert.equal(w.outbox[0].subject, "Student Babysitters canceled Leo's booking", "Dana did not");
  const line = (await ok(priya, "requests")).requests.find((r) => r.id === id);
  assert.deepEqual([line.status, line.unread], ["canceled", true]);
  assert.equal((await priya.api("send_message", { account_id: d, body: "Hello?" })).data.reason, "closed");
  await evan.api("admin_set_account", { id: d, status: "active" });
  const next = await book(plus(day, 14));
  w.outbox.length = 0;
  await ok(dana, "remove_sitter", { id: leo });
  assert.equal(w.outbox.length, 1);
  assert.equal((await ok(priya, "request", { id: next })).request.status, "canceled");
});

test("two parents changing house info keep both changes", async () => {
  const { dana, ok } = await scene();
  await ok(dana, "save_house", { health: "Peanuts" });
  await ok(dana, "save_house", { wifi: "Guest" });
  const { house } = await ok(dana, "house");
  assert.deepEqual([house.health, house.wifi], ["Peanuts", "Guest"]);
});

test("reminders say the right thing to each parent, again when a sit moves, and to a second parent", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await ok(priya, "add_partner", { name: "Raj", email: "raj@example.net" });
  const raj = w.browser();
  await raj.signIn("raj@example.net");
  await ok(raj, "partner_agree");
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  await w.db.query("update requests set reminded_at = now(), asked_at = now() where id <> $1", [id]);
  const due = async (d) => (await w.one("select sbs_daily($1) m", [plus(d, -1) + "T16:00:00Z"])).m.mail.filter((m) => m.kind === "remind");
  const first = await due(day);
  assert.deepEqual(first.map((m) => [m.to, !!m.mine]).sort(), [["dana@example.com", true], ["priya@example.com", false]], "the sitter's parent is the one whose sitter it is");
  assert.equal((await due(day)).length, 0, "once");
  await ok(priya, "change_request", { id, day: plus(day, 7), start: "12:00", end: "15:00" });
  await ok(dana, "answer_change", { id, accept: true });
  assert.equal((await due(plus(day, 7))).length, 2, "again for the new date");
  // Raj gets one of his own.
  const { deliverAll } = await import("../functions/_mail.js");
  w.outbox.length = 0;
  const real = globalThis.fetch;
  globalThis.fetch = w.outside;
  try { await deliverAll(w.env, new Request("https://x.test/"), first); } finally { globalThis.fetch = real; }
  assert.deepEqual(w.outbox.map((m) => m.to).sort(), ["dana@example.com", "priya@example.com", "raj@example.net"]);
});

test("a phone number goes 30 days after a sit, and a price that is not whole dollars is refused", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  const phone = async (ago) => { await w.db.query("update requests set day = current_date - $2::int where id = $1", [id, ago]); return (await ok(priya, "request", { id })).request.phone; };
  assert.deepEqual([await phone(28), await phone(32)], ["718 555 0142", ""]);
  const before = await w.one("select rate, rate_extra from sitters where id = $1", [leo]);
  await no(dana, "save_sitter", { id: leo, rate_extra: "2.50" }, "rate_extra");
  await no(dana, "save_sitter", { id: leo, rate: "17.50" }, "rate");
  await no(dana, "save_sitter", { first_name: "Kit", grade: 9, draft: true, rate: "17.50" }, "rate");
  assert.deepEqual(await w.one("select rate, rate_extra from sitters where id = $1", [leo]), before);
});

test("tonight can still be asked for, and hours left after midnight cannot", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { d } = await w.one("select to_char(sbs_today(), 'YYYY-MM-DD') d");
  await ok(dana, "set_days", { id: leo, from: d, to: d, mode: "hours", start: "18:00", end: "02:00" });
  await ok(priya, "send_request", { sitter_id: leo, day: d, start: "22:00", end: "23:30", who: { school: 1 } });
  const day = saturday();
  await ok(dana, "set_days", { id: leo, from: day, to: day, mode: "hours", start: "10:00", end: "02:00" });
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "20:00", end: "01:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  assert.deepEqual((await ok(priya, "sitter", { id: leo })).sitter.calendar.find((c) => c.day === day).spans, [["10:00", "20:00"]]);
});

test("a sit that has just ended is not undone by a block", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  // Ended an hour ago in New York, and not yet by Honolulu's clock.
  await w.db.query("update requests set day = x::date, start_time = '00:00', end_time = x::time from (select date_trunc('minute', now() at time zone 'America/New_York' - interval '1 hour') x) t where id = $1", [id]);
  await ok(priya, "block", { id: (await dana.get("/auth/me")).data.me.id, on: true });
  assert.equal((await ok(priya, "request", { id })).request.status, "accepted");
});

test("the parent who hired has their own referral on the booking, and the other parent does not", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  await w.db.query("update requests set day = current_date - 2 where id = $1", [id]);
  const seen = async (b) => { const { review, may_review } = (await ok(b, "request", { id })).request; return { review, may_review }; };
  await ok(priya, "unrecommend", { sitter_id: leo });
  assert.deepEqual(await seen(priya), { review: null, may_review: true });
  await ok(priya, "recommend", { sitter_id: leo, relation: "hired", note: "Great with ours." });
  assert.deepEqual(await seen(priya), { review: { relation: "hired", note: "Great with ours." }, may_review: false });
  assert.equal((await seen(dana)).review, null);
  await ok(priya, "unrecommend", { sitter_id: leo });
  assert.deepEqual(await seen(priya), { review: null, may_review: true });
});

test("a family's own second parent is not asked for a referral, and another's is asked once", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  await w.db.query("delete from referral_asks");
  for (const [b, email] of [[dana, "sam@example.net"], [priya, "raj@example.net"]]) {
    await ok(b, "add_partner", { name: "X", email });
    const x = w.browser();
    await x.signIn(email);
    await ok(x, "partner_agree");
  }
  await no(dana, "ask_referral", { id: leo, name: "Sam", email: "sam@example.net" }, "self");
  await ok(dana, "ask_referral", { id: leo, name: "Raj", email: "raj@example.net" });
  await ok(dana, "ask_referral", { id: leo, name: "Priya", email: "priya@example.com" });
  assert.equal((await w.one("select count(*)::int n from referral_asks")).n, 1);
});

test("whether a sit is over goes by the clock where it is", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const zone = async (lng) => { await w.db.query("update accounts set lng = $1 where email = 'dana@example.com'", [lng]); return (await w.one("select sbs_zone(r) z from requests r limit 1")).z; };
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 }, repeat: "3" });
  await w.db.query("delete from requests where id <> $1 and series is distinct from $1", [id]);
  await ok(dana, "decide_request", { id, accept: true });
  assert.deepEqual([await zone(-73.98), await zone(-87.6), await zone(-104.9), await zone(-118.2)], ["America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles"]);
  // It ends an hour from now in Los Angeles, and ended two hours ago in New York.
  const at = async (place, hours) => w.db.query("update requests set day = x::date, start_time = '00:00', end_time = x::time from (select date_trunc('minute', now() at time zone '" + place + "' + $2::int * interval '1 hour') x) t where id = $1", [id, hours]);
  const over = async () => (await w.one("select sbs_over(r) o from requests r where id = $1", [id])).o;
  await at("America/Los_Angeles", 1);
  assert.equal(await over(), false);
  await zone(-73.98);
  assert.equal(await over(), true);
  // The dates still ahead are a line of their own, and canceling them all leaves the one that happened.
  await at("America/New_York", -1);
  const lines = (await ok(priya, "requests")).requests;
  assert.deepEqual(lines.map((r) => [r.id === id, r.more]).sort(), [[false, 1], [true, 0]]);
  const later = lines.find((r) => r.id !== id).id;
  // A change waiting on it cannot bring it back once the two are blocked.
  await w.db.query("update requests set change = jsonb_build_object('by', from_id, 'day', to_char(current_date + 30, 'YYYY-MM-DD'), 'start', '12:00', 'end', '15:00') where id = $1", [id]);
  await ok(priya, "cancel_request", { id: later, all: true });
  assert.equal((await ok(priya, "sitter", { id: leo })).sitter.canceled, 0, "what the parent who hires calls off is not held against him");
  // Whoever writes the latest news on the first date is not who canceled another.
  await w.db.query("update requests set state_by = to_id where id = $1", [id]);
  assert.equal((await ok(priya, "sitter", { id: leo })).sitter.canceled, 0);
  assert.equal((await ok(priya, "request", { id })).request.status, "accepted");
  await ok(dana, "block", { id: (await priya.get("/auth/me")).data.me.id, on: true });
  assert.equal((await ok(priya, "request", { id })).request.change, null);
  await no(priya, "change_request", { id, day: plus(saturday(), 14), start: "12:00", end: "15:00" }, "closed");
});

test("the sitter's parent sees the town before answering, and nothing of the street", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const ask = async (address, n) => (await ok(priya, "send_request", { sitter_id: leo, day: plus(saturday(), 7 * n), start: "12:00", end: "15:00", who: { school: 1 }, address, area: "Somewhere else", note: "Is he free?" })).id;
  const shown = async (id) => { const r = (await ok(dana, "request", { id })).request; assert.equal(r.sit, null); return r.area; };
  const one = await ask("288 12th St, Apt 2, Brooklyn, NY 11215", 0);
  assert.equal(await shown(one), "Brooklyn, NY 11215");
  // One that does not say is looked up, and one nobody can place says nothing.
  assert.equal(await shown(await ask("412 7th St", 1)), "Brooklyn, NY 11215");
  assert.equal(await shown(await ask("Oak Lane NY", 2)), "");
  const card = (await ok(dana, "talk", { id: (await priya.get("/auth/me")).data.me.id })).talk.bookings.find((b) => b.id === one);
  assert.deepEqual([card.area, card.kids, card.rate > 0], ["Brooklyn, NY 11215", 1, true]);
  const answers = JSON.stringify([await dana.api("request", { id: one }), await dana.api("requests"), await dana.api("talks"), w.outbox]);
  assert.doesNotMatch(answers, /288|12th|Apt 2/);
  await no(marcus, "request", { id: one }, "not_found");
  assert.equal(await shown(await ask("300 Sterling Pl, Queens, NY 11238", 3)), "Queens, NY 11238");
  await ok(dana, "block", { id: (await priya.get("/auth/me")).data.me.id, on: true });
  assert.equal((await ok(dana, "request", { id: one })).request.area, "");
});

test("kids are saved once, counted by age on the day, and named only once a sit is accepted", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const y = Number(saturday().slice(0, 4));
  const m = saturday().slice(5, 7);
  // Five in the very month of the sit, and nine.
  const [sam] = (await ok(priya, "save_kids", { name: "Sam", born: y - 5 + "-" + m, usual: true })).kids;
  const { kids } = await ok(priya, "save_kids", { name: "Nico", born: y - 9 + "-" + m, usual: false });
  assert.deepEqual((await priya.get("/auth/me")).data.me.kids, kids);
  for (const bad of [{ name: "", born: "2020-01" }, { name: "X", born: "2020-13" }, { name: "X", born: "1999-01" }, { name: "X", born: y + 1 + "-12" }, { name: "X" }]) assert.equal((await priya.api("save_kids", bad)).status, 400, JSON.stringify(bad));
  await no(priya, "save_kids", { id: "kidd_0000000000000000", name: "X", born: "2020-01" }, "not_found");
  await no(dana, "save_kids", { id: sam.id, remove: true }, "not_found");

  const ask = { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", address: "288 12th St" };
  await no(priya, "send_request", ask, "kids");
  const { id } = await ok(priya, "send_request", { ...ask, who: { school: 1 } });
  const seen = async (b) => (await ok(b, "request", { id })).request;
  assert.deepEqual([(await seen(dana)).who, (await seen(dana)).kids], [{ school: 1 }, 1]);
  assert.doesNotMatch(JSON.stringify([await dana.api("request", { id }), await dana.api("talks"), w.outbox]), /Sam/, "no name before it is accepted, nor in an email");
  await ok(dana, "decide_request", { id, accept: true });
  assert.equal((await seen(dana)).sit.house.kids, "Sam (5)", "the one of the age asked for, and how old");
  await w.db.query("update requests set who = '{\"school\": 2}', kids = 2 where id = $1", [id]);
  assert.equal((await seen(dana)).sit.house.kids, "", "nobody is named when more were asked for");
  await w.db.query("update requests set who = '{\"school\": 1, \"toddler\": 1}' where id = $1", [id]);
  assert.equal((await seen(dana)).sit.house.kids, "", "nor when the ages differ");
  await w.db.query("update requests set who = '{\"school\": 1}', kids = 1 where id = $1", [id]);
  assert.doesNotMatch(JSON.stringify(await seen(dana)), new RegExp("Nico|" + sam.born + "|" + sam.id));
  await ok(priya, "save_kids", { id: sam.id, remove: true });
  assert.equal((await seen(dana)).sit.house.kids, "");
});

test("families are connected by what both of them say, or by a grade, seen from the reader's side", async () => {
  const { w, dana, priya, marcus, hannah, leah, leo, ok } = await scene();
  await w.db.exec("delete from invitations; delete from connections; delete from requests");
  const idOf = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  const id = Object.fromEntries(await Promise.all(["dana", "priya", "marcus", "hannah", "leah"].map(async (n) => [n, await idOf(n)])));
  const tie = async (b, other) => (await ok(b, "member", { id: id[other] })).member.tie;
  const know = (b, other, on = true) => ok(b, "know", { id: id[other], on });
  assert.deepEqual(await tie(priya, "dana"), { known: false, tapped: false, class: [], parents: null, mutual: 0 });

  // One side's word changes only what that side sees.
  await know(priya, "leah");
  assert.equal((await tie(priya, "leah")).known, true);
  await know(priya, "leah", false);
  assert.equal((await tie(priya, "leah")).known, false, "and it can be taken back");
  await know(priya, "leah");
  assert.equal((await tie(leah, "priya")).known, false);
  // Leah is told, and says it back from there.
  assert.deepEqual((await ok(leah, "may_know")).says.map((x) => [x.id, x.name]), [[id.priya, "Priya Shah"]]);
  const news = async (who) => (await ok(who, "notices")).notices.filter((n) => ["says", "too"].includes(n.kind)).map((n) => [n.kind, n.person.name, n.new]);
  assert.ok((await ok(leah, "sitters")).unread.notices >= 1);
  assert.deepEqual(await news(leah), [["says", "Priya Shah", true]]);
  assert.equal((await ok(leah, "sitters")).unread.notices, 0, "once she has looked");
  await know(leah, "priya");
  assert.deepEqual((await ok(leah, "may_know")).says, []);
  // And Priya sees that, the same way.
  assert.deepEqual(await news(priya), [["too", "Leah Kim", true]]);
  assert.deepEqual(await news(priya), [["too", "Leah Kim", false]]);

  // Parents at the reader's own school who know a family are counted, and never named.
  await know(hannah, "dana");
  assert.equal((await tie(priya, "dana")).parents, null, "Dana has not said she knows Hannah");
  await know(dana, "hannah");
  assert.deepEqual((await tie(priya, "dana")).parents, { school: "Maple Street School", count: 1 });
  assert.doesNotMatch(JSON.stringify(await tie(priya, "dana")), /Hannah/);
  assert.equal((await tie(leah, "dana")).parents, null, "Leah has no kid at that school");
  await ok(hannah, "block", { id: id.dana, on: true });
  assert.equal((await tie(priya, "dana")).parents, null);
  await ok(hannah, "block", { id: id.dana, on: false });
  // A sit counts once it has happened, and not before.
  await w.db.query("insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, status) values ($1, 'Leo', $2, $3, current_date + 3, '12:00', '15:00', 1, 'accepted')", [leo, id.hannah, id.dana]);
  assert.equal((await tie(priya, "dana")).parents, null);
  await w.db.query("update requests set day = current_date - 3 where from_id = $1", [id.hannah]);
  assert.equal((await tie(priya, "dana")).parents.count, 1);
  const met = await tie(hannah, "dana");
  assert.deepEqual([met.known, met.tapped], [true, false]);

  // A request tells the sitter's parent that they are said to be known, and not the one asking.
  await know(priya, "dana");
  // Dana sent her Leo's link.
  await w.db.query("insert into link_visits (sitter_id, email, account_id) values ($1, 'priya@example.com', $2)", [leo, id.priya]);
  const { id: sit } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  assert.deepEqual([(await ok(dana, "request", { id: sit })).request.tie.says, (await ok(dana, "request", { id: sit })).request.tie.known], [true, false]);
  assert.equal((await ok(priya, "request", { id: sit })).request.tie.says, false);

  // The same grade at the same school, once both have said so.
  const maple = (await w.one("select id from schools where name = 'Maple Street School'")).id;
  const grade = async (b, grades) => {
    for (const k of (await b.get("/auth/me")).data.me.kids) await b.api("save_kids", { id: k.id, remove: true });
    let r;
    for (const g of grades) r = await b.api("save_kids", { name: "Kid", born: "2018-05", school_id: maple, grade: g });
    return r;
  };
  await grade(hannah, [3, 0]);
  const inClass = async () => (await ok(hannah, "may_know")).people.filter((p) => p.why === "class");
  assert.deepEqual(await inClass(), []);
  await grade(priya, [3, 5]);
  const [mate] = await inClass();
  assert.deepEqual([mate.id, mate.tie.class.map((c) => [c.school, c.grade])], [id.priya, [["Maple Street School", 3]]]);
  assert.match(mate.name, /^Priya \w\.$/, "a last name stays held back");
  assert.doesNotMatch(JSON.stringify(mate), /"grade":5/, "nor any grade that is not shared");
  assert.deepEqual((await tie(marcus, "priya")).class, []);
  // A profile saved keeps them.
  await hannah.api("update_account", { name: "Hannah Goldberg" });
  assert.deepEqual((await hannah.get("/auth/me")).data.me.schools.find((x) => x.id === maple).grades, [0, 3]);
  // Nobody can go through a school grade by grade.
  let last;
  for (const g of [1, 2, 4, 6, 7, 8, 9, 10, 11]) last = await grade(hannah, [g]);
  assert.equal(last.data.reason, "grades");
});

test("being let in by the admin is not knowing them", async () => {
  const w = await makeWorld();
  await w.db.query("insert into accounts (email, name, newcomer, welcomed_at) values ('new.one@example.com', 'New One', true, now())");
  const { id } = await w.one("select id from accounts where email = 'new.one@example.com'");
  const admin = w.browser();
  await admin.signIn(ADMIN_EMAIL);
  const evan = (await admin.get("/auth/me")).data.me.id;
  await admin.api("admin_approve", { id });
  const them = w.browser();
  await them.signIn("new.one@example.com");
  assert.equal((await them.api("member", { id: evan })).data.member.known, false);
  assert.equal((await admin.api("member", { id })).data.member.known, false);
});

test("a kid's school and grade are the family's, move up each summer, and leave the old school behind", async () => {
  const { w, priya, ok, no } = await scene();
  const school = async (name) => (await w.one("select id from schools where name = $1", [name])).id;
  const [maple, lincoln, harbor] = [await school("Maple Street School"), await school("Lincoln Middle School"), await school("Harbor Hill School")];
  const mine = async () => (await priya.get("/auth/me")).data.me;
  const at = async () => Object.fromEntries((await mine()).schools.map((s) => [s.name, [s.by_kid, s.grades]]));
  await setSchools(priya, []);
  const kid = { name: "Sam", born: "2016-05", usual: true };
  const { kids: [sam] } = await ok(priya, "save_kids", { ...kid, school_id: maple, grade: 5 });
  assert.deepEqual([sam.school.name, sam.grade], ["Maple Street School", 5]);
  assert.deepEqual(await at(), { "Maple Street School": [true, [5]] });
  // One with no school, and one at the same school, change nothing of Sam's.
  await ok(priya, "save_kids", { name: "Baby", born: "2025-05" });
  const { kids } = await ok(priya, "save_kids", { name: "Mia", born: "2018-05", school_id: maple, grade: 2 });
  assert.deepEqual((await at())["Maple Street School"], [true, [2, 5]]);

  // The next summer both are a grade up, and the family is asked to look.
  assert.equal((await mine()).new_year, false);
  await w.db.exec("update accounts set kids = (select jsonb_agg(k || jsonb_build_object('class_year', (k ->> 'class_year')::int - 1, 'year', (k ->> 'year')::int - 1)) from jsonb_array_elements(kids) k) where kids <> '[]'");
  const later = await mine();
  assert.deepEqual([later.new_year, later.kids.map((k) => k.grade)], [true, [6, null, 3]]);
  // Sam moves on, and the old school is still Mia's. Mia is held back.
  await ok(priya, "save_kids", { ...kid, id: sam.id, school_id: lincoln, grade: 6 });
  await ok(priya, "save_kids", { id: kids[2].id, name: "Mia", born: "2018-05", school_id: maple, grade: 2 });
  assert.deepEqual(await at(), { "Lincoln Middle School": [true, [6]], "Maple Street School": [true, [2]] });
  assert.equal((await mine()).new_year, false);
  // When Mia changes schools too, nobody is at Maple Street, and it stays as one they went to.
  await ok(priya, "save_kids", { id: kids[2].id, name: "Mia", born: "2018-05", school_id: harbor, grade: 2 });
  assert.deepEqual((await at())["Maple Street School"], [false, []]);
  await ok(priya, "save_school", { id: lincoln, remove: true });
  assert.ok((await at())["Lincoln Middle School"], "a kid's own school goes only with the kid");
  await ok(priya, "save_school", { id: maple, remove: true });
  await ok(priya, "save_kids", { id: sam.id, remove: true });
  assert.deepEqual(Object.keys(await at()), ["Harbor Hill School"]);
  await no(priya, "save_kids", { ...kid, school_id: "schl_0000000000000000", grade: 5 }, "not_found");
});

test("a family that hires sees about how far the ride home is, and nobody else does", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.query("update sitters set needs_ride = true where id = $1", [leo]);
  await w.db.query("update accounts set area_lat = 40.70, area_lng = -73.987 where email = 'dana@example.com'");
  const home = (await priya.get("/auth/me")).data.me.address;
  assert.equal((await ok(priya, "sitter", { id: leo, where: home })).sitter.ride, 2);
  assert.equal((await ok(priya, "sitter", { id: leo })).sitter.ride, null, "with no address to measure from");
  assert.equal((await ok(dana, "sitter", { id: leo, where: home })).sitter.ride, null, "nor for his own parent");
  const ask = { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } };
  const { id: here } = await ok(priya, "send_request", { ...ask, address: home });
  assert.equal((await ok(priya, "request", { id: here })).request.ride, 2);
  assert.equal((await ok(dana, "request", { id: here })).request.ride, null);
  const { id: there } = await ok(priya, "send_request", { ...ask, day: plus(saturday(), 7), address: "1 Elm St" });
  assert.equal((await ok(priya, "request", { id: there })).request.ride, null, "a sit somewhere else is not measured");
});

test("every tile can say about how far away the sitter is, and a new page is seen by every member", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.exec("update accounts set area_lat = lat + 2 / 69.1, area_lng = lng where email = 'dana@example.com'");
  await w.db.exec("update accounts set lat = d.lat, lng = d.lng from (select lat, lng from accounts where email = 'dana@example.com') d where email = 'priya@example.com'");
  const tile = async (b, body = {}) => (await ok(b, "sitters", body)).sitters.find((s) => s.id === leo);
  assert.equal((await tile(priya)).away, 2, "from home when no address is searched");
  await ok(priya, "save", { sitter_id: leo, on: true });
  assert.equal((await tile(priya, { saved: true })).away, 2);
  assert.doesNotMatch(JSON.stringify(await tile(priya)), /area_l|"lat"|"lng"/);
  const { id } = await ok(dana, "save_sitter", { first_name: "Kai", grade: 9, draft: true, step: "name" });
  assert.equal((await ok(dana, "family")).sitters.find((s) => s.id === id).visible_to, "everyone");
});

test("a member is asked which parents at their schools or known to parents they know they know, by whole name unless one holds theirs back", async () => {
  const { w, dana, hannah, marcus, ok } = await scene();
  await w.db.exec("update accounts set initial_only = false");
  const id = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  // Someone a few doors away with no school, and one Priya knows who has none either.
  await w.db.exec("insert into accounts (email, name, welcomed_at, lat, lng) select 'near@example.com', 'Nell Nearby', now(), lat, lng from accounts where email = 'hannah@example.com'");
  await w.db.exec("insert into accounts (email, name, welcomed_at, lat, lng) values ('far@example.com', 'Farah Away', now(), 42.88, -78.87)");
  const both = (a, b) => w.db.query("insert into connections (account_id, other_id) values ($1, $2), ($2, $1) on conflict do nothing", [a, b]);
  await both(await id("hannah"), await id("priya"));
  await both(await id("priya"), await id("far"));
  const list = async (b = hannah, body = {}) => (await ok(b, "may_know", body)).people;
  const first = await list();
  const names = first.map((p) => p.name);
  assert.ok(names.includes("Farah Away") && !names.includes("Nell Nearby"), names.join());
  const farah = first.find((p) => p.name === "Farah Away");
  assert.deepEqual([farah.why, farah.common], ["", 1], "one parent in common, and not who");
  assert.ok(first.some((p) => p.why === "school" && p.at) && first.every((p) => !p.tie.known), "parents at her schools, and nobody she knows already");
  assert.deepEqual([...new Set(first.map((p) => p.why))], ["class", "school", ""].filter((y) => first.some((p) => p.why === y)), "the closest first");
  assert.doesNotMatch(JSON.stringify(first), /"lat"|"lng"|miles|area_|@example|address/);
  assert.equal((await ok(hannah, "may_know")).more, false);
  // One she says she knows is not asked about again.
  const pick = first.find((p) => p.why === "school");
  await ok(hannah, "know", { id: pick.id, on: true });
  assert.ok(!(await list()).some((p) => p.id === pick.id));
  // A parent may show a last initial, here and everywhere else, until the two have to do with each other.
  const other = first.find((p) => p.id !== pick.id && /\s\S{2,}$/.test(p.name) && p.name !== "Farah Away" && p.why === "school");
  const them = { [await id("dana")]: dana, [await id("marcus")]: marcus }[other.id];
  await w.db.query("update accounts set initial_only = true where id = $1", [other.id]);
  assert.match((await list()).find((p) => p.id === other.id).name, /^\S+ \S\.$/);
  assert.match((await ok(hannah, "member", { id: other.id })).member.name, /^\S+ \S\.$/);
  if (them) { await ok(them, "update_account", { name: other.name, initial_only: false }); assert.equal((await list()).find((p) => p.id === other.id).name, other.name); }
  // Someone new, whom nobody has said they know, gets whole names too. That is who needs them.
  await w.db.query("update accounts set newcomer = true where id = $1", [await id("marcus")]);
  assert.ok((await ok(marcus, "may_know")).people.some((p) => /\s\S{2,}$/.test(p.name)));
  assert.equal((await w.one("select sbs_named($1, $2) n", [await id("marcus"), await id("near")])).n, "Nell Nearby");
});

test("a tile counts the parents at your school who hired a sitter, each once, after the sit, and never says who", async () => {
  const { w, priya, dana, leo, ok } = await scene();
  await w.db.exec("delete from requests");
  const id = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  await w.db.exec("delete from account_schools where account_id in (select id from accounts where email in ('priya@example.com', 'hannah@example.com', 'marcus@example.com'))");
  await w.db.exec("insert into account_schools (account_id, school_id) select a.id, s.id from accounts a, schools s where s.name = 'Maple Street School' and a.email in ('priya@example.com', 'hannah@example.com')");
  const hire = async (from, ago) => w.db.query("insert into requests (sitter_id, sitter_name, from_id, to_id, day, start_time, end_time, kids, status) values ($1, 'Leo', $2, $3, current_date - $4::int, '12:00', '15:00', 1, 'accepted')", [leo, await id(from), await id("dana"), ago]);
  const says = async (b = priya) => (await ok(b, "sitter", { id: leo })).sitter.hired_at;
  await hire("hannah", -3);
  assert.equal(await says(), null, "a sit still ahead");
  await hire("hannah", 5);
  await hire("hannah", 12);
  await hire("marcus", 8);
  await hire("priya", 6);
  assert.deepEqual(await says(), { school: "Maple Street School", count: 1 }, "one family, not the reader, and not one from elsewhere");
  assert.equal(await says(dana), null, "nor for his own parent");
  assert.ok(!Object.keys(await says()).includes("id"));
  await ok(dana, "block", { id: await id("hannah"), on: true });
  assert.equal(await says(), null);
});

test("notifications are what is neither a booking nor a message, each for the parent it concerns", async () => {
  const { w, priya, ok } = await scene();
  const id = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  await ok(priya, "notices");
  const kinds = async () => (await ok(priya, "notices")).notices.filter((n) => n.new).map((n) => n.kind).sort();
  assert.deepEqual(await kinds(), []);
  // Someone she invited signs up, with a kid in the grade of hers.
  await ok(priya, "invite", { email: "ivy@example.com", name: "Ivy" });
  await w.db.exec("insert into accounts (email, name, welcomed_at, created_at) values ('ivy@example.com', 'Ivy Invited', now(), now())");
  await w.db.query("update invitations set account_id = $1, accepted_at = now() where email = 'ivy@example.com'", [await id("ivy")]);
  assert.deepEqual(await kinds(), ["here"]);
  // Another parent in a grade of her kids' joins.
  await w.db.exec("insert into accounts (email, name, welcomed_at, created_at) values ('gil@example.com', 'Gil Grade', now(), now())");
  await w.db.query("insert into account_schools (account_id, school_id) select $1, school_id from account_schools where account_id = $2 limit 1", [await id("gil"), await id("priya")]);
  await w.db.query("update account_schools set class_years = array[sbs_school_year() + 6] where account_id = $1 or (account_id = $2 and school_id in (select school_id from account_schools where account_id = $1))", [await id("gil"), await id("priya")]);
  assert.deepEqual(await kinds(), ["grades"]);
  // A new school year, and somebody blocked is not there.
  await w.db.query("insert into connections (account_id, other_id) values ($1, $2)", [await id("gil"), await id("priya")]);
  await w.db.query("insert into blocks (account_id, other_id) values ($1, $2)", [await id("priya"), await id("gil")]);
  assert.equal((await ok(priya, "notices")).notices.some((n) => n.person && n.person.name === "Gil Grade"), false);
  await w.db.query("update accounts set kids = jsonb_build_array(jsonb_build_object('id', 'kidd_0000000000000000', 'name', 'Ada', 'class_year', sbs_school_year() + 6, 'year', 2000)) where id = $1", [await id("priya")]);
  assert.equal((await ok(priya, "notices")).notices.filter((n) => n.kind === "year").length, 1);
});

test("a parent who says they know you comes with where you may know them from", async () => {
  const { w, priya, hannah, ok } = await scene();
  const id = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  const [p, h] = [await id("priya"), await id("hannah")];
  await w.db.exec("delete from requests; delete from connections; delete from invitations; update accounts set kids = '[]'; delete from account_schools");
  await ok(hannah, "know", { id: p, on: true });
  const why = async () => { const [x] = (await ok(priya, "may_know")).says; assert.equal(x.id, h); assert.doesNotMatch(JSON.stringify(x), /miles|area_/); return [x.why, x.at, x.grade]; };
  await w.db.query("update accounts set lat = o.lat, lng = o.lng from (select lat, lng from accounts where id = $2) o where id = $1", [h, p]);
  assert.deepEqual(await why(), ["", "", null], "living near is not a reason, and is not said");
  await w.db.query("insert into account_schools (account_id, school_id) select a, s.id from unnest(array[$1, $2]::text[]) a, schools s where s.name = 'Maple Street School'", [p, h]);
  assert.deepEqual(await why(), ["school", "Maple Street School", null]);
  await w.db.exec("update account_schools set class_years = array[sbs_school_year() + 9]");
  assert.deepEqual(await why(), ["class", "Maple Street School", 3]);
});

test("a change nobody answers in time calls the booking off, once, and both parents hear", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  const day = saturday();
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day, start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id, accept: true });
  // The answer is due within a day, or before a sit that is sooner.
  const by = async (d, t) => (await w.one("select extract(epoch from sbs_answer_by(r, $2, $3) - now())::float / 3600 h from requests r where id = $1", [id, d, t])).h;
  const far = await by(plus(day, 14), "12:00");
  assert.ok(far > 22.9 && far <= 24, "a day: " + far);
  await ok(priya, "change_request", { id, day: plus(day, 7), start: "12:00", end: "15:00" });
  assert.ok(Date.parse((await ok(dana, "request", { id })).request.change.until) > Date.now());
  assert.match(w.outbox.at(-1).plain, /Accept by \w+day, \w+ \d+, \d/);
  const lapse = async () => (await w.browser().post("/tasks/lapse")).status;
  w.outbox.length = 0;
  assert.equal(await lapse(), 200);
  assert.deepEqual([w.outbox.length, (await ok(dana, "request", { id })).request.status], [0, "accepted"], "not before its time");
  await w.db.query("update requests set change = change || jsonb_build_object('until', now() - interval '1 minute') where id = $1", [id]);
  await no(dana, "answer_change", { id, accept: true }, "late");
  await w.db.query("update accounts set mail_off = '{requests}'");
  await lapse();
  await lapse();
  assert.equal((await ok(dana, "request", { id })).request.status, "canceled");
  assert.equal((await w.one("select canceled_at is not null and canceled_by is null as ok from requests where id = $1", [id])).ok, true, "neither of them did it");
  assert.deepEqual(w.outbox.map((m) => m.to).sort(), ["dana@example.com", "priya@example.com"], "once each, whatever they turned off");
  assert.match(w.outbox.find((m) => m.to.startsWith("priya")).plain, /Dana Rivera did not answer about the new date or time by/);
  assert.match(w.outbox.find((m) => m.to.startsWith("dana")).plain, /You did not answer Priya Shah/);
  assert.equal((await w.browser().get("/tasks/lapse")).status, 404);
});

test("each member chooses their emails, and a summary goes out once, when there is something to say", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  await no(dana, "save_mail", { key: "is_admin", on: true }, "not_found");
  assert.deepEqual((await ok(dana, "save_mail", { key: "requests", on: false })).mail_off, ["requests"]);
  assert.deepEqual((await ok(dana, "save_mail", { key: "requests", on: false })).mail_off, ["requests"], "listed once");
  w.outbox.length = 0;
  const ask = { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } };
  await ok(priya, "send_request", ask);
  assert.deepEqual(w.outbox, []);
  assert.deepEqual((await ok(dana, "save_mail", { key: "requests", on: true })).mail_off, []);
  await ok(priya, "send_request", { ...ask, day: plus(saturday(), 7) });
  assert.deepEqual(w.outbox.map((m) => m.to), ["dana@example.com"]);
  // The summaries.
  const due = async (when) => (await w.one("select sbs_digests($1, $2) d", [[ADMIN_EMAIL], when])).d.map((m) => m.period).sort();
  await w.db.query("update accounts set digest = '{daily,weekly,monthly}' where email = $1", [ADMIN_EMAIL]);
  assert.deepEqual(await due("2099-06-01T14:00:00Z"), [], "not before the morning");
  assert.deepEqual(await due("2099-06-01T15:00:00Z"), ["monthly", "weekly"], "a Monday the first, with nothing new for a daily one");
  assert.deepEqual(await due("2099-06-01T15:10:00Z"), [], "once");
  await w.db.query("update accounts set welcomed_at = '2099-06-02T10:00:00Z', newcomer = true, status = 'active' where email = 'tomas@example.com'");
  assert.deepEqual(await due("2099-06-02T15:00:00Z"), ["daily"]);
  await w.db.query("update accounts set digest = '{}' where email = $1", [ADMIN_EMAIL]);
  assert.deepEqual(await due("2099-06-08T15:00:00Z"), []);
  // An admin with no account hears of everything, and one with an account chooses.
  await w.db.query("update accounts set mail_off = '{admin_report}' where email = $1", [ADMIN_EMAIL]);
  assert.deepEqual((await w.one("select sbs_admins_wanting($1, 'admin_report') a", [[ADMIN_EMAIL, "other@example.com"]])).a, ["other@example.com"]);
});

test("every email says who sent it and how to stop, and stopping needs no account", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { letter } = await import("../functions/_mail.js");
  const kinds = [...(await import("node:fs")).readFileSync(new URL("../functions/_mail.js", import.meta.url), "utf8").matchAll(/case "(\w+)":/g)].map((m) => m[1]);
  assert.ok(kinds.length > 18);
  for (const kind of kinds) {
    const l = letter({ MAIL_ADDRESS: "PO Box 1, Brooklyn, NY 11215" }, "https://x.test", { kind, to: "a@example.com", from: "Priya Shah", sitter: "Leo", id: "rqst_1", period: "daily", joins: true }, "mail_abc");
    assert.ok(l.html.includes('href="https://x.test/unsubscribe/mail_abc"') && l.html.includes("On The Vine Media, LLC, PO Box 1, Brooklyn, NY 11215"), kind);
  }
  // Someone with no account is invited, and stops it from the email.
  w.outbox.length = 0;
  await ok(priya, "invite", { email: "stranger@example.com", name: "Sam" });
  const [m] = w.outbox;
  assert.match(m.plain, /Priya Shah asked us to send you this promotional email\./);
  assert.deepEqual(m.headers["List-Unsubscribe-Post"], ["List-Unsubscribe=One-Click"]);
  const at = new URL(m.headers["List-Unsubscribe"][0].slice(1, -1)).pathname;
  assert.ok(m.plain.includes(at));
  const anyone = w.browser();
  await anyone.get(at);
  const stopped = async (email) => (await w.one("select stopped_at is not null s from mail_addresses where email = $1", [email])).s;
  assert.equal(await stopped("stranger@example.com"), false, "opening the link stops nothing");
  assert.equal((await anyone.post("/unsubscribe/mail_0000000000000000")).status, 404);
  assert.equal((await anyone.post(at)).status, 200);
  assert.equal(await stopped("stranger@example.com"), true);
  w.outbox.length = 0;
  await ok(dana, "invite", { email: "Stranger@example.com", name: "Sam" });
  assert.deepEqual(w.outbox, []);
  await anyone.post(at, { on: true });
  assert.equal(await stopped("stranger@example.com"), false);
  // A member who stopped still hears that a booking is off, and nothing else.
  await ok(dana, "save_mail", { key: "all", on: false });
  assert.equal((await ok(dana, "mail")).stopped, true);
  const { id } = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  assert.deepEqual(w.outbox, []);
  await ok(dana, "decide_request", { id, accept: true });
  w.outbox.length = 0;
  await ok(priya, "cancel_request", { id });
  assert.deepEqual(w.outbox.map((x) => x.to), ["dana@example.com"]);
  assert.deepEqual(w.outbox[0].headers, {}, "and has no button that would not stop it");
  // Turning emails back on restores what was chosen, and turning one on gets that one alone.
  await ok(dana, "save_mail", { key: "all", on: true });
  assert.equal((await ok(dana, "mail")).stopped, false);
  await ok(dana, "save_mail", { key: "all", on: false });
  assert.deepEqual((await ok(dana, "save_mail", { key: "requests", on: false })).mail_off, ["requests"]);
  assert.equal((await ok(dana, "mail")).stopped, true, "one more off leaves it stopped");
  const one = await ok(dana, "save_mail", { key: "messages", on: true });
  assert.deepEqual([one.mail_off.includes("messages"), one.mail_off.length, one.digest, (await ok(dana, "mail")).stopped], [false, 9, [], false]);
  // An address nobody wrote to for a while is dropped, and one that stopped is kept.
  await anyone.post(at);
  await w.db.query("update mail_addresses set sent_at = now() - interval '61 days'");
  await w.db.query("select sbs_daily()");
  assert.deepEqual((await w.db.query("select email from mail_addresses")).rows, [{ email: "stranger@example.com" }]);
});

test("no invitation goes out without a postal address", async () => {
  const { w, priya } = await scene();
  w.env.MAIL_ADDRESS = "";
  w.outbox.length = 0;
  assert.equal((await priya.api("invite", { email: "x@example.com", name: "X" })).status, 503);
  assert.deepEqual(w.outbox, []);
});

test("the emails about a reminder, a review, a referral, a school and a report say what they are about", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  const { letter } = await import("../functions/_mail.js");
  const base = { to: "p@example.com", from: "Priya Shah", sitter: "Leo", id: "rqst_1", day: "2027-01-09", start: "18:00", end: "21:30" };
  const html = (m) => letter({}, "https://x.test", { ...base, ...m });
  assert.equal(html({ kind: "remind" }).subject, "Reminder: Leo babysits tomorrow");
  assert.match(html({ kind: "remind", mine: true }).html, /Leo babysits for Priya Shah tomorrow, Saturday, January 9, 6-9:30 PM\.<\/p><p[^>]*><a/);
  const went = [html({ kind: "after" }), html({ kind: "after", mine: true })];
  assert.deepEqual(went.map((m) => m.subject), ["How did it go with Leo?", "How did it go with Priya Shah?"]);
  for (const m of went) assert.match(m.html, /Only their family sees what you write.*bookings\/rqst_1\?how=1/);
  assert.match(html({ kind: "referral", pronouns: "she", parent_is: "mom" }).html, /Leo's parent, Priya Shah, is asking for referrals to help establish her babysitting profile/);
  assert.match(html({ kind: "referral", parent_is: "aunt" }).html, /Leo's aunt, Priya Shah, is asking for referrals to help establish Leo's babysitting profile/);
  // What the database sends with each.
  const id = async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id;
  const [p, d] = [await id("priya"), await id("dana")];
  w.outbox.length = 0;
  await ok(priya, "add_school", { school: "Birch Hill School", city: "Queens", state: "NY", school_zip: "11427" });
  assert.ok(["/admin/parents/" + p, "Birch Hill School", "Queens, NY 11427", "google.com/maps"].every((t) => w.outbox[0].html.includes(t)), w.outbox[0].plain);
  const booked = await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 }, address: "9 Secret Street, Brooklyn, NY 11215" });
  w.outbox.length = 0;
  await ok(dana, "report", { request_id: booked.id, account_id: p, reason: "They wrote something odd" });
  await ok(priya, "report", { sitter_id: leo, reason: "Late" });
  const [about, student] = w.outbox;
  assert.equal(about.subject, "Dana Rivera reported a concern about Priya Shah");
  assert.match(about.plain, /Booking: Leo for Priya Shah: \S+\nDate: \w+day, .*\nTime: 12-3 PM\nStatus: Not answered yet\nLeo's parent: Dana Rivera/);
  assert.ok(about.html.includes("/admin/parents/" + p) && about.html.includes("/admin/parents/" + d));
  assert.doesNotMatch(about.html, /Secret|odd/, "not where it is, nor what was written");
  assert.equal(student.subject, "Priya Shah reported a concern about Leo");
  assert.match(student.plain, /About: Leo.*\nLeo's parent: Dana Rivera/);
});

test("each of two parents has a name, a phone number and emails of their own", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await ok(dana, "add_partner", { name: "Sam", email: "sam@example.net" });
  const sam = w.browser();
  await sam.signIn("sam@example.net");
  await ok(sam, "partner_agree");
  const me = async (b) => (await b.get("/auth/me")).data.me;
  const dad = await me(sam);
  assert.deepEqual([dad.name, dad.phone, dad.login, dad.with], ["Sam", "", "sam@example.net", "Dana Rivera"]);
  assert.equal((await ok(sam, "update_account", { name: "Sam Rivera", phone: "718 555 0199" })).me.name, "Sam Rivera");
  assert.deepEqual([(await me(dana)).name, (await me(dana)).phone, (await me(sam)).phone], ["Dana Rivera", dad.phone === "" ? (await w.one("select phone from accounts where email = 'dana@example.com'")).phone : "", "718 555 0199"]);
  // One turns off requests, and the other still hears.
  assert.deepEqual((await ok(sam, "save_mail", { key: "requests", on: false })).mail_off, ["requests"]);
  assert.deepEqual((await me(dana)).mail_off, []);
  assert.deepEqual([(await ok(sam, "save_mail", { key: "daily", on: false })).digest, (await me(dana)).digest], [[], ["daily"]]);
  const ask = async (days) => { w.outbox.length = 0; const { id } = await ok(priya, "send_request", { sitter_id: leo, day: plus(saturday(), days), start: "12:00", end: "15:00", who: { school: 1 } }); return [id, w.outbox.map((m) => m.to)]; };
  const [id, to] = await ask(0);
  assert.deepEqual(to, ["dana@example.com"]);
  await ok(sam, "save_mail", { key: "requests", on: true });
  await ok(dana, "save_mail", { key: "requests", on: false });
  assert.deepEqual((await ask(7))[1], ["sam@example.net"]);
  // Both numbers are shared once it is accepted, and not before.
  assert.equal((await ok(priya, "request", { id })).request.second, null);
  await ok(dana, "decide_request", { id, accept: true });
  assert.deepEqual((await ok(priya, "request", { id })).request.second, { name: "Sam Rivera", phone: "718 555 0199" });
});

test("a student who babysits is one of the kids, whose name and grade are kept once", async () => {
  const { w, dana, priya, ok, no } = await scene();
  const school = (await w.one("select id from schools where name = 'Lincoln Middle School'")).id;
  const kid = { name: "Ravi", born: (new Date().getFullYear() - 13) + "-03", school_id: school, grade: 7 };
  const { kids } = await ok(priya, "save_kids", kid);
  const id = kids.find((k) => k.name === "Ravi").id;
  const page = (more = {}) => ({ kid_id: id, parent_is: "mom", rate: 10, draft: true, step: "name", ...more });
  await no(dana, "save_sitter", page(), "not_found");
  const sitter = (await ok(priya, "save_sitter", page({ first_name: "Someone", grade: 12 }))).id;
  const seen = async () => { const s = (await ok(priya, "family")).sitters.find((x) => x.id === sitter); return [s.first_name, s.grade, s.school, s.kid_id]; };
  assert.deepEqual(await seen(), ["Ravi", 7, "Lincoln Middle School", id], "never what the page says");
  await no(priya, "save_sitter", page(), "kid_taken");
  assert.equal((await ok(priya, "save_kids", { ...kid, id, name: "Ravindra", grade: 8 })).kids.find((k) => k.id === id).sitter, sitter);
  assert.deepEqual((await seen()).slice(0, 2), ["Ravindra", 8]);
  await no(priya, "save_kids", { ...kid, id, grade: 5 }, "kid_grade");
  await no(priya, "save_kids", { ...kid, id, name: "Ravi Shah" }, "last_name");
  await w.db.query("update sitters set draft = false where id = $1", [sitter]);
  await no(priya, "save_kids", { id, remove: true }, "kid_page");
  await ok(priya, "remove_sitter", { id: sitter });
  await ok(priya, "save_kids", { id, remove: true });
});

test("what the second parent does is in their name, and the primary parent can hand that over", async () => {
  const { w, dana, priya, leo, ok, no } = await scene();
  await ok(dana, "add_partner", { name: "Sam Rivera", email: "sam@example.net" });
  await ok(priya, "add_partner", { name: "Raj Shah", email: "raj@example.net" });
  const [sam, raj] = [w.browser(), w.browser()];
  await sam.signIn("sam@example.net");
  await no(dana, "make_primary", {}, "not_found");
  await ok(sam, "partner_agree");
  await raj.signIn("raj@example.net");
  await ok(raj, "partner_agree");
  await ok(raj, "update_account", { name: "Raj Shah", phone: "718 555 0198" });
  // Raj asks, and Sam answers.
  w.outbox.length = 0;
  const { id } = await ok(raj, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  assert.ok(w.outbox.length === 2 && w.outbox.every((m) => m.subject === "Raj Shah would like to hire Leo"));
  const seen = async (b) => (await ok(b, "request", { id })).request;
  assert.equal((await seen(dana)).other.name, "Raj Shah");
  assert.equal((await ok(dana, "requests")).requests.find((r) => r.id === id).other.name, "Raj Shah");
  assert.equal((await seen(priya)).other.name, "Dana Rivera", "until someone answers");
  w.outbox.length = 0;
  await ok(sam, "decide_request", { id, accept: true });
  assert.match(w.outbox[0].plain, /Sam Rivera accepted your request/);
  assert.equal((await seen(priya)).other.name, "Sam Rivera");
  const r = await seen(dana);
  assert.deepEqual([r.phone, r.second.name], ["718 555 0198", "Priya Shah"], "each number beside its own parent");
  assert.doesNotMatch(JSON.stringify([r, await seen(priya)]), /example\.(net|com)/);
  await ok(dana, "send_message", { id, body: "From Dana" });
  // What each is to Leo is theirs, and goes with them.
  await ok(sam, "save_sitter", { id: leo, parent_is: "dad", step: "name" });
  const mine = async (b) => (await ok(b, "family")).sitters.find((s) => s.id === leo).parent_is;
  const was = await mine(dana);
  assert.equal(await mine(sam), "dad");
  await no(sam, "make_primary", {}, "owner");
  assert.equal((await ok(dana, "make_primary")).me.owner, false);
  const me = async (b) => (await b.get("/auth/me")).data.me;
  assert.deepEqual([(await me(sam)).owner, (await me(dana)).owner, (await me(dana)).name, (await me(dana)).with, (await me(dana)).agreed], [true, false, "Dana Rivera", "Sam Rivera", true]);
  const page = (await ok(priya, "sitter", { id: leo })).sitter;
  assert.deepEqual([page.parent.name, page.second, page.parent_is, await mine(dana)], ["Sam Rivera", "Dana Rivera", "dad", was]);
  const talk = (await ok(priya, "talk", { id: page.parent.id })).talk;
  assert.equal(talk.messages.at(-1).signed, "Dana Rivera", "what she wrote stays hers");
  await no(dana, "delete_account", {}, "owner");
  await ok(sam, "make_primary");
  assert.equal((await me(dana)).owner, true);
  // Nothing of either is left when the account goes.
  await ok(dana, "delete_account");
  assert.equal((await w.one("select count(*)::int n from accounts where email in ('dana@example.com', 'sam@example.net')")).n, 0);
});

test("what the code review of 2026-12-29 found stays fixed", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const evan = w.browser();
  await evan.signIn("evan@example.com");
  const id = Object.fromEntries((await w.db.query("select id, split_part(email, '@', 1) as who from accounts")).rows.map((r) => [r.who, r.id]));
  // Someone with no connection asks, the parent comes to know them, and accepts without being asked about going along.
  const nina = w.browser();
  await w.db.query("insert into accounts (email, name, newcomer, welcomed_at, lat, lng, home, address) select 'nina@example.com', 'Nina New', true, now(), lat, lng, home, address from accounts where email = 'priya@example.com'");
  await nina.signIn("nina@example.com");
  const n = (await w.one("select id from accounts where email = 'nina@example.com'")).id;
  const day = saturday();
  const ask = async (d) => (await ok(nina, "send_request", { sitter_id: leo, day: d, start: "12:00", end: "15:00", who: { school: 1 }, address: "288 12th St, Brooklyn, NY 11215" })).id;
  const one = await ask(day);
  assert.equal((await ok(nina, "request", { id: one })).request.needs_ride, null, "nor how he gets home, before an answer");
  await ok(nina, "change_request", { id: one, day: plus(day, 7), start: "12:00", end: "15:00" });
  await ok(dana, "know", { id: n, on: true });
  w.outbox.length = 0;
  await ok(dana, "decide_request", { id: one, accept: true });
  assert.doesNotMatch(w.outbox[0].plain, /without a parent|come along/, "nothing is said that nobody was asked");
  assert.equal((await ok(nina, "request", { id: one })).request.stranger, false);
  // Both changes to it are listed in Admin, by whoever asked for them.
  await ok(dana, "change_request", { id: one, day, start: "12:00", end: "15:00" });
  await ok(nina, "answer_change", { id: one, accept: true });
  assert.deepEqual((await ok(evan, "admin_booking", { id: one })).booking.activity.map((x) => [x.what, x.by]), [["moved", "Dana Rivera"], ["accepted", "Dana Rivera"], ["moved", "Nina New"], ["asked", "Nina New"]]);
  // A request taken back before an answer is not a canceled booking.
  const canceled = async () => (await ok(evan, "admin_home")).totals.canceled;
  const before = await canceled();
  const two = await ask(plus(day, 14));
  w.outbox.length = 0;
  await ok(nina, "cancel_request", { id: two });
  assert.equal(await canceled(), before);
  assert.match(w.outbox[0].subject, /canceled their request for Leo/);
  // Turned away, someone new no longer finds the page or writes, however they came.
  const zoe = (await w.one("select id from sitters where first_name = 'Zoe'")).id;
  await w.db.query("insert into accounts (email, name, newcomer, welcomed_at) values ('omar@example.com', 'Omar New', true, now())");
  const omar = w.browser();
  await omar.signIn("omar@example.com");
  const o = (await w.one("select id from accounts where email = 'omar@example.com'")).id;
  await ok(omar, "message_parent", { sitter_id: zoe, body: "Hello" });
  const asked = async () => (await ok(marcus, "talk", { id: o })).talk.unconfirmed;
  assert.equal(await asked(), true);
  await ok(marcus, "confirm", { id: o, yes: false });
  assert.equal(await asked(), false);
  await no(omar, "sitter", { id: zoe }, "not_found");
  await no(omar, "message_parent", { sitter_id: zoe, body: "Hello again" }, "not_found");
  // A report keeps who it was about when the page goes, and who made it when they do.
  await ok(nina, "report", { sitter_id: zoe, reason: "Something" });
  await ok(marcus, "remove_sitter", { id: zoe });
  const report = (await ok(evan, "admin_reports")).reports.find((r) => r.reason === "Something").id;
  const shown = async () => (await ok(evan, "admin_report", { id: report })).report;
  assert.deepEqual([(await shown()).account.name, (await shown()).note, (await shown()).parties.length], ["Marcus Chen", "About Zoe, whose page was removed.", 2]);
  await ok(nina, "delete_account");
  assert.match((await shown()).note, /Reported by Nina New, nina@example\.com, who deleted their account\./);
  // A parent whose referral was removed is not asked for another.
  await ok(dana, "know", { id: id.priya, on: true });
  await w.db.query("delete from recommendations where sitter_id = $1 and author_id = $2", [leo, id.priya]);
  await ok(priya, "recommend", { sitter_id: leo, relation: "hired", note: "Fine" });
  await ok(dana, "drop_referral", { id: (await w.one("select id from recommendations where sitter_id = $1 and author_id = $2", [leo, id.priya])).id });
  assert.equal((await ok(dana, "referral_people", { id: leo })).people.some((p) => p.id === id.priya), false);
  await no(dana, "ask_referral", { id: leo, account_id: id.priya }, "not_found");
  // Restored, a suspended parent finds what was called off, as news.
  const { id: three } = await ok(priya, "send_request", { sitter_id: leo, day: plus(day, 21), start: "12:00", end: "15:00", who: { school: 1 } });
  await ok(dana, "decide_request", { id: three, accept: true });
  await ok(dana, "request", { id: three });
  await ok(evan, "admin_set_account", { id: id.dana, status: "suspended" });
  await ok(evan, "admin_set_account", { id: id.dana, status: "active" });
  w.forget();
  assert.equal((await ok(dana, "requests")).requests.find((r) => r.id === three).unread, true);
  // A second parent is found in Admin, and is signed out on leaving.
  await ok(dana, "add_partner", { name: "Rob Rivera", email: "rob@example.net" });
  const rob = w.browser();
  await rob.signIn("rob@example.net");
  await ok(rob, "partner_agree");
  assert.deepEqual((await ok(evan, "admin_find", { text: "rob" })).people.map((p) => [p.name, p.second]), [["Dana Rivera", "Rob Rivera"]]);
  await w.db.query("insert into invitations (inviter_id, email, name) values ($1, 'rob@example.net', 'Rob')", [id.priya]);
  await ok(rob, "remove_partner");
  assert.equal((await rob.get("/auth/me")).data.me, null);
});

test("what the second code review of 2026-12-29 found stays fixed", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const evan = w.browser();
  await evan.signIn("evan@example.com");
  const id = Object.fromEntries((await w.db.query("select id, split_part(email, '@', 1) as who from accounts")).rows.map((r) => [r.who, r.id]));
  const zoe = (await w.one("select id from sitters where first_name = 'Zoe'")).id;
  await w.db.query("insert into accounts (email, name, newcomer, welcomed_at) values ('omar@example.com', 'Omar New', true, now())");
  const omar = w.browser();
  await omar.signIn("omar@example.com");
  const o = (await w.one("select id from accounts where email = 'omar@example.com'")).id;
  // Turned away by a parent with no student page, he is not asked about again until he writes again.
  const asked = async (b) => (await ok(b, "talk", { id: o })).talk.unconfirmed;
  await ok(omar, "message_parent", { account_id: id.priya, body: "Hello" });
  assert.equal(await asked(priya), true);
  await ok(priya, "confirm", { id: o, yes: false });
  assert.equal(await asked(priya), false);
  // Nor does his page say he came by a link, and once he is known the family's link works.
  await ok(omar, "message_parent", { sitter_id: zoe, body: "Hello" });
  await ok(marcus, "confirm", { id: o, yes: false });
  assert.deepEqual((await ok(marcus, "member", { id: o })).member.activity.filter((x) => x.kind === "joined"), []);
  const { token } = await ok(marcus, "sitter_link", { id: zoe });
  await no(omar, "open_link", { token }, "link");
  await ok(marcus, "know", { id: o, on: true });
  await ok(omar, "open_link", { token });
  // Closing a report adds to what it says of who has left.
  await ok(priya, "report", { sitter_id: zoe, reason: "Something" });
  await ok(marcus, "remove_sitter", { id: zoe });
  const report = (await ok(evan, "admin_reports")).reports.find((r) => r.reason === "Something").id;
  await ok(evan, "admin_close_report", { id: report, note: "Wrote to both." });
  assert.equal((await ok(evan, "admin_report", { id: report })).report.note, "About Zoe, whose page was removed. Wrote to both.");
  // A referral that was removed is not asked for by email either.
  await ok(dana, "know", { id: id.priya, on: true });
  await w.db.query("delete from recommendations where sitter_id = $1 and author_id = $2", [leo, id.priya]);
  await ok(priya, "recommend", { sitter_id: leo, relation: "hired", note: "Fine" });
  await ok(dana, "drop_referral", { id: (await w.one("select id from recommendations where sitter_id = $1 and author_id = $2", [leo, id.priya])).id });
  w.outbox.length = 0;
  await no(dana, "ask_referral", { id: leo, name: "Priya", email: "priya@example.com" }, "dropped");
  assert.equal(w.outbox.length, 0);
  // What was never answered is called a request, by whoever calls it off.
  const ask = async (n) => (await ok(priya, "send_request", { sitter_id: leo, day: plus(saturday(), 7 * n), start: "12:00", end: "15:00", who: { school: 1 } })).id;
  const one = await ask(0);
  w.outbox.length = 0;
  await ok(evan, "admin_cancel_booking", { id: one });
  assert.deepEqual([...new Set(w.outbox.map((m) => m.subject))], ["Student Babysitters canceled a request for Leo"]);
  await ask(1);
  w.outbox.length = 0;
  await ok(priya, "block", { id: id.dana, on: true });
  assert.match(w.outbox.map((m) => m.subject).join(), /canceled their request for Leo/);
  await ok(priya, "block", { id: id.dana, on: false });
  await ask(2);
  w.outbox.length = 0;
  await ok(dana, "remove_sitter", { id: leo });
  assert.match(w.outbox.map((m) => m.subject).join(), /canceled your request for Leo/);
  // The summary counts what was accepted since, whatever is newer about an old booking.
  await w.db.query("update requests set status = 'accepted', decided_at = now() - interval '5 days', state_at = now() where id = $1", [one]);
  const booked = (await w.one("select sbs_digest(now() - interval '1 day') -> 'new' ->> 'booked' as n")).n;
  await w.db.query("update requests set decided_at = now() where id = $1", [one]);
  assert.equal(Number((await w.one("select sbs_digest(now() - interval '1 day') -> 'new' ->> 'booked' as n")).n), Number(booked) + 1);
  // A second parent is found by a whole name or email, before others it begins.
  await w.db.query("insert into partners (account_id, email, name, agreed_at) values ($1, 'rob@example.net', 'Rob Lee', now())", [id.dana]);
  await w.db.exec("insert into accounts (email, name, welcomed_at) select 'robert' || n || '@example.net', 'Al Robson Leeds' || n, now() from generate_series(1, 6) n");
  const found = async (text) => (await ok(evan, "admin_find", { text })).people.map((p) => p.name);
  assert.deepEqual([(await found("rob lee"))[0], await found("rob@example.net")], ["Dana Rivera", ["Dana Rivera"]]);
});

test("someone turned away stays so, whatever they are to the family before or after", async () => {
  const { w, dana, priya, marcus, leo, ok, no } = await scene();
  const zoe = (await w.one("select id from sitters where first_name = 'Zoe'")).id;
  await w.db.query("update sitters set visible_to = 'known' where id = $1", [zoe]);
  const newcomer = async (who) => {
    await w.db.query("insert into accounts (email, name, newcomer, welcomed_at) values ($1, $2, true, now())", [who.toLowerCase() + "@example.com", who + " New"]);
    const b = w.browser();
    await b.signIn(who.toLowerCase() + "@example.com");
    b.id = (await b.get("/auth/me")).data.me.id;
    return b;
  };
  const { token } = await ok(marcus, "sitter_link", { id: zoe });
  const [omar, nia] = [await newcomer("Omar"), await newcomer("Nia")];
  // He never had the link. She came by it, and Marcus wrote to her first.
  await w.db.query("insert into requests (sitter_name, from_id, to_id, status) select '', $1, id, 'chat' from accounts where email = 'marcus@example.com'", [omar.id]);
  await ok(nia, "open_link", { token });
  await ok(marcus, "message_parent", { account_id: nia.id, body: "Who are you?" });
  for (const b of [omar, nia]) {
    await ok(marcus, "confirm", { id: b.id, yes: false });
    await no(b, "sitter", { id: zoe }, "not_found");
    await no(b, "open_link", { token }, "link");
    await no(b, "message_parent", { account_id: (await marcus.get("/auth/me")).data.me.id, body: "Hello" }, "not_found");
    assert.equal((await ok(marcus, "talk", { id: b.id })).talk.open, false);
    // Known, the link works. Taken back, they are turned away as before.
    await ok(marcus, "know", { id: b.id, on: true });
    await ok(b, "sitter", { id: zoe });
    await ok(marcus, "know", { id: b.id, on: false });
    await no(b, "sitter", { id: zoe }, "not_found");
  }
  assert.deepEqual((await ok(marcus, "member", { id: omar.id })).member.activity.filter((x) => x.kind === "joined"), []);
  // Nor does a new address for the account, or a student added later, let her in.
  await w.db.query("update accounts set email = 'other@example.com' where id = $1", [nia.id]);
  assert.equal((await ok(marcus, "notices")).notices.some((x) => x.kind === "joined"), false);
  // Turning away and confirming work after another parent has said they know them.
  const ola = await newcomer("Ola");
  // Nia had come by the link, so it went with her, and Share made another.
  await no(ola, "open_link", { token }, "link");
  await ok(ola, "open_link", { token: (await ok(marcus, "sitter_link", { id: zoe })).token });
  await ok(priya, "know", { id: ola.id, on: true });
  await ok(marcus, "confirm", { id: ola.id, yes: false });
  await no(ola, "sitter", { id: zoe }, "not_found");
  await ok(marcus, "confirm", { id: ola.id, yes: true });
  assert.equal((await ok(marcus, "member", { id: ola.id })).member.known, true);
  await ok(ola, "sitter", { id: zoe });
  // A referral refused by email does not make its writer someone the parent knows.
  const p = (await priya.get("/auth/me")).data.me.id;
  await ok(dana, "know", { id: p, on: true });
  await w.db.query("delete from recommendations where sitter_id = $1 and author_id = $2", [leo, p]);
  await ok(priya, "recommend", { sitter_id: leo, relation: "hired", note: "Fine" });
  await ok(dana, "drop_referral", { id: (await w.one("select id from recommendations where sitter_id = $1 and author_id = $2", [leo, p])).id });
  await ok(dana, "know", { id: p, on: false });
  await no(dana, "ask_referral", { id: leo, name: "Priya", email: "priya@example.com" }, "dropped");
  assert.equal((await w.one("select count(*)::int n from connections c join accounts a on a.id = c.account_id where a.email = 'dana@example.com' and c.other_id = $1", [p])).n, 0);
  // Deleting an account says whether what it calls off was ever a booking.
  await ok(priya, "send_request", { sitter_id: leo, day: saturday(), start: "12:00", end: "15:00", who: { school: 1 } });
  w.outbox.length = 0;
  await ok(priya, "delete_account");
  assert.match(w.outbox.map((m) => m.subject).join(), /The request for Leo is canceled/);
});

test("the first time a family books, the sitter's parent may say whether they go along", async () => {
  const { w, dana, priya, leo, ok } = await scene();
  await w.db.query("update requests set status = 'canceled' where status = 'accepted'");
  const ask = async (n) => (await ok(priya, "send_request", { sitter_id: leo, day: plus(saturday(), 7 * n), start: "12:00", end: "15:00", who: { school: 1 } })).id;
  const [one, two, three] = [await ask(0), await ask(1), await ask(2)];
  const read = async (b, id) => { const { request: r } = await ok(b, "request", { id }); return [r.stranger, r.first, r.with_adult, r.said_along]; };
  assert.deepEqual(await read(dana, one), [false, true, false, false]);
  w.outbox.length = 0;
  await ok(dana, "decide_request", { id: one, accept: true, with_adult: true });
  assert.match(w.outbox[0].plain, /They will come along\./);
  assert.deepEqual(await read(priya, one), [false, true, true, true]);
  // The next is not the first, and a yes with no answer says nothing of who comes.
  assert.deepEqual(await read(dana, two), [false, false, false, false]);
  w.outbox.length = 0;
  await ok(dana, "decide_request", { id: two, accept: true });
  assert.doesNotMatch(w.outbox[0].plain, /come along|without a parent/);
  w.outbox.length = 0;
  await ok(dana, "decide_request", { id: three, accept: true, with_adult: false });
  assert.match(w.outbox[0].plain, /Leo will come without a parent\./);
});

// Attacks, each tried the way someone would who means harm: a member who
// wants more than they should have, a stranger, or an outsider with
// Supabase's public key. See docs/security.md. Every one of these worked,
// or was worth making sure of, on 2026-12-26.

import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { makeWorld, ADMIN_EMAIL, setSchools } from "./world.mjs";
import { retired } from "../functions/_middleware.js";
import { sameOrigin } from "../functions/_auth.js";
import { letter } from "../functions/_mail.js";

/** Who is on a Notifications page for having joined from a link, and what else is there. */
const joinedOf = (r) => r.data.notices.filter((n) => n.kind === "joined").map((n) => ({ ...n.person, sitters: n.sitter.name }));

const at = (n) => { const d = new Date(Date.now() + n * 864e5); while (d.getDay() !== 6) d.setDate(d.getDate() + 1); return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); };
async function scene(...names) {
  const w = await makeWorld();
  const out = { w, sitter: async (n) => (await w.one("select id from sitters where first_name = $1", [n])).id, id: async (n) => (await w.one("select id from accounts where email = $1", [n + "@example.com"])).id };
  for (const n of names) { out[n] = w.browser(); assert.equal((await out[n].signIn(n + "@example.com")).status, 200); }
  return out;
}

test("yes and no answers about addresses do not lead to a student's home", async () => {
  const { w, id, sitter } = await scene();
  await w.db.exec("update accounts set area_lat = null, lat = lat where lat is not null");
  const [spy, dana, leo] = [await id("tomas"), await id("dana"), await sitter("Leo")];
  const home = await w.one("select lat, lng, area_lat, area_lng from accounts where id = $1", [dana]);
  const miles = async (a, b, c, d) => (await w.one("select sbs_miles($1, $2, $3, $4) m", [a, b, c, d])).m;
  const inside = async (lat, lng) => (await w.one("select sbs_in_area(s, $2, $3, null) y from sitters s where id = $1", [leo, lat, lng])).y;
  const from = [40.69, -73.985];
  const edge = async (y, x) => { let [a, b] = [0, 0.12]; for (let i = 0; i < 14; i++) { const m = (a + b) / 2; if (await inside(from[0] + y * m, from[1] + x * m)) a = m; else b = m; } return a; };
  const lat = from[0] + ((await edge(1, 0)) - (await edge(-1, 0))) / 2;
  const lng = from[1] + ((await edge(0, 1)) - (await edge(0, -1))) / 2;
  // The best anyone can do is the point it is measured from, which is not the home.
  assert.ok(await miles(lat, lng, home.area_lat, home.area_lng) < 0.05);
  // It stays put while the address does, so asking again on another day adds nothing, and it is never sent to anyone.
  await w.db.query("update accounts set lat = lat, phone = '1' where id = $1", [dana]);
  assert.equal((await w.one("select area_lat a from accounts where id = $1", [dana])).a, home.area_lat);
  assert.doesNotMatch(JSON.stringify((await w.one("select sbs_sitter($1, $2) r", [spy, { id: leo }])).r) + JSON.stringify((await w.one("select sbs_family($1, '{}') r", [dana])).r), /area_l/);
  // How far a ride home is comes in whole miles from that same point, and only for one who needs a ride.
  const ride = async (y, x) => (await w.one("select sbs_ride(s, $2, $3) m from sitters s where id = $1", [leo, y, x])).m;
  await w.db.query("update sitters set needs_ride = false where id = $1", [leo]);
  assert.equal(await ride(40.7, -73.9), null);
  await w.db.query("update sitters set needs_ride = true where id = $1", [leo]);
  assert.equal(await ride(home.area_lat, home.area_lng), 0);
  assert.equal(await ride(home.area_lat + 3 / 69.1, home.area_lng), 3);
  assert.equal(await ride(null, null), null);
  // How far away he is comes the same way for every sitter.
  const away = async (who, y, x) => (await w.one("select sbs_away(s, $2, $3, $4) m from sitters s where id = $1", [leo, who, y, x])).m;
  assert.deepEqual([await away(spy, home.area_lat, home.area_lng), await away(spy, home.area_lat + 2 / 69.1, home.area_lng), await away(dana, 40.7, -73.9)], [0, 2, null]);
  // Over many families the point is spread out, never past a third of a mile or so.
  await w.db.exec("insert into accounts (email, name, lat, lng) select 'x' || g || '@example.com', 'X', 40.7, -73.9 from generate_series(1, 400) g");
  const s = await w.one("select max(sbs_miles(lat, lng, area_lat, area_lng)) far, avg(sbs_miles(lat, lng, area_lat, area_lng)) mid, count(distinct area_lat) n from accounts where email like 'x%'");
  assert.ok(s.far < 0.36 && s.mid > 0.18 && s.n > 390, JSON.stringify(s));
});

test("nobody can list the students, or go on looking all day", async () => {
  const { w, tomas, sitter, id } = await scene("tomas");
  // Off in Buffalo with no home saved, an empty search finds only families he has something to do with.
  await w.db.query("update accounts set lat = null, address = '' where id = $1", [await id("tomas")]);
  await w.db.query("delete from invitations where account_id = $1", [await id("tomas")]);
  assert.deepEqual((await tomas.api("sitters", {})).data.sitters, []);
  assert.deepEqual((await tomas.api("sitters", { where: "" })).data.sitters, []);
  const leo = await sitter("Leo");
  await w.db.query("update accounts set looks = 199, looks_day = current_date where id = $1", [await id("tomas")]);
  w.outbox.length = 0;
  assert.equal((await tomas.api("sitter", { id: leo })).status, 200);
  assert.deepEqual(w.outbox.map((m) => m.to), [ADMIN_EMAIL], "and Evan hears of it");
  assert.ok(w.outbox[0].html.includes("/admin/parents/" + (await id("tomas")) + '"'), "with a link to him");
  for (const [action, body] of [["sitter", { id: leo }], ["sitters", { where: "11215" }], ["member", { id: await id("dana") }]]) assert.equal((await tomas.api(action, body)).status, 429, action);
});

test("a sign-in code cannot be guessed, and sign-in emails cannot be piled on", async () => {
  const { w } = await scene();
  const spy = w.browser();
  await spy.post("/auth/start", { email: "dana@example.com" });
  const code = w.otps.get("dana@example.com");
  const wrong = [];
  for (let i = 0; i < 14; i++) wrong.push((await spy.post("/auth/verify", { email: "Dana@example.com ", code: String(10000000 + i) })).status);
  assert.deepEqual([wrong.filter((s) => s === 401).length, wrong.at(-1)], [10, 429]);
  assert.equal((await spy.post("/auth/verify", { email: "dana@example.com", code: code.code })).status, 429, "not even the right one");
  // Dana is not locked out: the link in her email still works.
  const dana = w.browser();
  assert.equal((await dana.post("/auth/verify", { token_hash: code.hash })).status, 200);
  for (let i = 0; i < 20; i++) await spy.post("/auth/start", { email: "priya@example.com" });
  assert.equal(w.outbox.filter((m) => m.to === "priya@example.com").length, 5);
});

test("neither the answer nor its timing says who is a member", async () => {
  const { w } = await scene();
  const { onRequest } = await import("../functions/auth/[[route]].js");
  const real = globalThis.fetch;
  for (const email of ["dana@example.com", "stranger@example.com"]) {
    // Everything but the first question to the database hangs. The answer has to come anyway.
    let asked = 0;
    globalThis.fetch = async () => (++asked === 1 ? new Response(email.startsWith("dana") ? "true" : "false") : new Promise(() => {}));
    const later = [];
    const r = await Promise.race([onRequest({ request: new Request("https://x.test/auth/start", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ email }) }), env: w.env, params: { route: ["start"] }, waitUntil: (p) => later.push(p) }), new Promise((ok) => setTimeout(() => ok("waited"), 500))]);
    globalThis.fetch = real;
    assert.deepEqual([r.status, await r.json()], [200, { ok: true }], email);
  }
});

test("a school cannot be claimed to see its students, one after another", async () => {
  const { w, tomas, id } = await scene("tomas");
  await w.db.exec("insert into schools (name, city, state, zip, lat, lng) select 'School ' || g, 'Brooklyn', 'NY', '11215', 40.66, -73.98 from generate_series(1, 12) g");
  const all = (await w.db.query("select id from schools where name like 'School %' order by name")).rows.map((x) => x.id);
  const claim = async (ids) => (await setSchools(tomas, ids)).data;
  assert.ok((await claim(all.slice(0, 2))).ok);
  assert.ok((await claim(all.slice(2, 3))).ok);
  assert.equal((await claim(all.slice(3, 4))).reason, "schools", "the fourth new one in a month");
  assert.ok((await claim(all.slice(2, 3))).ok, "but the one he has stays");
  assert.equal((await w.one("select count(*)::int n from account_schools where account_id = $1", [await id("tomas")])).n, 1);
});

test("inviting a parent does not open the page she keeps for parents she knows", async () => {
  const { w, tomas, id } = await scene("tomas");
  await tomas.api("invite", { email: "vic@example.com", name: "Vic" });
  const vic = w.browser();
  await vic.signIn("vic@example.com");
  await vic.api("update_account", { name: "Vic Tim" });
  const kid = (await vic.api("save_sitter", { first_name: "Kid", grade: 7, rate: 10, visible_to: "known" })).data.id;
  const sees = async () => (await tomas.api("sitter", { id: kid })).status;
  assert.equal(await sees(), 404);
  // Nor does anything else he can do alone.
  await tomas.api("know", { id: await id("vic"), on: true });
  await tomas.api("invite", { email: "vic@example.com", name: "Vic" });
  assert.equal(await sees(), 404);
  assert.equal((await vic.api("member", { id: await id("tomas") })).data.member.known, false);
  await vic.api("know", { id: await id("tomas"), on: true });
  assert.equal(await sees(), 200, "only she lets him in");
  await vic.api("know", { id: await id("tomas"), on: false });
  assert.equal(await sees(), 404);
});

test("a parent takes unkind words off their student's page for good, and nobody else can", async () => {
  const { w, dana, tomas, hannah, sitter } = await scene("dana", "tomas", "hannah");
  const leo = await sitter("Leo");
  await dana.api("know", { id: (await tomas.get("/auth/me")).data.me.id, on: true });
  const post = () => tomas.api("recommend", { sitter_id: leo, relation: "other", note: "Unkind" });
  await post();
  const rec = (await w.one("select id from recommendations where note = 'Unkind'")).id;
  assert.equal((await hannah.api("drop_referral", { id: rec })).status, 404);
  const dropped = async () => (await hannah.api("sitter", { id: leo })).data.sitter.dropped;
  assert.equal(await dropped(), 0);
  assert.equal((await dana.api("drop_referral", { id: rec })).status, 200);
  assert.equal(await dropped(), 1, "his page says that one was, not whose");
  assert.equal((await tomas.api("sitter", { id: leo })).data.sitter.may_refer, false, "nor is he offered to");
  assert.equal((await post()).status, 404);
  assert.equal((await w.one("select count(*)::int n from recommendations where note = 'Unkind'")).n, 0);
});

test("a student's page holds no way to reach them and no last name", async () => {
  const { dana, priya, sitter } = await scene("dana", "priya");
  const leo = await sitter("Leo");
  const save = async (more) => (await dana.api("save_sitter", { id: leo, ...more })).data.reason;
  for (const about of ["Text 718 555 0199", "(718)555-0199", "+1 718.555.0199", "leo@kid.test", "see leo.example.com", "www.leo.test", "https://x.test"]) assert.equal(await save({ about }), "reach", about);
  assert.equal(await save({ skills: "insta.com/leo" }), "reach");
  assert.equal(await save({ training_other: [{ name: "Call 7185550199" }] }), "reach");
  assert.equal(await save({ first_name: "Leo Rivera" }), "last_name");
  for (const more of [{ about: "He is 15, in Troop 471, and has sat since 2024. Free 3:30 to 6. Loves St. Ann's." }, { first_name: "Leo James" }]) assert.equal(await save(more), undefined, JSON.stringify(more));
  assert.equal((await priya.api("recommend", { sitter_id: leo, relation: "hired", note: "Call me at 347 555 0117" })).data.reason, "reach");
});

test("a last name and the schools not shared stay back until two families have to do with each other", async () => {
  const { w, dana, hannah, sitter, id } = await scene("dana", "hannah");
  // Two families with one school in common, and nothing between them.
  const [a, b] = [await id("hannah"), await id("dana")];
  for (const q of ["delete from connections where $1 in (account_id, other_id) and $2 in (account_id, other_id)", "delete from requests where $1 in (from_id, to_id) and $2 in (from_id, to_id)",
    "delete from invitations where $1 in (inviter_id, account_id) and $2 in (inviter_id, account_id)"]) await w.db.query(q, [a, b]);
  await w.db.query("delete from referral_asks where account_id = $1", [a]);
  await w.db.query("delete from account_schools where account_id in ($1, $2)", [a, b]);
  await w.db.query("insert into account_schools (account_id, school_id) select $1, id from schools where name in ('Maple Street School')", [a]);
  await w.db.query("insert into account_schools (account_id, school_id) select $1, id from schools where name in ('Maple Street School', 'Lincoln Middle School')", [b]);
  await w.db.query("update sitters set visible_to = 'everyone' where account_id = $1", [b]);
  // Nor anyone they both know.
  await w.db.exec("delete from connections; delete from invitations; delete from requests");
  const leo = await sitter("Leo");
  const seen = async () => { const s = (await hannah.api("sitter", { id: leo })).data.sitter; const m = (await hannah.api("member", { id: b })).data.member; return [s.parent && s.parent.name, s.limited, m.name, m.schools.length]; };
  const every = async () => JSON.stringify([await hannah.api("sitter", { id: leo }), await hannah.api("sitters", {}), await hannah.api("member", { id: b }), await hannah.api("requests"), await hannah.api("people")]);
  assert.deepEqual(await seen(), [undefined, true, "Dana R.", 1]);
  // Saying she knows her opens nothing.
  await hannah.api("know", { id: b, on: true });
  assert.deepEqual(await seen(), [undefined, true, "Dana R.", 1]);
  assert.doesNotMatch(await every(), /Rivera/);
  // She has the link to Leo's page from someone else.
  await w.db.query("insert into link_visits (sitter_id, email, account_id) values ($1, 'hannah@example.com', $2)", [leo, a]);
  // Asking gives her name, and Dana's stays back, in a refusal and its email too.
  const day = at(14);
  const ask = async (start, end) => { const r = await hannah.api("send_request", { sitter_id: leo, day, start, end, who: { school: 1 } }); assert.equal(r.status, 200, JSON.stringify(r.data)); return r.data.id; };
  let r = await ask("12:00", "14:00");
  assert.equal((await dana.api("request", { id: r })).data.request.other.name, "Hannah Goldberg");
  w.outbox.length = 0;
  await dana.api("send_message", { id: r, body: "Let me check" });
  await dana.api("decide_request", { id: r, accept: false });
  assert.ok(w.outbox.length);
  assert.doesNotMatch(JSON.stringify(w.outbox) + JSON.stringify(await hannah.api("request", { id: r })) + await every(), /Rivera/);
  r = await ask("12:00", "14:00");
  await dana.api("decide_request", { id: r, accept: true });
  assert.deepEqual(await seen(), ["Dana Rivera", undefined, "Dana Rivera", 2]);
  assert.deepEqual((await w.db.query("select sbs_short(x) s from unnest(array['Marcus Chen', ' Mary  Jo Smith ', 'Cher', '', 'Ana de la Cruz']) x")).rows.map((x) => x.s), ["Marcus C.", "Mary S.", "Cher", "", "Ana C."]);
});

test("a second parent is not taken in by someone else's invitation", async () => {
  const { w, dana, tomas, id } = await scene("dana", "tomas");
  await tomas.api("add_partner", { name: "Zed", email: "zed@example.com" });
  await dana.api("invite", { email: "zed@example.com", name: "Zed" });
  const zed = w.browser();
  await zed.signIn("zed@example.com");
  let me = (await zed.get("/auth/me")).data.me;
  assert.deepEqual([me.id, me.agreed], [await id("tomas"), false], "she is asked first");
  await zed.api("remove_partner");
  me = (await zed.get("/auth/me")).data.me;
  assert.deepEqual([me.owner, me.id === await id("tomas"), me.email], [true, false, "zed@example.com"]);
});

test("no name can put a link in an email the site sends", () => {
  const env = { SUPERADMIN_EMAILS: "a@example.com" };
  for (const from of ["Win http://evil.test/x", "evil.com", "Go www.evil.test now", "Login: evil.co/x", "A\u202e\nBcc: x@y.test", "<a href=//evil.test>x</a>", "Claim at evil.<com/win", "htt<ps://evil.<com/x", "evil.@com", "evil\u3002com", "evil.\u00adcom"]) {
    for (const kind of ["invite", "request", "message", "joined", "partner", "accepted", "looks", "referral", "remind", "after", "report", "school"]) {
      const l = letter(env, "https://site.test", { kind, to: "p@example.com", from, sitter: from, id: "rqst_1", name: from, school: from, city: from, state: "NY", zip: "11215", about: { id: "acct_1", name: from }, student: { id: "sitr_1", name: from, parent: { id: "acct_1", name: from } },
        booking: { sitter: from, hirer: { name: from }, parent: { name: from }, day: "2027-01-09", start: "18:00", end: "21:00", status: "accepted" } });
      assert.doesNotMatch(l.subject + l.html.replaceAll("https://site.test", "").replace("https://www.google.com/maps/", ""), /evil\.\w|http:|www\.|@y|\n|\u202e|<a href=\/\//, kind + ": " + from);
    }
  }
  assert.match(letter(env, "https://site.test", { kind: "invite", to: "p@example.com", from: "J.R. O'Neil-St. John Jr." }).subject, /^J\.R\. O'Neil-St\. John Jr\. invited/);
});

test("Supabase's public key opens nothing, whatever a migration forgets", async () => {
  const w = await makeWorld();
  const rows = async (q) => (await w.db.query(q)).rows;
  assert.deepEqual(await rows("select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where nspname = 'public' and relkind = 'r' and not relrowsecurity"), []);
  assert.deepEqual(await rows("select polname from pg_policy"), [], "no rule lets anyone in");
  assert.deepEqual(await rows("select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))"), []);
  assert.deepEqual(await rows("select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where nspname = 'public' and relkind in ('r', 'v', 'm') and (has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate') or has_table_privilege('authenticated', c.oid, 'select, insert, update, delete, truncate'))"), []);
  assert.deepEqual(await rows("select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and prosecdef and not coalesce(array_to_string(proconfig, ',') like '%search_path=public, pg_temp%', false)"), [], "each one that runs as the owner fixes where it looks");
});

test("every action refuses a stranger, and one member cannot act on another's things", async () => {
  const { w, dana, tomas, sitter, id } = await scene("dana", "tomas");
  const source = readFileSync(new URL("../functions/api/[[route]].js", import.meta.url), "utf8");
  const listed = (name) => [...source.match(new RegExp("const " + name + " = [\\s\\S]*?\\n\\}\\)\\);"))[0].matchAll(/^ {2}(\w+): "/gm)].map((m) => m[1]);
  const [actions, admin] = [listed("ACTIONS"), listed("ADMIN")];
  const danaId = await id("dana");
  assert.ok(actions.length > 40 && admin.length > 7);
  const nobody = w.browser();
  for (const a of actions.concat(admin)) assert.equal((await nobody.api(a)).status, 401, a);
  for (const a of admin) assert.equal((await tomas.api(a, { id: await id("dana"), status: "suspended", hidden: true })).status, 404, a);
  // Dana's sitter, and a sit between Dana and Priya, in Tomas's hands.
  const leo = await sitter("Leo");
  const sit = (await w.one("select id from requests where from_id = $1 and to_id = $2 and status = 'accepted' and day > current_date", [await id("priya"), await id("dana")])).id;
  const before = JSON.stringify([(await dana.api("family")).data, (await w.db.query("select * from requests where id = $1", [sit])).rows, (await w.one("select email, status, name from accounts where id = $1", [await id("dana")]))]);
  for (const a of actions.filter((x) => !["block", "know", "delete_account", "update_account", "sitters", "suggest", "schools", "requests", "talks", "house", "save_house", "save_kids", "save_school", "may_know", "notices", "find_parent", "mail", "save_mail", "people", "family", "sits", "sitter", "member", "save", "recommend", "message_parent", "report", "invite", "add_school", "add_partner"].includes(x))) {
    for (const target of [leo, sit, danaId]) {
      const r = await tomas.api(a, { id: target, sitter_id: a === "send_request" ? "sitr_0000000000000000" : target, accept: true, yes: true, body: "x", day: at(40), start: "12:00", end: "14:00", hours: {}, mode: "off", hire_again: "true", first_name: "X", grade: 9, rate: 1, _by: "dana@example.com" });
      assert.ok(r.status >= 400 || ["unrecommend", "decline_ask"].includes(a), a + " on " + target.slice(0, 4) + " answered " + r.status);
    }
  }
  const after = JSON.stringify([(await dana.api("family")).data, (await w.db.query("select * from requests where id = $1", [sit])).rows, (await w.one("select email, status, name from accounts where id = $1", [await id("dana")]))]);
  assert.equal(after, before);
  // What a stranger to a request is told of it is what they are told of one that does not exist.
  assert.deepEqual((await tomas.api("request", { id: sit })).data, (await tomas.api("request", { id: "rqst_0000000000000000" })).data);
});

test("nothing another member is sent carries an email, an address, a distance or a phone number before its time", async () => {
  const { w, dana, tomas, sitter, id } = await scene("dana", "tomas");
  await w.db.exec("update accounts set address = '1 Secret Way', phone = '555 000 1111', sit_info = '{\"health\": \"Secret peanut\"}' where email <> 'tomas@example.com'");
  const leo = await sitter("Leo");
  const seen = [];
  for (const [a, b] of [["sitters", { where: "11215" }], ["sitters", {}], ["sitter", { id: leo }], ["member", { id: await id("dana") }], ["requests", {}], ["people", {}], ["sits", {}]]) seen.push(JSON.stringify((await tomas.api(a, b)).data));
  const q = (await tomas.api("send_request", { sitter_id: leo, day: at(40), start: "12:00", end: "14:00", who: { school: 1 }, address: "Tomas's place" })).data.id;
  seen.push(JSON.stringify((await tomas.api("request", { id: q })).data));
  assert.doesNotMatch(seen.join(), /Secret|555 000|dana@|priya@|travel_miles|"zips"|visible_to/);
  assert.doesNotMatch(JSON.stringify((await dana.api("request", { id: q })).data), /Tomas's place/, "nor the sitter's parent, before accepting");
});

test("a request from another site or an old deployment is turned away", async () => {
  const ask = (h) => sameOrigin(new Request("https://student-babysitters.pages.dev/api/family", { method: "POST", headers: h }));
  assert.deepEqual([ask({ "Sec-Fetch-Site": "same-origin", Origin: "https://student-babysitters.pages.dev" }), ask({ "Sec-Fetch-Site": "cross-site" }), ask({ "Sec-Fetch-Site": "same-site" }), ask({ Origin: "https://evil.test" }), ask({ Origin: "null" })], [true, false, false, false, false]);
  for (const [url, gone] of [["https://a1b2c3d4.student-babysitters.pages.dev/api/family", true], ["https://a1b2c3d4.student-babysitters.pages.dev/auth/me", true], ["https://a1b2c3d4.student-babysitters.pages.dev//api/family", true], ["https://a1b2c3d4.student-babysitters.pages.dev/%61pi/family", true], ["https://student-babysitters.pages.dev/api/family", false], ["https://studentbabysitters.com/auth/me", false], ["https://a1b2c3d4.student-babysitters.pages.dev/", false]]) assert.equal(retired(url), gone, url);
});

test("what is kept of a sign-in or a search does not last, and no key is in the repo", async () => {
  const w = await makeWorld();
  await w.db.exec("insert into audit_log (actor_id, action, created_at) values ('x', 'sign_in', now() - interval '91 days'), ('x', 'admin_approve', now() - interval '400 days'); insert into join_requests (email, approved_at) values ('gone@example.com', now() - interval '31 days')");
  await w.db.exec("select sbs_daily()");
  assert.deepEqual((await w.db.query("select action from audit_log where actor_id = 'x'")).rows.map((r) => r.action), ["admin_approve"], "what the admin did stays");
  assert.equal((await w.one("select count(*)::int n from join_requests")).n, 0);
  const walk = (dir) => readdirSync(new URL("../" + dir, import.meta.url), { withFileTypes: true }).flatMap((f) => (f.isDirectory() ? walk(dir + "/" + f.name) : [dir + "/" + f.name]));
  for (const f of ["public", "functions", "scripts", "supabase", "docs", "tests"].flatMap(walk).filter((x) => /\.(m?js|html|sql|toml|md|json)$/.test(x) && !x.includes("vendor") && !x.endsWith("attack.test.mjs"))) {
    assert.doesNotMatch(readFileSync(new URL("../" + f, import.meta.url), "utf8"), /sb_secret_[A-Za-z0-9]{8}|sbp_[a-f0-9]{20}|eyJhbGciOi[A-Za-z0-9_-]{20}|-----BEGIN [A-Z ]*PRIVATE/, f);
  }
});

test("a block closes house info and the phone number, even just after a sit", async () => {
  const { w, dana, hannah, sitter, id } = await scene("dana", "hannah");
  const leo = await sitter("Leo");
  const { id: r } = (await hannah.api("send_request", { sitter_id: leo, day: at(14), start: "12:00", end: "14:00", who: { school: 1 }, address: "1 Elm St" })).data;
  await dana.api("decide_request", { id: r, accept: true });
  await w.db.query("update accounts set phone = '555 0100' where email = 'hannah@example.com'");
  await w.db.query("update requests set day = x::date, start_time = '00:00', end_time = x::time from (select date_trunc('minute', now() at time zone 'America/New_York' - interval '1 hour') x) t where id = $1", [r]);
  const seen = async () => { const q = (await dana.api("request", { id: r })).data.request; return [q.sit && q.sit.house.wifi_password, q.phone]; };
  await hannah.api("save_house", { wifi_password: "pancakes" });
  assert.deepEqual(await seen(), ["pancakes", "555 0100"]);
  await hannah.api("block", { id: await id("dana"), on: true });
  assert.deepEqual(await seen(), [null, ""]);
});

test("the order of a list says nothing about a name held back", async () => {
  const { w, dana, id } = await scene("dana");
  const [a, b] = [await id("tomas"), await id("hannah")];
  await w.db.query("delete from connections; ").catch(() => {});
  for (const other of [a, b]) await w.db.query("insert into blocks (account_id, other_id) values ($1, $2) on conflict do nothing", [await id("dana"), other]);
  const order = async (one, two) => {
    await w.db.query("update accounts set name = $2 where id = $1", [a, one]);
    await w.db.query("update accounts set name = $2 where id = $1", [b, two]);
    return (await dana.get("/auth/me")).data.me.blocked.map((x) => x.id);
  };
  await w.db.query("delete from requests; ").catch(() => {});
  assert.deepEqual(await order("Zoe Rabbit", "Zoe Rzz"), await order("Zoe Rzz", "Zoe Rabbit"));
});

test("typing someone's address on a link of one's own shows nothing of them", async () => {
  const { w, dana, sitter } = await scene("dana");
  const v = w.browser();
  await w.db.exec("insert into join_requests (email, approved_at) values ('vic@example.com', now())");
  await v.post("/auth/start", { email: "vic@example.com" });
  await v.post("/auth/verify", { email: "vic@example.com", code: w.otps.get("vic@example.com").code });
  await v.api("update_account", { name: "Victoria Secretname" });
  const { token } = (await dana.api("sitter_link", { id: await sitter("Leo") })).data;
  const before = joinedOf(await dana.api("notices")).length;
  await w.browser().post("/auth/start", { email: "vic@example.com", link: token });
  await v.get("/auth/me");
  assert.equal(joinedOf(await dana.api("notices")).length, before);
});

test("a second parent's address opens nothing until they say it is them", async () => {
  const { w, dana } = await scene("dana");
  await dana.api("save_house", { wifi_password: "pancakes" });
  await dana.api("add_partner", { name: "Sam", email: "sam@example.net" });
  const sam = w.browser();
  await sam.signIn("sam@example.net");
  assert.equal((await sam.api("house")).status, 403);
  assert.equal((await sam.api("partner_agree")).status, 200);
  assert.equal((await sam.api("house")).data.house.wifi_password, "pancakes");
});

test("what the security review of 2026-12-29 found stays shut", async () => {
  const { w, dana, priya, tomas, id, sitter } = await scene("dana", "priya", "tomas");
  const at7 = at(14);
  // Someone added as a second parent, by a wrong address, learns whose family it is and nothing else.
  await dana.api("add_partner", { name: "Sam Rivera", email: "wrong@example.net" });
  const wrong = w.browser();
  await wrong.signIn("wrong@example.net");
  const seen = (await wrong.get("/auth/me")).data.me;
  assert.deepEqual([seen.agreed, seen.with, seen.called], [false, "Dana Rivera", "Sam Rivera"]);
  assert.deepEqual(["address", "home", "kids", "schools", "phone", "unread"].filter((k) => k in seen), []);
  assert.doesNotMatch(JSON.stringify(seen), /dana@|Brooklyn|School/);
  // Nor by saying that it is not her family.
  assert.deepEqual(Object.keys((await wrong.api("remove_partner")).data), ["ok"]);
  // A search does not tell when a student who is held back is free.
  await w.db.exec("delete from connections; delete from invitations; delete from requests; delete from link_visits; delete from referral_asks; update accounts set newcomer = false");
  const leo = await sitter("Leo");
  const finds = async (start, end) => (await tomas.api("sitters", { where: "11215", day: at7, start, end, kids: 1 })).data.sitters.find((s) => s.id === leo);
  assert.equal((await finds("12:00", "13:00")).limited, true);
  assert.ok(await finds("06:00", "07:00"), "nor when he is not");
  assert.equal(await finds("06:00", "17:00"), undefined, "his longest booking is on the short page");
  // Nobody is called what the site is.
  for (const name of ["Student Babysitters", "student-babysitters", "S t u d e n t Babysitters Team", "Stud\u0435nt B\u0430bysitters", "St\u00fcdent Babysitters", "5tudent 8abysitters".replace("8", "b"), "Student Babysitter", "Student Babysitting", "Admin", "The Admins", "The Support Team", "Security Team"]) assert.equal((await tomas.api("update_account", { name })).data.reason, "site_name", name);
  assert.equal((await dana.api("add_partner", { name: "Student Babysitters", email: "x@example.net" })).data.reason, "site_name");
  assert.equal((await tomas.api("update_account", { name: "Tomas Admington" })).status, 200);
  await priya.api("invite", { email: "fake@example.net", name: "Student Babysitters" });
  const fake = w.browser();
  await fake.signIn("fake@example.net");
  assert.equal((await fake.get("/auth/me")).data.me.name, "", "nor by an invitation");
  // A link goes with whoever is turned away or blocked, so deleting the account and coming back by it does not work.
  const { token } = (await dana.api("sitter_link", { id: leo })).data;
  await tomas.api("open_link", { token });
  assert.equal((await dana.api("block", { id: await id("tomas"), on: true })).data.new_link, true);
  assert.equal((await priya.api("open_link", { token })).data.reason, "link");
  const next = (await dana.api("sitter_link", { id: leo })).data.token;
  assert.notEqual(next, token);
  assert.equal((await priya.api("open_link", { token: next })).status, 200);
  // Turned away again, he takes no link he never had.
  await dana.api("block", { id: await id("tomas"), on: false });
  assert.equal((await dana.api("block", { id: await id("tomas"), on: true })).data.new_link, false);
  assert.equal((await dana.api("sitter_link", { id: leo })).data.token, next);
  // Whoever is blocked is not told that an address is a member's.
  const asks = async (email) => { const r = (await tomas.api("invite", { email, name: "Someone" })).data; return [Object.keys(r).sort(), r.member]; };
  assert.deepEqual(await asks("dana@example.com"), await asks("nobody@example.com"));
  // Nor can anyone ask after one address after another by adding a second parent.
  let said;
  for (let i = 0; i < 7; i++) said = (await tomas.api("add_partner", { name: "X", email: "dana@example.com" })).data.reason;
  assert.equal(said, "slow_down");
  // Typing the name of a school that is here counts as taking it from the list.
  const at5 = async () => (await w.one("select count(*)::int n from audit_log where action = 'claim_school'")).n;
  const before = await at5();
  const oak = await w.one("insert into schools (kind, name, city, state, zip) values ('school', 'Oak Lane School', 'Queens', 'NY', '11427') returning id");
  await w.db.query("update schools set created_at = now() - interval '1 day' where id = $1", [oak.id]);
  await w.db.query("delete from account_schools where account_id = $1", [await id("priya")]);
  await w.db.query("update accounts set created_at = now() - interval '9 days' where id = $1", [await id("priya")]);
  assert.equal((await priya.api("add_school", { school: "Oak Lane School", what: "school", city: "Queens", state: "NY", school_zip: "11427" })).status, 200);
  assert.equal(await at5(), before + 1);
  // A request says its town, though the page left the address out.
  await dana.api("know", { id: await id("priya"), on: true });
  const { id: asked } = (await priya.api("send_request", { sitter_id: leo, day: at7, start: "12:00", end: "15:00", who: { school: 1 }, address: "" })).data;
  assert.match((await dana.api("request", { id: asked })).data.request.area, /NY/);
});

test("a second parent who was removed is out at once, whichever copy of the site they reach", async () => {
  const { w, dana, id } = await scene("dana");
  await dana.api("add_partner", { name: "Sam Rivera", email: "sam@example.net" });
  const sam = w.browser();
  await sam.signIn("sam@example.net");
  await sam.api("partner_agree");
  assert.equal((await sam.api("house")).status, 200);
  // As another copy would have it: this one is not told.
  await w.db.query("delete from partners where account_id = $1", [await id("dana")]);
  assert.notEqual((await sam.api("house")).status, 200);
});

test("what the security review of 2027-01-01 found stays shut", async () => {
  const w = await makeWorld();
  const [dana, hannah, marcus] = [w.browser(), w.browser(), w.browser()];
  for (const [b, name] of [[dana, "dana"], [hannah, "hannah"], [marcus, "marcus"]]) await b.signIn(name + "@example.com");
  const sit = async (to, status, days) => (await w.one("insert into requests (id, from_id, to_id, sitter_id, sitter_name, day, start_time, end_time, status) select sbs_id('rqst'), f.id, t.id, s.id, s.first_name, sbs_today() + $3::int, '05:00', '06:00', $2 from accounts f, accounts t join sitters s on s.account_id = t.id where f.email = 'hannah@example.com' and t.email = $1 limit 1 returning id", [to, status, days])).id;
  const past = await sit("dana@example.com", "accepted", -3);
  // A family's saved names change nothing about what is asked, so they cannot be guessed at.
  const ask = async (note) => JSON.stringify((await dana.api("refer_family", { id: past, note })).data);
  const notes = ["Zephyr had fun", "zephyr had fun", "So good with Zephyr", "Zephyr"];
  const before = [];
  for (const n of notes) before.push(await ask(n));
  await w.db.query("update accounts set kids = '[{\"id\": \"k1\", \"name\": \"Zephyr\"}]' where email = 'hannah@example.com'");
  for (const [i, n] of notes.entries()) assert.equal(await ask(n), before[i], n);
  // Someone who blocked the reader is not named to them, whoever's page or request their words are on.
  await dana.api("refer_family", { id: past, note: "Kind and on time" });
  const ahead = await sit("marcus@example.com", "sent", 9);
  const names = async () => (await marcus.api("request", { id: ahead })).data.request.referrals.list.length;
  assert.equal(await names(), 1);
  const id = async (email) => (await w.one("select id from accounts where email = $1", [email])).id;
  assert.equal((await dana.api("block", { id: await id("marcus@example.com"), on: true })).status, 200);
  assert.equal(await names(), 0);
  assert.equal((await hannah.api("member", { id: await id("hannah@example.com") })).data.member.referrals.list.length, 1, "and everyone else still reads them");
});

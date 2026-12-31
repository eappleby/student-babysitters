// The questions under Help, and what is found for the way parents ask.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { makeWorld } from "./world.mjs";

const read = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");
await import("../public/help.js");
const { all, sides, find, page } = globalThis.studentBabysittersHelp;

test("every question has an address of its own and an answer, and its links are pages", () => {
  assert.equal(new Set(all.map((x) => x.id)).size, all.length);
  const app = read("public/app.js");
  for (const x of all) {
    assert.match(x.id, /^[a-z0-9-]+$/);
    assert.ok(x.q && x.a && x.also, x.id);
    assert.ok(!/[<>\u2013\u2014]/.test(x.a) && x.a.split("\n").length > 1, x.id + " has no links or dashes in its answer");
    const steps = x.steps.join(" ");
    assert.ok(x.steps.length > 1 && !/[<>\u2013\u2014]/.test(steps), x.id);
    // A button is called what the site calls it. The last ones are a phone's own.
    for (const [, name] of steps.matchAll(/\*\*(.+?)\*\*/g)) assert.ok(app.includes(name) || ["Share", "Add to Home Screen", "Add to Home screen"].includes(name), x.id + " names " + name);
    for (const [, href] of steps.matchAll(/\]\(([^)]+)\)/g)) assert.ok(app.includes('"' + href + '"') || app.includes(href.replaceAll("/", "\\/") + "$/"), x.id + " links to " + href);
    // A guest is never sent to a page that asks them to log in, and a member never to the demo.
    assert.ok(!/href="\/(?:sitters|family|bookings|account|parents|house|kids|emails|messages)/.test(page(x.id).html), x.id);
    assert.ok(!page(x.id, () => "", false).html.includes("/demo"), x.id);
  }
});

test("a question typed in a parent's words finds its answer near the top, and one about something else finds none", () => {
  const asks = { "forgot my password": "how-do-i-log-in", "i never got the code": "i-did-not-get-the-email-with-my-code", "is it free": "what-does-student-babysitters-cost", "how much does it cost": "what-does-student-babysitters-cost", "can i pay with venmo": "how-do-i-pay-the-babysitter", "my son is in 5th grade can he babysit": "what-age-or-grade-does-a-student-have-to-be", "cancelation": "how-do-i-cancel-a-booking", "need to reschedule": "how-do-i-change-the-date-or-time-of-a-booking", "how do i chnage the time": "how-do-i-change-the-date-or-time-of-a-booking",
    "are sitters vetted": "are-babysitters-or-parents-background-checked", "is it safe": "are-babysitters-or-parents-background-checked", "can my wife log in too": "can-both-parents-use-the-account", "my school isnt listed": "how-do-i-add-or-correct-a-school", "who can see my address": "who-sees-my-home-address", "how do I list my daughter as a babysitter": "how-do-i-list-my-student", "what should my daughter charge per hour": "how-much-should-we-charge",
    "they havent responded to my request": "a-parent-has-not-answered-my-request", "how long until I get off the waiting list": "how-long-is-the-waitlist", "take down my students page for a while": "how-do-i-pause-or-remove-my-students-page", "do you have an iphone app": "is-there-an-app",
    "Hi, I love the idea! My twins are at PS 321 and we have a peanut allergy. How would I tell the sitter about that?": "how-do-i-tell-the-sitter-about-allergies-wifi-and-bedtime" };
  for (const [text, id] of Object.entries(asks)) assert.ok(find(text, 3).some((x) => x.id === id), text + ": " + find(text, 3).map((x) => x.id));
  for (const text of ["", "?", "I am a journalist writing a story", "does homeowners insurance cover this", "weather tomorrow", "asdf qwer"]) assert.deepEqual(find(text), [], text);
});

test("what a question may be about is the same on the page and in the email", () => {
  const topics = (path) => read(path).match(/const TOPICS = (\{[^}]+\})/)[1];
  assert.equal(topics("public/app.js"), topics("functions/_mail.js"));
});

test("each question is a page of its own that a search engine can read", async () => {
  const w = await makeWorld();
  const index = read("public/index.html");
  const get = async (path) => { const r = await w.handle(new Request("https://studentbabysitters.test" + path), async () => new Response(index, { headers: { "Content-Type": "text/html; charset=utf-8", ETag: "x" } })); return { status: r.status, etag: r.headers.get("ETag"), html: await r.text() }; };
  const titles = new Set();
  for (const id of ["", ...sides.map((g) => g.id), ...all.map((x) => x.id)]) {
    const { status, etag, html } = await get("/help" + (id ? "/" + id : ""));
    assert.deepEqual([status, etag], [200, null], id);
    titles.add(html.match(/<title>([^<]+)<\/title>/)[1]);
    assert.ok(html.includes('/help' + (id ? "/" + id : "") + '">') && html.includes('rel="canonical"') && !html.includes("is-loading"), id);
    assert.ok(html.includes(page(id).html) && html.match(/<h1>/g).length === 1, id);
    assert.ok(page(id).about.length > 5 && page(id).about.length < 160, id);
  }
  assert.equal(titles.size, all.length + sides.length + 1, "no two have one title");
  assert.equal((await get("/help/nothing-here")).status, 404);
  const map = await get("/sitemap.xml");
  for (const x of all) assert.ok(map.html.includes("/help/" + x.id + "</loc>"), x.id);
  // Back and Next lead to other questions, and every page to the contact page.
  for (const x of all) assert.ok(!page(x.id).html.includes('href="/help/' + x.id + '"') && /class="(?:prior|next)"/.test(page(x.id).html) && page(x.id).html.includes('href="/contact"'), x.id);
});

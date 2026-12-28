// Walks the site as the sample people on a phone and on a desktop, and on
// every page checks three things: axe finds no WCAG 2.1 A or AA problem,
// nothing was logged to the console (a refusal by the Content Security
// Policy shows up there), and every button and field is at least 48px tall.
//
//   npm run dev                      in one terminal
//   npm install --no-save playwright   once, then: npx playwright install chromium
//   npm run a11y                     add a folder name to keep screenshots
//
// Exits 1 when anything is found.

import { createRequire } from "node:module";
import { readFileSync, mkdirSync } from "node:fs";
import path from "node:path";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const axe = readFileSync(require.resolve("axe-core/axe.min.js"), "utf8");

const site = process.env.SITE || "http://localhost:8788";
const shots = process.argv[2] || "";
if (shots) mkdirSync(shots, { recursive: true });

const SIZES = { phone: { width: 390, height: 844 }, desktop: { width: 1280, height: 900 } };
const problems = [];

const browser = await chromium.launch();

for (const [size, viewport] of Object.entries(SIZES)) {
  const context = await browser.newContext({ viewport, deviceScaleFactor: shots ? 2 : 1, hasTouch: size === "phone", isMobile: size === "phone" });
  const page = await context.newPage();
  let where = "";
  page.on("console", (m) => { if (m.type() === "error" || m.type() === "warning") problems.push(size + " " + where + ": console: " + m.text()); });
  page.on("pageerror", (e) => problems.push(size + " " + where + ": error: " + e.message));

  async function check(name) {
    where = name;
    await page.waitForLoadState("networkidle");
    await page.evaluate(axe);
    const found = await page.evaluate(() => window.axe.run(document, { runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } }));
    for (const v of found.violations) {
      problems.push(size + " " + name + ": " + v.id + ": " + v.help + " (" + v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join("; ") + ")");
    }
    const small = await page.evaluate(() => [...document.querySelectorAll("button, input, select, textarea, a.btn, .nav a, .foot a, .toc a")]
      .filter((el) => el.getClientRects().length && !el.closest("[aria-hidden=true]") && el.type !== "checkbox" && el.type !== "radio")
      .filter((el) => el.getBoundingClientRect().height < 48)
      .map((el) => (el.textContent || el.name || el.tagName).trim().slice(0, 30) + " " + Math.round(el.getBoundingClientRect().height) + "px"));
    for (const s of small) problems.push(size + " " + name + ": under 48px tall: " + s);
    const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    if (wide > 0) problems.push(size + " " + name + ": the page scrolls sideways by " + wide + "px");
    if (shots) await page.screenshot({ path: path.join(shots, size + "-" + name + ".png"), fullPage: true });
  }
  const as = async (email) => { await page.goto(site + "/dev/as?email=" + encodeURIComponent(email)); await page.waitForSelector("h1"); };
  const open = async (to) => { await page.goto(site + to); await page.waitForSelector("main h1"); };

  await context.clearCookies();
  await open("/");
  await page.click(".asked summary >> nth=2");
  await check("home");
  // The demo, from the homepage's link: find a sitter, ask, and be answered. Nothing may reach the site.
  const reached = [];
  const hear = (r) => { if (/\/(api|auth)\//.test(r.url())) reached.push(r.url()); };
  page.on("request", hear);
  await page.click(".hero-card a[href='/demo']");
  await page.waitForSelector(".tile");
  await check("demo-sitters");
  // The buttons over the results only ever narrow them. A Mother's Helper is listed with the rest, and their page asks for a parent at home.
  const everyone = (await page.$$(".tile")).length;
  await page.waitForSelector(".tile >> text=June");
  await page.click(".chip >> text=Babysitter");
  if (!(await page.$(".tile >> text=Eli")) || await page.$(".tile >> text=June")) problems.push(size + ": Babysitter should list Student + Parent and no Mother's Helper");
  await page.click(".chip >> text=Mother's Helper");
  await check("demo-helpers");
  if ((await page.$$(".tile")).length >= everyone) problems.push(size + ": a button over the results did not narrow them");
  await page.click(".tile-top a >> text=June");
  await page.waitForSelector("#b-home:not(:checked)");
  await page.goBack();
  await page.click('.chip[aria-pressed="true"]');
  await page.click(".tile-top a >> text=Theo");
  await page.waitForSelector("#cal button:not([disabled])");
  await check("demo-sitter");
  await page.click("#b-day");
  await page.click("dialog .day:not([disabled]) >> nth=1");
  await page.selectOption("#b-start", { index: 2 });
  await page.selectOption("#b-end", { index: 3 });
  await page.click("#b-kids");
  await page.click("#b-who button:not([disabled]) >> nth=0");
  await page.click("#ask");
  await page.click("dialog label:has(input[name=animals][value=no])");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#ics", { timeout: 15000 });
  await check("demo-accepted");
  await page.click("#move");
  await check("demo-move");
  await page.click("dialog [data-close]");
  for (const [to, name] of [["requests", "demo-messages"], ["family", "demo-family"], ["invites", "demo-invites"], ["hired", "demo-hired"], ["account", "demo-account"]]) { await open("/demo/" + to); await check(name); }
  page.off("request", hear);
  for (const url of reached) problems.push(size + " demo: reached the site: " + url);
  await open("/no/such/page");
  await check("not-found");
  for (const doc of ["privacy", "terms"]) {
    await page.click('.foot a[href="/' + doc + '"]');
    await page.waitForSelector(".legal h1");
    await check(doc);
  }
  await open("/");
  await page.click(".nav a");
  await page.waitForSelector("#start");
  await check("login");
  await page.fill("input[name=email]", "priya@example.com");
  await page.click("#start button[type=submit]");
  await page.waitForSelector("input[name=code]");
  await check("login-code");
  // Typing part of a school's name offers the ones that match, and Down and Enter take the first.
  const school = async (box, text) => {
    await page.waitForSelector(box + " [data-unlisted]:not([hidden])");
    await page.click(box + " [name=school]");
    await page.waitForSelector(box + " [role=option]");
    if (text) { await page.fill(box + " [name=school]", text); await page.waitForTimeout(400); await page.waitForSelector(box + " [role=option]"); }
    await page.keyboard.press("ArrowDown");
    await page.keyboard.press("Enter");
    await page.waitForSelector(box + " [role=option]", { state: "hidden" });
  };
  // Someone new joins from the homepage with a school that is not listed, and waits.
  await open("/");
  await page.click(".hero-card .btn");
  await page.waitForSelector("#start input[name=role]");
  await check("join");
  const codeFor = async (email) => (await (await context.request.get(site + "/dev")).text()).split("<li>").filter((x) => x.includes(email)).map((x) => (x.match(/Code (\d+)/) || [])[1]).filter(Boolean).pop();
  const newcomer = size + "-new@example.com";
  await page.check('#start input[value="sitter"]');
  await page.fill("#start input[name=email]", newcomer);
  await page.click("#start button[type=submit]");
  await page.waitForSelector("#code input");
  await page.fill("#code input", await codeFor(newcomer));
  await page.click("#code button[type=submit]");
  await page.waitForSelector("#account");
  await check("welcome-sitter");
  await page.fill("#account input[name=name]", "Nina New");
  await page.fill("#account input[name=street]", "412 7t");
  await page.waitForSelector("#home [role=option]");
  await check("welcome-address");
  await page.click("#home [role=option]");
  if (await page.inputValue("#account input[name=city]") !== "Brooklyn" || await page.inputValue("#account input[name=zip]") !== "11215") problems.push(size + ": an address taken from the list did not fill the rest");
  await page.click("#account button[type=submit]");
  // The kids, one form at a time, and Continue keeps the one still open.
  await page.waitForSelector("#kid-school [data-unlisted]:not([hidden])");
  await check("welcome-kids");
  await page.click("#kid-school [name=school]");
  await page.waitForSelector("#kid-school [role=option]");
  await check("welcome-schools-near");
  await page.fill("#kid-school [name=school]", "Lakeside");
  await page.waitForSelector("#kid-school [role=option] >> text=Lakeside");
  await page.fill("#kid-school [name=school]", size + " Academy");
  await page.click("#kid-school [data-unlisted]");
  await page.fill(".kid-form input[name=city]", "Brooklyn");
  await page.fill(".kid-form input[name=school_zip]", "11215");
  await page.selectOption(".kid-form select[name=state]", "NY");
  const kid = async (name, year, grade) => {
    await page.fill(".kid-form input[name=name]", name);
    await page.selectOption(".kid-form [name=month]", "03");
    await page.selectOption(".kid-form [name=year]", String(year));
    await page.selectOption(".kid-form [name=grade]", grade);
  };
  await kid("Kit", 2013, "5");
  if (!(await page.isDisabled('.kid-form [value="babysits"]')) || !(await page.isVisible("#too-young"))) problems.push(size + ": a 5th grader may babysit");
  await kid("Kit", 2013, "8");
  await page.check('.kid-form [value="babysits"]');
  await check("welcome-add-school");
  await page.click(".kid-form button[type=submit]");
  await page.waitForSelector("[data-kid]");
  await check("welcome-kid-added");
  await page.click("#add-kid");
  await page.waitForSelector("#kid-school [data-unlisted]:not([hidden])");
  await kid("Bea", 2020, "1");
  await page.check('.kid-form [value="neither"]');
  await check("welcome-second-kid");
  await page.click("#next");
  await page.waitForURL("**/welcome/groups");
  await page.waitForSelector("#add-school [data-unlisted]:not([hidden])");
  await check("welcome-groups");
  await page.click('.steps [data-to="/welcome/kids"]');
  await page.waitForSelector("[data-kid] >> nth=1");
  await page.click("#next");
  await page.waitForSelector("#add-school [data-unlisted]:not([hidden])");
  await page.fill("#add-school [name=school]", size + " Soccer League");
  await page.click("#add-school [data-unlisted]");
  await page.click("#next");
  await page.waitForSelector(".wizard-body > .error >> text=Choose what it is");
  await page.check('#add-school [value="sports"]');
  await page.fill("#add-school input[name=city]", "Brooklyn");
  await page.fill("#add-school input[name=school_zip]", "11215");
  await page.selectOption("#add-school select[name=state]", "NY");
  await check("welcome-add-group");
  await page.click("#add-school [data-add-school]");
  await page.waitForSelector("[data-drop-school]");
  await check("welcome-group-added");
  await page.click("#next");
  // Then their student's own steps, in the same list, with a way back at every one.
  await page.waitForURL("**/welcome/student?kid=*");
  await page.waitForSelector("h1 >> text=About Kit");
  await check("sitter-first");
  if (await page.$(".back")) problems.push(size + ": a link leads out of signing up");
  await page.click("#step .wizard-foot [data-to]");
  await page.waitForURL("**/welcome/groups");
  await page.waitForSelector("#add-school [data-unlisted]:not([hidden])");
  await page.click("#next");
  await page.waitForSelector("h1 >> text=About Kit");
  await page.check('#step input[name=parent_is][value="mom"]');
  await page.click("#step button[type=submit]");
  await page.waitForURL("**/welcome/student/*/kind");
  await page.waitForSelector("#step input[name=level]");
  await check("sitter-first-kind");
  // Back to the kids, to have the other one babysit in Kit's place, and a page only begun goes.
  await page.click('.steps [data-to="/welcome/kids"]');
  await page.waitForSelector("[data-kid] >> nth=1");
  await page.click("[data-kid] >> nth=0");
  await page.waitForSelector(".kid-form");
  await page.check('.kid-form [value="neither"]');
  await page.click(".kid-form button[type=submit]");
  await page.waitForSelector(".kid-form", { state: "detached" });
  await page.waitForSelector('.steps [data-to^="/welcome/student"]', { state: "detached" });
  await page.click("[data-kid] >> nth=1");
  await page.waitForSelector(".kid-form");
  await page.selectOption(".kid-form [name=grade]", "6");
  await page.check('.kid-form [value="babysits"]');
  await page.click("#next");
  await page.waitForURL("**/welcome/groups");
  await page.waitForSelector("#add-school [data-unlisted]:not([hidden])");
  await page.click("#next");
  await page.waitForSelector("h1 >> text=About Bea");
  // With two, the list names both, and what the parent is to one is taken for the other.
  await page.click('.steps [data-to="/welcome/kids"]');
  await page.waitForSelector("[data-kid] >> nth=1");
  await page.click("[data-kid] >> nth=0");
  await page.check('.kid-form [value="babysits"]');
  await page.click("#next");
  await page.waitForURL("**/welcome/groups");
  await page.waitForSelector("#add-school [data-unlisted]:not([hidden])");
  await page.click("#next");
  await page.waitForSelector("#step .sub >> text=Bea is next");
  await check("sitter-first-of-two");
  await page.check('#step input[name=parent_is][value="mom"]');
  await page.click("#step button[type=submit]");
  await page.waitForSelector("#step input[name=level]");
  await page.click(".steps button >> text=Bea");
  await page.waitForSelector("h1 >> text=About Bea");
  if (!(await page.isChecked('#step input[value="mom"]'))) problems.push(size + ": a parent is asked again what they are");
  await check("sitter-second");
  await open("/sitters");
  await page.waitForSelector("main h2 >> text=Waiting for approval");
  if (await page.$(".heart, a[href='/saved'], a[href='/parents']")) problems.push(size + ": someone waiting is offered pages of other families");
  await check("waitlist");
  await open("/account");
  await page.waitForSelector("#add-partner");
  await check("account-waiting");

  // A new member goes from their profile to the people they know. Sam is new only once, so the second size skips this.
  await as("sam.patel@example.com");
  if (await page.$("#account")) {
    await check("welcome");
    await page.fill("#account input[name=name]", "Sam Patel");
    await page.check('#account input[name=role][value="family"]');
    await page.fill("#account input[name=street]", "1 Elm St");
    await page.fill("#account input[name=city]", "Brooklyn");
    await page.selectOption("#account select[name=state]", "NY");
    await page.fill("#account input[name=zip]", "11215");
    await check("welcome-family");
    await page.click("#account button[type=submit]");
    await page.waitForSelector(".kid-form");
    await page.click("#next");
    await page.waitForSelector("#add-school input");
    await page.click("#next");
    // Then they are asked which parents near them they know, by whole name.
    await page.waitForSelector("[data-know]");
    if (await page.textContent("h1") !== "Do you know any of these parents?") problems.push(size + ": a new member is not asked who they know");
    await check("welcome-may-know");
    await page.click("[data-know] >> nth=0");
    await page.waitForSelector('[data-know][aria-pressed="true"]');
    // Taken back, so nobody's page changes for the second size.
    await page.click("[data-know] >> nth=0");
    await page.waitForSelector('[data-know][aria-pressed="true"]', { state: "detached" });
    await page.click(".head a.btn.primary");
    await page.waitForSelector(".tile");
  }

  await as("priya@example.com");
  await page.waitForSelector(".tile");
  await check("search");
  // On a phone the search bar is one line until it is tapped.
  const part = async (key) => {
    if (await page.isVisible("#bar-sum") && (await page.getAttribute("#bar-sum", "aria-expanded")) === "false") await page.click("#bar-sum");
    await page.click('[data-seg="' + key + '"]');
    await page.waitForSelector("#pop-" + key + ":not([hidden])");
  };
  // A Saturday evening a few weeks out, for two kids, at home.
  const sat = new Date(Date.now() + 21 * 864e5);
  sat.setDate(sat.getDate() + ((6 - sat.getDay() + 7) % 7));
  const day = sat.getFullYear() + "-" + String(sat.getMonth() + 1).padStart(2, "0") + "-" + String(sat.getDate()).padStart(2, "0");
  const turnTo = async (box) => { while (!(await page.$(box + ' [data-day="' + day + '"]'))) await page.click(box + ' [data-move="1"]'); };
  await part("where");
  await check("search-where");
  // Typing offers addresses. Down and Enter take the first.
  await page.fill("#bar input[name=where]", "");
  await page.type("#bar input[name=where]", "288 12th st");
  await page.waitForSelector("#pop-where [role=option]");
  await check("search-suggest");
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("Enter");
  await page.click("#w-home");
  await part("when");
  await turnTo("#when-cal");
  await page.click('#when-cal [data-day="' + day + '"]');
  await page.selectOption("#bar select[name=start]", "18:00");
  if ((await page.$$eval("#bar select[name=end] option", (o) => o.map((e) => e.value)))[1] !== "18:30") problems.push(size + ": an end is offered that is not after the start");
  await page.selectOption("#bar select[name=end]", "21:30");
  await check("search-when");
  // Done searches, and so does a click outside an open panel.
  const searches = async (by, part) => { await page.$eval("#bar", (b) => { b.dataset.old = "1"; }); await by(); await page.waitForSelector("#bar:not([data-old])"); if (!page.url().includes(part)) problems.push(size + ": the search left out " + part); };
  await searches(() => page.click("#pop-when [type=submit]"), "day=" + day);
  await part("when");
  await page.selectOption("#bar select[name=end]", "21:00");
  await searches(() => page.mouse.click(5, 100), "end=21%3A00");
  await part("when");
  await page.selectOption("#bar select[name=end]", "21:30");
  await part("who");
  await page.click('[data-step="preschool"][data-by="1"]');
  await page.click('[data-step="school"][data-by="1"]');
  await check("search-who");
  await page.click("#bar .go");
  await page.waitForSelector(".tile-price >> text=total");
  await check("search-results");
  await page.click(".tile .heart >> nth=0");
  await page.waitForSelector('.tile .heart[aria-pressed="true"]');
  await check("search-saved");
  await page.click("#me");
  await page.waitForSelector("#me-list:not([hidden])");
  await check("menu");
  await page.keyboard.press("Escape");
  await page.click('[data-chip="0"]');
  await check("search-chip");
  await page.click("#more");
  await page.waitForSelector("dialog[open]");
  await check("search-filters");
  await page.click("#f-clear");
  await page.click(".tile-top a >> text=Leo");
  await page.waitForSelector(".book");
  await check("sitter");
  await page.click("#b-day");
  await page.waitForSelector("dialog[open] .cal");
  await check("sitter-calendar");
  await page.keyboard.press("Escape");
  await page.click("#b-kids");
  await page.waitForSelector("#b-who:not([hidden])");
  await check("sitter-kids-open");
  await page.click("#ask");
  await page.waitForSelector("dialog[open] textarea");
  if (!(await page.isHidden("#pets"))) problems.push(size + ": the animals show before Yes");
  await page.check('dialog input[name=animals][value="yes"]');
  await page.click('#pets [data-step="cat"][data-by="1"]');
  await check("sitter-request");
  await page.keyboard.press("Escape");
  await page.click("#rec");
  await page.waitForSelector("dialog[open]");
  await check("sitter-recommend");
  await page.keyboard.press("Escape");
  // Leah asked Priya for a referral for Nora.
  await open("/bookings");
  if (size === "phone" || (await page.$(".asks"))) {
    await check("requests-asked");
    await page.click(".asks a.primary");
    await page.waitForSelector("dialog[open] textarea");
    await check("refer");
    await page.keyboard.press("Escape");
  }
  await open("/sitters");
  await page.click(".tile-top a >> text=Leo");
  await page.waitForSelector(".book");
  await page.click("#msg");
  await page.waitForSelector("dialog[open]");
  await page.fill("dialog textarea", "Is Leo free most Saturdays?");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#talk .msg");
  await check("message");
  await open("/messages");
  await page.waitForSelector(".thread");
  await check("messages");
  await open("/bookings");
  await check("bookings");
  await page.click("#tab-upcoming");
  await check("bookings-upcoming");
  await page.click("#pane-upcoming .thread a >> nth=0");
  await page.waitForSelector(".facts");
  await check("booking-accepted");
  await page.click(".btn >> text=Message");
  await page.waitForSelector("#talk .msg");
  await check("talk");
  await open("/bookings");
  await page.click("#tab-past");
  await check("bookings-past");
  await page.click("#pane-past .thread a:has(.mark.done) >> nth=0");
  await page.waitForSelector("#feedback");
  await open(new URL(page.url()).pathname + "?again=yes");
  await page.waitForSelector("#feedback [value=true]:checked");
  if (new URL(page.url()).search) problems.push(size + ": the answer from an email stays in the address");
  await check("booking-past");
  if (await page.$("[data-do=cancel]")) problems.push(size + ": a past sit can be canceled");
  await open("/parents/invitations");
  await check("invites");
  await open("/saved");
  await check("saved");
  await open("/house");
  await check("house");
  await open("/kids");
  await check("kids");
  if (await page.$("#add-kid")) await page.click("#add-kid");
  await page.fill(".kid-form [name=name]", "Sam");
  await page.selectOption(".kid-form [name=month]", "03");
  await page.selectOption(".kid-form [name=year]", "2020");
  await school("#kid-school");
  await page.selectOption(".kid-form [name=grade]", "3");
  await page.check('.kid-form [value="needs"]');
  await check("kid");
  await page.click(".kid-form button[type=submit]");
  await page.waitForSelector("[data-kid]");
  await school("#add-school");
  await page.waitForSelector("[data-drop-school]");
  await check("kids-schools");
  await open("/sitters");
  await part("who");
  await check("search-usual-kids");
  await open("/parents");
  await check("parents");
  await open("/parents/know-you");
  await check("know-you");
  await open("/parents/may-know");
  await check("may-know");
  await open("/account");
  await check("account");
  // What is not saved is said beside the button, and asked about before it is lost.
  await page.click('.tabs a[href="/house"]');
  await page.waitForSelector("#house");
  await page.click('.tabs a[href="/account"]');
  const phoneBox = "#account input[name=phone]";
  const had = await page.inputValue(phoneBox);
  const other = size === "phone" ? "718 555 0101" : "718 555 0100";
  await page.fill(phoneBox, other);
  await page.waitForSelector("#account .mark.wait");
  await check("account-unsaved");
  await page.fill(phoneBox, had);
  await page.waitForSelector("#account .mark.wait", { state: "detached" });
  await page.fill(phoneBox, other);
  await page.click('.tabs a[href="/house"]');
  await page.waitForSelector("dialog[open]");
  await check("account-leave");
  await page.click("dialog [data-close]");
  if (await page.inputValue(phoneBox) !== other) problems.push(size + ": staying did not keep what was typed");
  await page.goBack();
  await page.waitForSelector("dialog[open]");
  if (!page.url().endsWith("/account")) problems.push(size + ": going back left before asking");
  await page.click("dialog [data-close]");
  await page.click('.tabs a[href="/house"]');
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#house");
  await page.click('.tabs a[href="/account"]');
  await page.waitForSelector("#account");
  if (await page.inputValue(phoneBox) !== other) problems.push(size + ": saving on the way out did not save");
  await page.fill(phoneBox, had);
  await page.click('.tabs a[href="/house"]');
  await page.click("#lose");
  await page.waitForSelector("#house");
  await open("/family");
  await check("family");
  // A new sitter, a step at a time. One step is skipped, and the page is left as a draft.
  await open("/family/new");
  await check("sitter-name");
  if (await page.$("#who-sits")) await page.click("#who-sits a");
  await page.waitForSelector(".kid-form");
  const asha = size === "phone" ? "Asha" : "Anya";
  await page.fill(".kid-form [name=name]", asha);
  await page.selectOption(".kid-form [name=month]", "03");
  await page.selectOption(".kid-form [name=year]", String(new Date().getFullYear() - 13));
  await school("#kid-school");
  await page.selectOption(".kid-form [name=grade]", "8");
  await check("new-student");
  await page.click(".kid-form button[type=submit]");
  await page.waitForSelector("#who-sits input:checked");
  await check("sitter-name-chosen");
  await page.check('#step input[name=parent_is][value="mom"]');
  const next = async (key) => { await page.click("#step button[type=submit]"); await page.waitForURL("**/edit/" + key); await page.waitForSelector("#step"); };
  await next("kind");
  await page.check('#step input[name=level][value="helper"]');
  await check("sitter-kind");
  await next("kids");
  await page.check('#step input[name=ages][value="school"]');
  await check("sitter-kids");
  if (await page.$("#skip")) problems.push(size + ": a needed step can be skipped");
  await next("price");
  await page.fill("#step input[name=rate]", "12");
  await check("sitter-price");
  await next("area");
  await check("sitter-area");
  await page.check('#step input[name=goes][value="zips"]');
  await page.fill("#step input[name=zips]", "11215, 11217");
  await check("sitter-area-zips");
  await next("hours");
  await check("sitter-hours");
  await next("training");
  await page.check('#step input[value="cpr"]');
  await page.fill("#step input[name=on_cpr]", "2026-05-02");
  await page.click("#add-other");
  await page.fill("#step input[name=other0]", "Water safety");
  await check("sitter-training");
  await next("about");
  await check("sitter-about");
  await next("seen");
  await check("sitter-seen");
  await open("/family");
  await page.waitForSelector(".mark.wait");
  await check("family-draft");
  await open("/hired");
  await page.waitForSelector("#pane-calendar .day.busy");
  await check("bookings-calendar");
  await page.click("#month a >> nth=0");
  await page.click("dl a[href*='/sitters/']");
  await page.click("a[href*='/hired/']");
  await page.waitForSelector(".day.busy");
  await check("hired-one");
  await as("dana@example.com");
  await open("/family");
  await page.click(".tile-foot a >> text=Edit");
  await page.waitForSelector("#step");
  await check("family-edit-sitter");
  await open("/family");
  await page.click(".tile-foot a >> text=Availability");
  await page.waitForSelector("#week");
  await check("availability");
  await page.click("#cal .day:not([disabled])");
  await page.waitForSelector("dialog[open]");
  await check("availability-day");
  await page.keyboard.press("Escape");
  await page.click("#range");
  await page.waitForSelector("dialog[open]");
  const inDays = (n) => { const d = new Date(Date.now() + n * 864e5); return d.toISOString().slice(0, 10); };
  await page.fill("dialog input[name=from]", inDays(30));
  await page.fill("dialog input[name=to]", inDays(72));
  await page.uncheck('dialog input[value="d0"]');
  await page.uncheck('dialog input[value="d6"]');
  await check("availability-range");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("dialog", { state: "detached" });
  await check("availability-set");
  // Dana asks for a referral and shares Leo's link.
  await open("/family");
  await page.click(".tile-top a >> text=Leo");
  await page.waitForSelector("#ask-ref");
  await check("sitter-own");
  await page.click("#ask-ref");
  await page.waitForSelector("dialog[open]");
  await check("ask-referral");
  await page.keyboard.press("Escape");
  await page.click("#share");
  await page.waitForSelector("dialog[open] #link");
  await check("share");
  const link = await page.inputValue("#link");
  // Someone new opens it, joins, and lands on Leo's page. The code comes from the dev page's list of emails.
  await context.clearCookies();
  await page.goto(link);
  await page.waitForSelector("#start");
  await check("link");
  const guest = size + "-guest@example.com";
  await page.fill("#start input", guest);
  await page.click("#start button");
  await page.waitForSelector("#code input");
  const mails = await (await context.request.get(site + "/dev")).text();
  await page.fill("#code input", mails.match(new RegExp(guest + "<br>Code (\\d+)"))[1]);
  await page.click("#code button[type=submit]");
  await page.waitForSelector("#account");
  await page.fill("#account input[name=name]", "Gia Guest");
  await page.fill("#account input[name=street]", "1 Elm St, Brooklyn, NY 11215");
  await page.click("#account button[type=submit]");
  await page.waitForSelector(".book");
  if (!/\/sitters\/sitr_/.test(page.url())) problems.push(size + ": a new member did not land on the sitter");
  await check("link-landed");
  await page.click("#msg");
  await page.fill("dialog textarea", "Is Leo free on Sundays?");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#talk .msg");
  await open("/parents/invitations");
  await check("invites-guest");
  await as("dana@example.com");
  await open("/parents/invitations");
  await check("invites-came");
  await open("/bookings");
  await page.waitForSelector("[data-confirm]");
  await check("requests-confirm");
  await open("/messages");
  await page.click(".thread a:has-text('Sundays')");
  await page.waitForSelector("[data-confirm]");
  await check("request-guest");
  await page.click("[data-confirm]");
  await page.waitForSelector("dialog[open]");
  await check("request-confirm");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("[data-confirm]", { state: "detached" });
  await as("priya@example.com");
  await open("/parents");
  await page.click(".names a >> text=Dana Rivera");
  await page.waitForSelector("main h1 >> text=Dana Rivera");
  await check("member");

  await as("marcus@example.com");
  await open("/bookings");
  await page.click("#pane-waiting .thread a >> nth=0");
  await page.waitForSelector(".status");
  await check("request-to-answer");

  // Dana hires and has two sitters, so she can look at one at a time.
  await as("dana@example.com");
  await open("/bookings");
  await page.waitForSelector("[data-view]");
  await page.click("[data-view] >> text=Leo");
  await check("requests-filtered");

  // A change to answer, seen by both parents, and taken back for the next size. The sitter's own parent may ask for any time, whatever day this runs.
  await as("priya@example.com");
  await open("/bookings");
  await page.click(".thread a:has(.mark.accepted) >> nth=0");
  await page.waitForSelector("#move");
  const changed = new URL(page.url()).pathname;
  await as("dana@example.com");
  await open(changed);
  await page.click("#move");
  await page.waitForSelector("dialog[open] [name=end]");
  await page.selectOption("dialog[open] [name=end]", "17:00");
  await check("change-dialog");
  await page.click("dialog[open] button[type=submit]");
  await page.waitForSelector("[data-change]");
  await check("change-asked");
  await as("priya@example.com");
  await open(changed);
  await page.waitForSelector("[data-change='1']");
  await check("change-to-answer");
  await as("dana@example.com");
  await open(changed);
  await page.click("[data-change]");
  await page.waitForSelector("[data-change]", { state: "detached" });
  await as("priya@example.com");
  await open("/notifications");
  await check("notifications");
  await page.click("[data-all]");
  await page.waitForSelector("[data-all='1']");
  await check("notifications-off");
  await page.click("[data-all]");
  await page.waitForSelector("[data-all='']");
  await open("/unsubscribe/mail_0000000000000000");
  await check("unsubscribe");

  await as("evan@example.com");
  await open("/notifications");
  await page.click("[data-mail=weekly]");
  await page.waitForSelector("[data-mail=weekly]:not([disabled])");
  await check("notifications-admin");
  await open("/admin");
  await check("admin");
  for (const k of ["schools", "people", "reports"]) {
    await page.click("#tab-" + k);
    await check("admin-" + k);
  }
  await page.click("#tab-schools");
  await page.click("#pane-schools tr:has-text('Lakeside') [data-edit-school]");
  await page.waitForSelector("dialog[open]");
  if ((await page.inputValue("dialog select[name=state]")) !== "NY" || (await page.inputValue("dialog input[name=school_zip]")) !== "14203") problems.push(size + ": the school was not filled in to edit");
  await check("admin-school-edit");
  await page.fill("dialog input[name=city]", "West Seneca");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#pane-schools td >> text=West Seneca");
  await page.click("#pane-schools tr:has-text('Lakeside') [data-edit-school]");
  await page.fill("dialog input[name=city]", "Buffalo");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#pane-schools td >> text=Buffalo");
  // Search, filter and sort, and a filter that outlasts a button.
  await page.click("#tab-people");
  const names = () => page.$$eval("#pane-people tbody th", (all) => all.map((x) => x.textContent.trim()));
  await page.fill("#pane-people input[type=search]", "leah");
  if ((await names()).join() !== "Leah Kim") problems.push(size + ": search found " + (await names()).join());
  await page.fill("#pane-people input[type=search]", "");
  await page.click("#pane-people thead th >> nth=0");
  await page.waitForSelector('#pane-people thead th[aria-sort="ascending"] >> text=Name');
  const sorted = await names();
  if (sorted.join() !== sorted.slice().sort((a, b) => a.localeCompare(b)).join()) problems.push(size + ": sorted as " + sorted.join());
  await page.selectOption('#pane-people [data-filter="status"]', "suspended");
  await page.waitForSelector("#pane-people .dt-empty");
  await check("admin-people-none");
  await page.selectOption('#pane-people [data-filter="status"]', "active");
  const before = (await names()).length;
  await page.click("#pane-people tbody tr:has-text('Tomas') button");
  await page.click("dialog button[type=submit]");
  await page.waitForFunction((n) => document.querySelectorAll("#pane-people tbody th").length === n - 1, before);
  if ((await page.inputValue('#pane-people [data-filter="status"]')) !== "active") problems.push(size + ": the filter was lost");
  await page.selectOption('#pane-people [data-filter="status"]', "suspended");
  await page.click("#pane-people tbody button");
  await page.waitForSelector("#pane-people .dt-empty");
  await page.click("#tab-reports");
  await page.reload();
  await page.waitForSelector("#pane-reports:not([hidden])");

  await context.close();
}
await browser.close();

for (const p of problems) console.log(p);
console.log(problems.length ? problems.length + " problems" : "No problems on any page, phone or desktop.");
process.exit(problems.length ? 1 : 0);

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
    const small = await page.evaluate(() => [...document.querySelectorAll("button, input, select, textarea, a.btn, .nav a")]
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
  await check("home");
  await page.fill("input[name=email]", "priya@example.com");
  await page.click("button[type=submit]");
  await page.waitForSelector("input[name=code]");
  await check("home-code");
  await open("/request-school");
  await check("request-school");

  // A new member goes from their profile to the people they know. Sam is new only once, so the second size skips this.
  await as("sam.patel@example.com");
  if (await page.$("#account")) {
    await check("welcome");
    await page.fill("#account input[name=name]", "Sam Patel");
    await page.click("#account button[type=submit]");
    await page.waitForSelector("#invite");
    await check("welcome-invites");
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
  await page.selectOption("#bar select[name=end]", "21:30");
  await check("search-when");
  await part("who");
  await page.click('[data-step="preschool"][data-by="1"]');
  await page.click('[data-step="school"][data-by="1"]');
  await check("search-who");
  await page.click("#bar .go");
  await page.waitForSelector(".tile-price strong >> text=total");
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
  await page.click(".tile h2 a >> text=Leo");
  await page.waitForSelector(".book");
  await check("sitter");
  await page.click("#b-day");
  await page.waitForSelector("dialog[open] .cal");
  await check("sitter-calendar");
  await page.keyboard.press("Escape");
  await page.click("#ask");
  await page.waitForSelector("dialog[open] textarea");
  await check("sitter-request");
  await page.keyboard.press("Escape");
  await page.click("#rec");
  await page.waitForSelector("dialog[open]");
  await check("sitter-recommend");
  await page.keyboard.press("Escape");
  await page.click("#msg");
  await page.waitForSelector("dialog[open]");
  await page.fill("dialog textarea", "Is Leo free most Saturdays?");
  await page.click("dialog button[type=submit]");
  await page.waitForSelector("#talk .msg");
  await check("message");
  await open("/requests");
  await check("requests");
  await page.click(".thread a:has(.mark.accepted) >> nth=0");
  await page.waitForSelector(".status");
  await check("request-accepted");
  await open("/invites");
  // A contacts file: one person who is here, one who is not.
  await page.setInputFiles("#file", { name: "contacts.vcf", mimeType: "text/vcard",
    buffer: Buffer.from("BEGIN:VCARD\nFN:Leah Kim\nEMAIL;TYPE=home:leah@example.com\nEND:VCARD\nBEGIN:VCARD\nFN:A Friend\nEMAIL:friend@example.com\nEND:VCARD\n") });
  await page.waitForSelector("#found h3");
  await check("invites");
  await open("/saved");
  await check("saved");
  await open("/account");
  await check("account");
  await open("/family");
  await check("family");
  await page.click("#add");
  await page.waitForSelector("dialog[open]");
  await check("family-add-sitter");
  await page.keyboard.press("Escape");
  await as("dana@example.com");
  await open("/family");
  await page.click("[data-edit]");
  await page.waitForSelector("dialog[open]");
  await check("family-edit-sitter");
  await page.keyboard.press("Escape");
  await page.click(".tile-foot a");
  await page.waitForSelector("#week");
  await check("availability");
  await page.click("#cal .day:not([disabled])");
  await page.waitForSelector("dialog[open]");
  await check("availability-day");
  await page.keyboard.press("Escape");
  await as("priya@example.com");
  await open("/invites");
  await page.click(".names a >> text=Dana Rivera");
  await page.waitForSelector("main h1 >> text=Dana Rivera");
  await check("member");

  await as("marcus@example.com");
  await open("/requests");
  await page.click(".thread a:has(.mark.sent) >> nth=0");
  await page.waitForSelector(".status");
  await check("request-to-answer");

  await as("evan@example.com");
  await open("/admin");
  await check("admin");

  await context.close();
}
await browser.close();

for (const p of problems) console.log(p);
console.log(problems.length ? problems.length + " problems" : "No problems on any page, phone or desktop.");
process.exit(problems.length ? 1 : 0);

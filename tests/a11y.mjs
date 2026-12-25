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

  await as("sam.patel@example.com");
  await check("welcome");

  await as("priya@example.com");
  await page.waitForSelector(".tile");
  await check("search");
  // A Saturday evening a few weeks out, for two kids.
  const sat = new Date(Date.now() + 21 * 864e5);
  sat.setDate(sat.getDate() + ((6 - sat.getDay() + 7) % 7));
  const day = sat.getFullYear() + "-" + String(sat.getMonth() + 1).padStart(2, "0") + "-" + String(sat.getDate()).padStart(2, "0");
  await page.fill("#search input[name=day]", day);
  await page.fill("#search input[name=start]", "18:00");
  await page.fill("#search input[name=end]", "21:30");
  await page.selectOption("#search select[name=kids]", "2");
  await page.click("#search button[type=submit]");
  await page.waitForSelector(".tile-price span");
  await check("search-results");
  if (!(await page.evaluate(() => document.querySelector("#more").open))) await page.click("#more summary");
  await page.selectOption("#filters select[name=grade]", "high");
  await check("search-filtered");
  await page.click("#clear");
  await page.click(".tile h2 a >> text=Leo");
  await page.waitForSelector(".book");
  await check("sitter");
  await page.click("#rec");
  await page.waitForSelector("dialog[open]");
  await check("sitter-recommend");
  await page.keyboard.press("Escape");
  await page.click("#ask");
  await page.waitForSelector("dialog[open]");
  await check("sitter-ask");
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
  await open("/people");
  await page.fill("textarea[name=emails]", "leah@example.com, tomas@example.com, friend@example.com");
  await page.click("#paste button[type=submit]");
  await page.waitForSelector("#found h3");
  await check("people");
  await open("/family");
  await check("family");
  await page.click("#add");
  await page.waitForSelector("dialog[open]");
  await check("family-add-sitter");
  await page.keyboard.press("Escape");
  await page.click("a[href^='/people']");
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

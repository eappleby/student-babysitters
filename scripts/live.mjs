// Student Babysitters. Everything about the live site that a push to GitHub
// does not do, from the command line. A push to main deploys the site itself.
//
//   npm run live               check, then db, auth, keys and deploy in order
//   npm run live check         what is filled in, and which accounts answer
//   npm run live db            apply new files in supabase/migrations, and set the daily reminders
//   npm run live auth          send the settings in supabase/config.toml
//   npm run live keys          send the site's settings to Cloudflare
//   npm run live deploy        deploy main again, so new keys take effect
//   npm run live prune         delete earlier deployments, which stay up at addresses of their own
//   npm run live link EMAIL    print a sign-in link, for before email works
//
// It reads .env. The two access tokens there decide which Supabase and
// Cloudflare accounts are used, whatever this computer is logged in to, and
// go to neither site. Supabase asks before it changes anything.

import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseEnv } from "node:util";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const PROJECT = "student-babysitters";
const CLOUDMAILIN = ["CLOUDMAILIN_USERNAME", "CLOUDMAILIN_API_KEY", "FROM_EMAIL"];
const GMAIL = ["GMAIL_USER", "GMAIL_APP_PASSWORD"];
const SITE_NEEDS = ["SUPERADMIN_EMAILS", "MAIL_ADDRESS"];
const BOTS = ["TURNSTILE_SITE_KEY", "TURNSTILE_SECRET_KEY"];
const GOOGLE = ["GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET"];
const SITE_MAY = ["GEOAPIFY_KEY", "CANONICAL_URL"];

const stop = (text) => { console.error("\n" + text); process.exit(1); };
const file = path.join(ROOT, ".env");
if (!existsSync(file)) stop("There is no .env yet. Run: cp .env.example .env");
const env = Object.fromEntries(Object.entries(parseEnv(readFileSync(file, "utf8"))).map(([k, v]) => [k, v.trim()]).filter(([, v]) => v));
const need = (...names) => { const gone = names.filter((n) => !env[n]); if (gone.length) stop("Fill in " + gone.join(", ") + " in .env."); };
const ref = env.SUPABASE_PROJECT_REF;
const sender = CLOUDMAILIN.every((n) => env[n]) ? "CloudMailin, from " + env.FROM_EMAIL : GMAIL.every((n) => env[n]) ? "Gmail, from " + env.GMAIL_USER : "";
const site = (env.CANONICAL_URL || "https://" + PROJECT + ".pages.dev").replace(/\/+$/, "");

/** Runs a tool from node_modules with the tokens in .env, and stops when it fails. */
function run(tool, args, input) {
  console.log("\n> " + tool + " " + args.join(" "));
  const bin = path.join(ROOT, "node_modules", ".bin", tool);
  if (!existsSync(bin)) stop("Run npm install first.");
  const r = spawnSync(bin, args, { cwd: ROOT, input, stdio: [input === undefined ? "inherit" : "pipe", "inherit", "inherit"], env: { ...process.env, ...env } });
  if (r.status !== 0) stop(tool + " did not finish. Nothing after this step was done.");
}

/** The project's keys, read with the token so they never have to be copied. */
async function apiKeys() {
  need("SUPABASE_ACCESS_TOKEN", "SUPABASE_PROJECT_REF");
  const resp = await fetch("https://api.supabase.com/v1/projects/" + ref + "/api-keys?reveal=true", { headers: { Authorization: "Bearer " + env.SUPABASE_ACCESS_TOKEN } });
  if (resp.status === 401) stop("Supabase does not accept SUPABASE_ACCESS_TOKEN. Make a new one.");
  if (!resp.ok) stop("SUPABASE_ACCESS_TOKEN cannot open project " + ref + ". Make the token in the account that owns it.");
  const keys = await resp.json();
  const pick = (type, name) => (keys.find((k) => k.type === type && k.api_key) || keys.find((k) => k.name === name && k.api_key) || {}).api_key;
  // The first is what the site calls Supabase with. The other is for browsers, and is asked for only to see that it opens nothing.
  const [secret, open] = [pick("secret", "service_role"), pick("publishable", "anon")];
  if (!secret) stop("The project has no secret key. Make one under Project Settings, API Keys.");
  return { secret, open };
}
/** Runs SQL as the project's owner, through Supabase's own API. */
const query = (sql) => fetch("https://api.supabase.com/v1/projects/" + ref + "/database/query", { method: "POST", headers: { Authorization: "Bearer " + env.SUPABASE_ACCESS_TOKEN, "Content-Type": "application/json" }, body: JSON.stringify({ query: sql }) }).catch(() => null);
/** Cloudflare's own API, for the Pages project. */
async function pages(at = "", init = {}) {
  need("CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID");
  const base = process.env.CLOUDFLARE_API_BASE_URL || "https://api.cloudflare.com/client/v4";
  const resp = await fetch(base + "/accounts/" + env.CLOUDFLARE_ACCOUNT_ID + "/pages/projects/" + PROJECT + at, { ...init, headers: { Authorization: "Bearer " + env.CLOUDFLARE_API_TOKEN } });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) stop("Cloudflare refused " + PROJECT + " (" + resp.status + "). " + (((data.errors || [])[0] || {}).message || "") + "\nCheck CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID, and that the project exists in that account.");
  return data.result;
}
const repoOf = (project) => (project.source && project.source.config ? project.source.config.owner + "/" + project.source.config.repo_name : "");
const asService = (key) => ({ apikey: key, "Content-Type": "application/json", ...(key.startsWith("sb_") ? {} : { Authorization: "Bearer " + key }) });
const supabase = (key, at, body) => fetch("https://" + ref + ".supabase.co" + at, { method: "POST", headers: asService(key), body: JSON.stringify(body) });

const steps = {
  async check() {
    need("SUPABASE_ACCESS_TOKEN", "SUPABASE_PROJECT_REF");
    const { secret: key, open } = await apiKeys();
    console.log("Supabase    the token opens " + ref);
    const r = await supabase(key, "/rest/v1/rpc/sbs_link_card", { p_token: "" });
    // An older database answers too, so what has been applied is compared with what is here.
    const had = r.ok ? await query("select version from supabase_migrations.schema_migrations") : null;
    const done = had && had.ok ? (await had.json()).map((x) => String(x.version)) : null;
    const missing = done && readdirSync(path.join(ROOT, "supabase", "migrations")).filter((f) => f.endsWith(".sql") && !done.includes(f.split("_")[0]));
    console.log("Database    " + (!r.ok ? (r.status === 404 ? "empty. npm run live db fills it" : "answered " + r.status) : !missing ? "is there, but which changes it has could not be read"
      : missing.length ? "is behind by " + missing.length + ". Run npm run live db" : "has every change"));
    // The key anyone may hold has to open nothing.
    if (open) {
      const table = await fetch("https://" + ref + ".supabase.co/rest/v1/accounts?select=id&limit=1", { headers: asService(open) });
      const fn = await supabase(open, "/rest/v1/rpc/sbs_link_card", { p_token: "" });
      console.log("Public key  " + (table.ok || fn.ok ? "OPENS THE DATABASE. Take the site down and run npm run live db" : "opens nothing, as it should"));
    }
    const repo = repoOf(await pages());
    console.log("Cloudflare  " + (repo ? "deploys " + repo + " on every push" : "the project is not connected to GitHub, so a push does nothing. See README.md, Setup"));
    const gone = SITE_NEEDS.filter((n) => !env[n]);
    console.log("Site        " + (gone.length ? "not filled in: " + gone.join(", ") : "everything it needs is filled in"));
    console.log("Email       " + (sender || "nothing sends it, so nobody can sign in from the page. Fill in the Gmail or the CloudMailin lines"));
    console.log("Bot check   " + (BOTS.every((n) => env[n]) ? "on, for Join and Log in" : "off. Fill in " + BOTS.join(" and ")));
    console.log("Google      " + (GOOGLE.every((n) => env[n]) ? "on. Google has to have " + site + "/auth/google/back as a redirect URI" : "off. Fill in " + GOOGLE.join(" and ")));
    const off = SITE_MAY.filter((n) => !env[n]);
    if (off.length) console.log("Optional    not filled in: " + off.join(", "));
    const live = await fetch(site + "/auth/me").catch(() => null);
    const kind = live ? live.headers.get("Content-Type") || "" : "";
    console.log("Live        " + (!live ? site + " did not answer" : !/json/.test(kind) ? site + " has the pages but not the functions. It has to be deployed from GitHub. See README.md, Setup"
      : live.ok ? site + " is up and reaches its database" : site + " is up but answered " + live.status + ". " + ((await live.json().catch(() => ({}))).error || "")));
  },
  async db() {
    need("SUPABASE_ACCESS_TOKEN", "SUPABASE_PROJECT_REF");
    run("supabase", ["db", "push", "--remote=" + ref]);
    // Supabase's scheduler calls the site through the morning. Each reminder goes once, so more calls only catch what one missed.
    // Every ten minutes, all day, it calls off bookings whose change nobody answered in time.
    const every = (name, when, path) => "select cron.schedule('" + name + "', '" + when + "', $job$select net.http_post(url := '" + site.replace(/[^\w:/.-]/g, "") + path + "', body := '{}'::jsonb, timeout_milliseconds := 20000)$job$);";
    const daily = "create extension if not exists pg_cron; create extension if not exists pg_net; " + every("sbs-daily", "*/10 15-18 * * *", "/tasks/daily") + every("sbs-lapse", "*/10 * * * *", "/tasks/lapse");
    const r = await query(daily);
    if (r && r.ok) console.log("\nReminders go out each morning from " + site + ".");
    else console.log("\nThe database is up to date, but the daily reminders were not set" + (r ? " (" + r.status + "). " + (await r.text()).slice(0, 300) : ".") + "\nIn Supabase, turn on pg_cron and pg_net under Database, Extensions, then run npm run live db again.");
  },
  async auth() {
    need("SUPABASE_ACCESS_TOKEN", "SUPABASE_PROJECT_REF");
    run("supabase", ["config", "push", "--remote=" + ref]);
  },
  async keys() {
    need("CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID", "SUPABASE_PROJECT_REF", "SUPERADMIN_EMAILS");
    const out = { SUPABASE_URL: "https://" + ref + ".supabase.co", SUPABASE_SERVICE_ROLE_KEY: (await apiKeys()).secret };
    for (const n of [...SITE_NEEDS, ...CLOUDMAILIN, ...GMAIL, ...BOTS, ...GOOGLE, ...SITE_MAY]) if (env[n]) out[n] = env[n];
    run("wrangler", ["pages", "secret", "bulk", "--project-name", PROJECT], JSON.stringify(out));
    console.log("They take effect at the next deploy.");
  },
  async deploy() {
    const project = await pages();
    if (!repoOf(project)) stop("The Pages project is not connected to GitHub. See README.md, Setup.");
    const body = new FormData();
    body.set("branch", project.production_branch);
    await pages("/deployments", { method: "POST", body });
    console.log("\nDeploying " + project.production_branch + " from " + repoOf(project) + ". It takes a minute or two.");
  },
  async prune() {
    const now = (await pages()).canonical_deployment;
    if (!now) stop("Cloudflare did not say which deployment is live, so nothing was deleted.");
    let gone = 0;
    // Each pass takes the first page, since deleting moves the rest up.
    for (let pass = 0; pass < 40; pass++) {
      const old = (await pages("/deployments?per_page=25")).filter((d) => d.id !== now.id && d.created_on < now.created_on);
      if (!old.length) break;
      for (const d of old) { await pages("/deployments/" + d.id + "?force=true", { method: "DELETE" }); gone++; }
    }
    console.log("Deleted " + gone + " earlier deployments. The live one, " + now.short_id + ", stays.");
  },
  async link() {
    const email = String(process.argv[3] || "").trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) stop("Say whose: npm run live link you@example.com");
    need("SUPABASE_PROJECT_REF");
    const { secret: key } = await apiKeys();
    await supabase(key, "/auth/v1/admin/users", { email, email_confirm: true });
    const r = await supabase(key, "/auth/v1/admin/generate_link", { type: "magiclink", email });
    const made = await r.json().catch(() => ({}));
    if (!r.ok || !made.hashed_token) stop("Supabase would not make a link (" + r.status + ").");
    console.log("Good once, for 10 minutes. It opens only an account the site would let in:\n\n" + site + "/login?token_hash=" + made.hashed_token);
  },
};

const what = process.argv[2];
if (what && !steps[what]) stop("npm run live, with one of: " + Object.keys(steps).join(", "));
if (what) await steps[what]();
else {
  await steps.check();
  for (const s of ["db", "auth", "keys", "deploy"]) await steps[s]();
  console.log(site + "\nnpm run live check says when it is up.");
  if (!sender) console.log("No email leaves until the Gmail or the CloudMailin lines are filled in. Until then: npm run live link you@example.com");
}

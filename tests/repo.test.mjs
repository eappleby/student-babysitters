// What a machine can check about the code itself, so a review does not have
// to. See docs/review/README.md.

import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { makeWorld } from "./world.mjs";

const read = (path) => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const migrations = readdirSync(new URL("../supabase/migrations/", import.meta.url)).sort().map((f) => read("supabase/migrations/" + f)).join("\n");
const functions = ["_auth.js", "_geo.js", "_gmail.js", "_mail.js", "_middleware.js", "_turnstile.js", "api/[[route]].js", "auth/[[route]].js", "tasks/daily.js", "tasks/lapse.js", "unsubscribe/[token].js", "_help.js", "sitemap.xml.js"].map((f) => read("functions/" + f)).join("\n");
const api = read("functions/api/[[route]].js");
const pages = ["app.js", "help.js", "demo.js", "index.html", "privacy.html", "terms.html"].map((f) => read("public/" + f)).join("\n");
/** The keys of the map that starts after this text. */
const keysAfter = (text, start) => {
  const from = text.indexOf(start);
  assert.ok(from >= 0, start);
  const body = text.slice(from, text.indexOf("\n}", from));
  const found = [...body.matchAll(/^ {2}(\w+): |, (\w+): "/gm)].map((m) => m[1] || m[2]);
  assert.ok(found.length > 3, start);
  return found;
};

test("every database function is called by something, runs with a fixed search_path, and is closed to the public key", async () => {
  const w = await makeWorld();
  const all = (await w.db.query(`select p.proname as name, p.prosrc as body, p.prosecdef as definer, coalesce(array_to_string(p.proconfig, ','), '') as config,
      has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute') as open
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'sbs\\_%'`)).rows;
  assert.ok(all.length > 100);
  const used = (f) => all.some((g) => g.name !== f.name && g.body.includes(f.name + "(")) || functions.includes('"' + f.name + '"') || new RegExp("(trigger|default|execute function)[^;]*\\b" + f.name + "\\(").test(migrations);
  assert.deepEqual(all.filter((f) => !used(f)).map((f) => f.name), [], "nothing calls these");
  assert.deepEqual(all.filter((f) => f.definer && !/search_path/.test(f.config)).map((f) => f.name), [], "no search_path");
  assert.deepEqual(all.filter((f) => f.open).map((f) => f.name), [], "open to the public key");
});

test("whatever moves a sit waits its turn, and no date is measured by London's today", async () => {
  const w = await makeWorld();
  const all = (await w.db.query("select proname as name, prosrc as body from pg_proc where proname like 'sbs\\_%'")).rows;
  for (const name of ["sbs_decide_request", "sbs_change_request", "sbs_answer_change", "sbs_cancel_request"]) {
    const { body } = all.find((f) => f.name === name);
    assert.ok(body.indexOf("sbs_lock_sit(") > 0 && body.indexOf("sbs_lock_sit(") < body.indexOf("from requests"), name);
  }
  assert.deepEqual(all.filter((f) => /(<=?|>=?|generate_series\()\s*current_date(?! [-+] \d)/.test(f.body)).map((f) => f.name), []);
});

test("whatever may be done only so often counts and does it one at a time", async () => {
  const w = await makeWorld();
  const all = (await w.db.query("select proname as name, prosrc as body from pg_proc where proname like 'sbs\\_%'")).rows;
  const limited = all.filter((f) => /select count\(\*\) from (?!pg_)\w+[^;]*now\(\) - interval[^;]*>= [^;]*then\s+return sbs_no\('(slow_down|schools)'\)/.test(f.body));
  assert.ok(limited.length >= 10);
  assert.deepEqual(limited.filter((f) => !f.body.includes("sbs_in_turn(")).map((f) => f.name), []);
  // Whoever takes a turn, or calls what does, takes it before any row, or two of them can each wait for the other.
  const takes = all.filter((f) => /sbs_in_turn\(|sbs_school_refused\(|sbs_invite\(/.test(f.body) && f.body.includes("for update"));
  assert.deepEqual(takes.filter((f) => !(f.body.indexOf("sbs_in_turn(") > 0 && f.body.indexOf("sbs_in_turn(") < f.body.indexOf("for update"))).map((f) => f.name), []);
});

test("whatever cancels a booking keeps when and by whom", async () => {
  const w = await makeWorld();
  const all = (await w.db.query("select proname as name, prosrc as body from pg_proc where proname like 'sbs\\_%'")).rows;
  const cancels = all.filter((f) => /update requests[^;]*set status = 'canceled'/.test(f.body));
  assert.ok(cancels.length >= 3);
  assert.deepEqual(cancels.filter((f) => !/status = 'canceled'[^;]*canceled_at = now\(\), canceled_by = /.test(f.body)).map((f) => f.name), []);
});

test("a page that waits for something says where to go, and does not go there itself", () => {
  // The reader may have gone somewhere else meanwhile. See moveTo().
  assert.deepEqual([...read("public/app.js").matchAll(/^.*return go\([^;]*await .*$/gm)].map((m) => m[0].trim()), []);
});

test("every action is used by a page, and every refusal has words", () => {
  const actions = keysAfter(api, "const ACTIONS = ").concat(keysAfter(api, "const ADMIN = "));
  assert.deepEqual(actions.filter((a) => !read("public/app.js").includes('"' + a + '"')), [], "no page asks for these");
  const said = keysAfter(api, "const SAY = ");
  const refused = [...new Set([...migrations.matchAll(/sbs_no\('(\w+)'\)/g)].map((m) => m[1]))];
  // These are answered by functions/auth, which has its own words. The last ones are in old migrations alone.
  const elsewhere = ["not_invited", "suspended", "wants", "role", "by_link", "unconfirmed"];
  assert.deepEqual(refused.filter((r) => !said.includes(r) && !elsewhere.includes(r)), [], "no words for these");
});

test("every class in the stylesheet is on a page", () => {
  const css = read("public/style.css").replace(/url\([^)]*\)/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
  const classes = [...new Set([...css.matchAll(/\.([a-zA-Z][\w-]*)/g)].map((m) => m[1]))];
  assert.ok(classes.length > 100);
  // A word in a comment is not a class on a page.
  const all = pages.replace(/^\s*\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, "") + read("public/vendor/datatables-3.1.8.min.js");
  // Put together from a color or an age.
  // DataTables puts dt-column-header together itself.
  const built = (c) => c === "dt-column-header" || /^(bg|age)-/.test(c) && all.includes(c.slice(c.indexOf("-") + 1) + ":");
  assert.deepEqual(classes.filter((c) => !built(c) && !new RegExp("(?<![\\w-])" + c + "(?![\\w-])").test(all)), []);
  const icons = keysAfter(read("public/app.js"), "const ICON = ");
  assert.deepEqual(icons.filter((k) => !new RegExp("[\"']" + k + "[\"']").test(all)), [], "no page shows these pictures");
  const ids = [...new Set([...css.matchAll(/#([a-zA-Z][\w-]*)(?=[^{};]*\{)/g)].map((m) => m[1]))];
  assert.deepEqual(ids.filter((i) => !new RegExp("(id=\\\\?[\"']|id = \"|#)" + i + "(?![\\w-])").test(all)), [], "no page has these ids");
});

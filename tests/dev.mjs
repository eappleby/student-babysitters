// Student Babysitters on your own computer, with nothing else to set up:
//
//   npm install
//   npm run dev            then open http://localhost:8788/dev
//
// It serves public/ the way Cloudflare Pages does and runs the real
// functions against the real migrations, in an in-memory database filled
// from tests/seed.sql. Supabase and CloudMailin are stood in for by
// world.mjs. Everything resets when it stops, and it starts again by itself
// when a function, a migration or a test file changes, so that the pages and
// the database are never of two different days.
//
// Google is a page of sample addresses. /dev lists the sample people, signs in as any of them with one click,
// and shows every email the site has sent, sign-in codes included.

import http from "node:http";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { backFromGoogle, makeWorld, ROOT, ADMIN_EMAIL } from "./world.mjs";

const port = Number(process.argv[2]) || 8788;
const origin = "http://localhost:" + port;
const PUBLIC = path.join(ROOT, "public");
const TYPES = { ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8",
  ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".woff2": "font/woff2", ".webmanifest": "application/manifest+json", ".txt": "text/plain; charset=utf-8" };

// Addresses are looked up for real, so any one can be typed. OFFLINE=1 keeps to the sample ones.
const w = await makeWorld({ origin, live: !process.env.OFFLINE, initials: false });
// Two groups to pick from, beside the sample schools.
await w.db.exec("insert into schools (kind, name, city, state, zip, lat, lng) values ('sports', 'Prospect Soccer League', 'Brooklyn', 'NY', '11215', 40.66, -73.98), ('faith', 'Garfield Community Church', 'Brooklyn', 'NY', '11215', 40.67, -73.98)");
// People waiting to be let in, two of them from one ZIP code.
await w.db.exec("insert into join_requests (email, name, zip, wants, created_at) values ('nina@example.com', 'Nina Novak', '14201', 'both', now() - interval '3 days'), ('omar@example.com', 'Omar Haddad', '11215', 'family', now() - interval '2 days'), ('pia@example.com', 'Pia Lund', '11215', 'sitter', now() - interval '1 day')");
// This key may be tried here, from the shell or from .env. Nothing else in that file is used.
const vars = await readFile(path.join(ROOT, ".env"), "utf8").catch(() => "");
for (const key of ["GEOAPIFY_KEY"]) {
  const value = process.env[key] || (vars.match(new RegExp("^" + key + "[ \\t]*=[ \\t]*[\"']?([^\"'\\r\\n]+)", "m")) || [])[1];
  if (value) w.env[key] = value.trim();
}
// The bot check runs here only with keys given on the command line, such as Turnstile's own test keys.
for (const key of ["TURNSTILE_SITE_KEY", "TURNSTILE_SECRET_KEY"]) if (process.env[key]) w.env[key] = process.env[key];
// Continue with Google leads to a page here that stands in for it.
Object.assign(w.env, { GOOGLE_CLIENT_ID: "dev", GOOGLE_CLIENT_SECRET: "dev" });
const esc = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

async function devPage() {
  const people = (await w.db.query("select name, email, (select count(*) from sitters s where s.account_id = a.id) n from accounts a order by created_at")).rows;
  return new Response("<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content='width=device-width, initial-scale=1'><title>Sample people</title>" +
    "<h1>Sample people</h1><ul>" + people.map((p) => "<li><a href='/dev/as?email=" + encodeURIComponent(p.email) + "'>Sign in as " + esc(p.name) + "</a> " +
      esc(p.email) + (p.email === ADMIN_EMAIL ? ", platform admin" : "") + (Number(p.n) ? ", " + p.n + " sitter" + (Number(p.n) > 1 ? "s" : "") : "") + "</li>").join("") +
    "<li><a href='/dev/as?email=sam.patel%40example.com'>Sign in as Sam Patel</a>, invited and not yet joined</li></ul>" +
    "<h2>Emails sent</h2><ol>" + w.outbox.map((m) => "<li><b>" + esc(m.subject) + "</b> to " + esc(m.to) + (m.code ? "<br>Code " + esc(m.code) + ", or <a href='" + esc(m.link) + "'>the link</a>" : "<br>" + esc(m.plain)) + "</li>").join("") +
    "</ol></html>", { headers: { "Content-Type": TYPES[".html"] } });
}

async function files(request) {
  const url = new URL(request.url);
  if (url.pathname === "/dev") return devPage();
  if (url.pathname === "/dev/google") {
    const people = (await w.db.query("select email from accounts order by created_at")).rows.map((p) => p.email).concat("sam.patel@example.com", "nobody@example.com");
    return new Response("<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content='width=device-width, initial-scale=1'><title>Stand-in for Google</title><h1>Stand-in for Google</h1><ul>" +
      people.map((e) => "<li><a href='" + esc(backFromGoogle(url.searchParams.get("to"), e)) + "'>" + esc(e) + "</a></li>").join("") + "</ul></html>", { headers: { "Content-Type": TYPES[".html"] } });
  }
  if (url.pathname === "/dev/as") {
    const headers = new Headers({ Location: "/" });
    for (const c of w.cookiesFor(String(url.searchParams.get("email") || "").toLowerCase())) headers.append("Set-Cookie", c);
    w.forget();
    return new Response(null, { status: 302, headers });
  }
  // Any path that is not a file is the app, as on Pages.
  let file = path.normalize(path.join(PUBLIC, decodeURIComponent(url.pathname)));
  // /privacy is privacy.html, as on Pages.
  if (url.pathname === "/privacy" || url.pathname === "/terms") file += ".html";
  if (!file.startsWith(PUBLIC + path.sep) || !TYPES[path.extname(file)]) file = path.join(PUBLIC, "index.html");
  const body = await readFile(file).catch(() => readFile(path.join(PUBLIC, "index.html")));
  return new Response(body, { headers: { "Content-Type": TYPES[path.extname(file)] || TYPES[".html"], "Cache-Control": "no-store" } });
}

http.createServer(async (req, res) => {
  try {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const request = new Request(origin + req.url, { method: req.method, headers: req.headers,
      body: req.method === "GET" || req.method === "HEAD" ? undefined : Buffer.concat(chunks) });
    const resp = await w.handle(request, files);
    const headers = {};
    resp.headers.forEach((v, k) => { if (k !== "set-cookie") headers[k] = v; });
    // Plain http here, so the cookies drop Secure. On Pages they keep it.
    const cookies = resp.headers.getSetCookie().map((c) => c.replace("; Secure", ""));
    if (cookies.length) headers["set-cookie"] = cookies;
    if (String(headers.location).startsWith("https://accounts.google.com/")) headers.location = "/dev/google?to=" + encodeURIComponent(headers.location);
    delete headers["strict-transport-security"];
    res.writeHead(resp.status, headers);
    res.end(Buffer.from(await resp.arrayBuffer()));
  } catch (e) {
    res.writeHead(500, { "Content-Type": "text/plain" });
    res.end(String((e && e.stack) || e));
  }
}).listen(port, () => console.log("Student Babysitters is at " + origin + "/dev"));

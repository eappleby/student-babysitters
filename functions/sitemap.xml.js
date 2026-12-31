// Student Babysitters. /sitemap.xml: the pages anyone can read, for search engines.

import "../public/help.js";
import { siteOf } from "./_middleware.js";

export function onRequest({ request, env }) {
  const help = globalThis.studentBabysittersHelp;
  const site = siteOf(request.url, env.CANONICAL_URL);
  const paths = ["/", "/help", ...help.sides.map((g) => "/help/" + g.id), ...help.all.map((x) => "/help/" + x.id), "/contact", "/privacy", "/terms"];
  return new Response('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + paths.map((p) => "<url><loc>" + site + p + "</loc></url>").join("\n") + "\n</urlset>\n", { headers: { "Content-Type": "application/xml; charset=utf-8" } });
}

// Student Babysitters. The pages under /help as a search engine, or anyone
// whose browser has not run app.js yet, reads them: index.html with the title,
// the description and the words of that page in it. app.js then draws the same
// page over it. An address that is not a question is a 404, which index.html
// alone never is.

import "../public/help.js";
import { siteOf } from "./_middleware.js";

const esc = (s) => s.replace(/&(?!\w+;)/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");

export async function answer({ request, env, params, next }) {
  const got = await next();
  if (!["GET", "HEAD"].includes(request.method) || !/text\/html/.test(got.headers.get("Content-Type") || "")) return got;
  const id = params.id || "";
  const help = globalThis.studentBabysittersHelp;
  const page = help.page(id);
  const headers = new Headers(got.headers);
  // It is not the file any more, so what said how long the file was, or which it was, goes.
  for (const h of ["Content-Length", "ETag", "Last-Modified"]) headers.delete(h);
  if (!page) return new Response(await got.text(), { status: 404, headers });
  const at = siteOf(request.url, env.CANONICAL_URL) + "/help" + (id ? "/" + id : "");
  const html = (await got.text())
    .replace(/<title>[^<]*<\/title>/, () => "<title>" + esc(page.title) + ", Student Babysitters</title>")
    .replace(/<meta name="description"[^>]*>/, () => '<meta name="description" content="' + esc(page.about) + '">\n<link rel="canonical" href="' + esc(at) + '">')
    .replace('<body class="is-loading">', "<body>")
    .replace(/(<main[^>]*>)(<\/main>)/, (_, a, b) => a + help.around(id, page.html) + b);
  return new Response(html, { status: 200, headers });
}

// Student Babysitters. Runs in front of every request.
//
// Sends visitors from the Pages project's own address to the site's
// address in CANONICAL_URL, keeping the path and query. Only page loads
// move. A preview deployment's address, which has one more label, and
// local testing are left alone. Without CANONICAL_URL nothing moves.
//
// Then sets the security headers on every answer, pages and functions
// alike. The policy allows scripts and styles from the site alone, plus
// Google's sign-in script for checking contacts and Turnstile on Join and Log in. There is no inline script
// or style anywhere, so keep it that way.

export function canonicalTarget(requestUrl, method, canonical) {
  if (method !== "GET" && method !== "HEAD") return null;
  let site;
  try { site = new URL(String(canonical || "")); } catch { return null; }
  if (site.protocol !== "https:") return null;
  const url = new URL(requestUrl);
  const host = url.hostname.toLowerCase();
  if (!host.endsWith(".pages.dev") || host.split(".").length !== 3) return null;
  if (host === site.hostname) return null;
  return site.origin + url.pathname + url.search;
}

/**
 * Whether this is an earlier or a preview deployment, which Pages keeps up
 * for good at an address with one more label. Old code should not go on
 * reaching the live database, so nothing there answers.
 */
export function retired(requestUrl) {
  const url = new URL(requestUrl);
  const host = url.hostname.toLowerCase();
  return host.endsWith(".pages.dev") && host.split(".").length > 3 && /^\/(api|auth|tasks)\//.test(url.pathname);
}

export const SECURITY_HEADERS = {
  "Content-Security-Policy": [
    "default-src 'none'",
    "script-src 'self' https://accounts.google.com/gsi/client https://challenges.cloudflare.com",
    "style-src 'self'",
    "img-src 'self' data:",
    "font-src 'self'",
    "connect-src 'self' https://people.googleapis.com https://oauth2.googleapis.com",
    "frame-src https://accounts.google.com https://challenges.cloudflare.com",
    "manifest-src 'self'",
    "form-action 'self'",
    "base-uri 'none'",
    "frame-ancestors 'none'",
  ].join("; "),
  "Strict-Transport-Security": "max-age=63072000; includeSubDomains",
  "X-Content-Type-Options": "nosniff",
  "Cross-Origin-Resource-Policy": "same-origin",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "same-origin",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=()",
  // Google's contacts window is a popup, which this still allows.
  "Cross-Origin-Opener-Policy": "same-origin-allow-popups",
};

export async function onRequest({ request, env, next }) {
  const target = canonicalTarget(request.url, request.method, env.CANONICAL_URL);
  if (target) return Response.redirect(target, 301);
  const got = retired(request.url) ? new Response('{"error":"Not found."}', { status: 404, headers: { "Content-Type": "application/json" } }) : await next();
  const resp = new Response(got.body, got);
  for (const [k, v] of Object.entries(SECURITY_HEADERS)) resp.headers.set(k, v);
  // Signed in pages hold other families' details. Nothing outside the static files is kept.
  const path = new URL(request.url).pathname;
  if (path.startsWith("/api/") || path.startsWith("/auth/") || path.startsWith("/s/") || /^\/demo(\/|$)/.test(path)) resp.headers.set("X-Robots-Tag", "noindex");
  return resp;
}

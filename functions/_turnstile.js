// Student Babysitters. Telling people from scripts on the three forms anyone
// can send without signing in, Join, Log in and Contact us, with Cloudflare Turnstile.
//
// Environment variables, set on the Pages project:
//   TURNSTILE_SITE_KEY     goes to the page
//   TURNSTILE_SECRET_KEY   stays here
// With either missing there is no check. `npm run live check` says so.

export const botCheckOn = (env) => !!(env.TURNSTILE_SITE_KEY && env.TURNSTILE_SECRET_KEY);

/** Whether the token a form sent is one Turnstile gave for that form. When Turnstile cannot be reached, it is not. */
export async function isPerson(env, request, token, action) {
  if (!botCheckOn(env)) return true;
  if (typeof token !== "string" || !token || token.length > 2048) return false;
  try {
    const resp = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ secret: env.TURNSTILE_SECRET_KEY, response: token, remoteip: request.headers.get("CF-Connecting-IP") || undefined }),
      signal: AbortSignal.timeout(8000),
    });
    const said = await resp.json();
    if (!said.success) console.error("Turnstile refused a " + action + ": " + (said["error-codes"] || []).join(", "));
    return said.success === true && said.action === action;
  } catch {
    console.error("Turnstile could not be reached.");
    return false;
  }
}

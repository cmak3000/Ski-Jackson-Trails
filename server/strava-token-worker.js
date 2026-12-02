/**
 * Ski Jackson Trails — Strava token service (a Cloudflare Worker).
 *
 * Strava requires the app's Client Secret to turn a login code into tokens and to refresh them. Shipping the
 * secret inside the app would let anyone extract it, so these two steps happen here instead: the app sends
 * the code (or refresh token), this adds the secret, asks Strava, and returns Strava's answer unchanged.
 * Nothing is stored or logged. Uploading activities goes straight from the app to Strava, not through here.
 *
 * Settings (Cloudflare dashboard → the Worker → Settings → Variables and Secrets):
 *   STRAVA_CLIENT_ID      plain text   your Strava app's Client ID
 *   STRAVA_CLIENT_SECRET  secret       your Strava app's Client Secret (type it there; never commit it)
 *
 * Endpoints (POST, JSON body):
 *   /token    {"code": "..."}            → Strava's token answer (access_token, refresh_token, expires_at, athlete)
 *   /refresh  {"refresh_token": "..."}   → Strava's refresh answer
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method !== "POST") return json({ error: "use POST" }, 405);
    if (!env.STRAVA_CLIENT_ID || !env.STRAVA_CLIENT_SECRET) return json({ error: "service not configured" }, 500);

    let body;
    try {
      body = await request.json();
    } catch {
      return json({ error: "expected a JSON body" }, 400);
    }

    const form = new URLSearchParams({
      client_id: env.STRAVA_CLIENT_ID,
      client_secret: env.STRAVA_CLIENT_SECRET,
    });
    if (url.pathname === "/token" && typeof body.code === "string" && body.code.length > 0) {
      form.set("grant_type", "authorization_code");
      form.set("code", body.code);
    } else if (url.pathname === "/refresh" && typeof body.refresh_token === "string" && body.refresh_token.length > 0) {
      form.set("grant_type", "refresh_token");
      form.set("refresh_token", body.refresh_token);
    } else {
      return json({ error: "unknown request" }, 404);
    }

    const strava = await fetch("https://www.strava.com/oauth/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: form,
    });
    // Pass Strava's answer (and status) straight back to the app.
    return new Response(await strava.text(), {
      status: strava.status,
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  },
};

function json(value, status) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

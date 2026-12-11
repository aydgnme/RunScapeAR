// Strava's token endpoint needs the client secret, which must never ship inside the app.
// This module is the whole backend: it adds the secret, forwards to Strava, and returns only
// what the app needs. No database, no logs of tokens, no user data kept.

const STRAVA_TOKEN_URL = "https://www.strava.com/oauth/token";
const MAX_BODY_BYTES = 2048;
const TOKEN_PATTERN = /^[A-Za-z0-9]{10,100}$/;

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

async function readBody(request) {
  const text = await request.text();
  if (text.length > MAX_BODY_BYTES) {
    return null;
  }
  try {
    const body = JSON.parse(text);
    return body && typeof body === "object" ? body : null;
  } catch {
    return null;
  }
}

/**
 * Handles POST /api/token ({ client_id, code }) and POST /api/refresh ({ client_id, refresh_token }).
 * @param {Request} request
 * @param {"authorization_code" | "refresh_token"} grant
 * @param {{ env?: Record<string, string | undefined>, fetch?: typeof fetch }} deps
 */
export async function exchange(request, grant, deps = {}) {
  const env = deps.env ?? process.env;
  const send = deps.fetch ?? fetch;
  const clientID = env.STRAVA_CLIENT_ID?.trim();
  const secret = env.STRAVA_CLIENT_SECRET?.trim();
  if (!clientID || !secret) {
    return json(503, { error: "not_configured" });
  }
  if (request.method !== "POST") {
    return json(405, { error: "method_not_allowed" });
  }
  const body = await readBody(request);
  if (!body || String(body.client_id ?? "") !== clientID) {
    return json(400, { error: "bad_request" });
  }
  const field = grant === "authorization_code" ? "code" : "refresh_token";
  const value = body[field];
  if (typeof value !== "string" || !TOKEN_PATTERN.test(value)) {
    return json(400, { error: "bad_request" });
  }

  let upstream;
  try {
    upstream = await send(STRAVA_TOKEN_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        client_id: clientID,
        client_secret: secret,
        grant_type: grant,
        [field]: value,
      }),
      signal: AbortSignal.timeout(8000),
    });
  } catch {
    return json(502, { error: "strava_unreachable" });
  }
  if (!upstream.ok) {
    // 400/401 from Strava: the code or refresh token is no longer valid; the app signs out.
    return json(upstream.status === 429 ? 429 : 401, { error: "strava_rejected" });
  }
  const token = await upstream.json();
  // Only what the app stores: never the athlete's profile.
  return json(200, {
    access_token: token.access_token,
    refresh_token: token.refresh_token,
    expires_at: token.expires_at,
    athlete: token.athlete?.id ? { id: token.athlete.id } : undefined,
  });
}

import assert from "node:assert/strict";
import { test } from "node:test";
import { exchange } from "./exchange.js";

const env = { STRAVA_CLIENT_ID: "12345", STRAVA_CLIENT_SECRET: "s".repeat(40) };

function post(body) {
  return new Request("https://example.test/api/token", {
    method: "POST",
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

function stravaReturning(status, payload, calls = []) {
  return async (url, init) => {
    calls.push({ url, body: JSON.parse(init.body) });
    return new Response(JSON.stringify(payload), { status });
  };
}

test("adds the secret, forwards the code and returns only the token fields", async () => {
  const calls = [];
  const fetch = stravaReturning(200, {
    access_token: "a",
    refresh_token: "r",
    expires_at: 99,
    athlete: { id: 7, firstname: "Private", city: "Private" },
  }, calls);
  const response = await exchange(post({ client_id: "12345", code: "abcdef123456" }), "authorization_code", { env, fetch });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await response.json(), { access_token: "a", refresh_token: "r", expires_at: 99, athlete: { id: 7 } });
  assert.deepEqual(calls[0].body, {
    client_id: "12345",
    client_secret: env.STRAVA_CLIENT_SECRET,
    grant_type: "authorization_code",
    code: "abcdef123456",
  });
});

test("refresh uses the refresh grant", async () => {
  const calls = [];
  const fetch = stravaReturning(200, { access_token: "a", refresh_token: "r", expires_at: 1 }, calls);
  const response = await exchange(post({ client_id: "12345", refresh_token: "abcdef123456" }), "refresh_token", { env, fetch });
  assert.equal(response.status, 200);
  assert.equal(calls[0].body.grant_type, "refresh_token");
  assert.equal(calls[0].body.refresh_token, "abcdef123456");
});

test("rejects other apps' client IDs, bad codes and junk without calling Strava", async () => {
  const calls = [];
  const fetch = stravaReturning(200, {}, calls);
  for (const body of [
    { client_id: "999", code: "abcdef123456" },
    { client_id: "12345", code: "short" },
    { client_id: "12345", code: "abc def 123456" },
    { client_id: "12345" },
    "not json",
    "x".repeat(5000),
  ]) {
    const response = await exchange(post(body), "authorization_code", { env, fetch });
    assert.equal(response.status, 400);
  }
  assert.equal(calls.length, 0);
});

test("only POST", async () => {
  const response = await exchange(new Request("https://example.test/api/token"), "authorization_code", { env });
  assert.equal(response.status, 405);
});

test("missing configuration is a 503, not a crash", async () => {
  const response = await exchange(post({ client_id: "12345", code: "abcdef123456" }), "authorization_code", { env: {} });
  assert.equal(response.status, 503);
});

test("Strava refusing becomes 401; rate limits stay 429; network failure is 502", async () => {
  const body = { client_id: "12345", code: "abcdef123456" };
  assert.equal((await exchange(post(body), "authorization_code", { env, fetch: stravaReturning(400, {}) })).status, 401);
  assert.equal((await exchange(post(body), "authorization_code", { env, fetch: stravaReturning(429, {}) })).status, 429);
  const failing = async () => { throw new Error("offline"); };
  assert.equal((await exchange(post(body), "authorization_code", { env, fetch: failing })).status, 502);
});

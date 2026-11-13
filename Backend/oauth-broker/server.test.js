const { test } = require("node:test");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const { EventEmitter } = require("node:events");

// Exercise the real handler without opening a socket or contacting Strava.
let handler;
const forwarded = [];
vm.runInNewContext(fs.readFileSync(path.join(__dirname, "server.js"), "utf8"), {
  require(name) {
    if (name === "node:http") {
      return { createServer(fn) { handler = fn; return { listen() {} }; } };
    }
    if (name === "node:https") {
      return {
        request(url, options, callback) {
          const outgoing = new EventEmitter();
          let body = "";
          outgoing.write = (chunk) => { body += chunk; };
          outgoing.end = () => {
            forwarded.push({ url, options, body: JSON.parse(body) });
            const response = new EventEmitter();
            response.statusCode = 200;
            callback(response);
            response.emit("data", Buffer.from(JSON.stringify({ access_token: "test-response" })));
            response.emit("end");
          };
          return outgoing;
        },
      };
    }
    return require(name);
  },
  process: { env: { STRAVA_CLIENT_SECRET: "0".repeat(40) } },
  console, URL, Buffer,
});

async function request(method, url, body) {
  const result = { headers: {} };
  const incoming = Object.assign(new EventEmitter(), { method, url });
  const pending = handler(incoming, {
    setHeader(key, value) { result.headers[key] = value; },
    writeHead(status) { result.status = status; },
    end(body) { result.body = body; },
  });
  if (body !== undefined) incoming.emit("data", Buffer.from(body));
  incoming.emit("end");
  await pending;
  return result;
}

test("GET /health reports healthy", async () => {
  const result = await request("GET", "/health");
  assert.equal(result.status, 200);
  assert.deepEqual(JSON.parse(result.body), { status: "ok" });
});

test("token endpoints still reject GET", async () => {
  for (const url of ["/token", "/refresh"]) {
    assert.equal((await request("GET", url)).status, 405);
  }
});

test("OPTIONS allows health checks and token posts", async () => {
  const result = await request("OPTIONS", "/health");
  assert.equal(result.status, 204);
  assert.equal(result.headers["Access-Control-Allow-Methods"], "GET, POST, OPTIONS");
});


test("authorization code is forwarded with the server-owned secret", async () => {
  const result = await request("POST", "/token", JSON.stringify({ client_id: "123", code: "test-code" }));
  assert.equal(result.status, 200);
  assert.deepEqual(forwarded.at(-1).body, {
    client_id: "123", code: "test-code", client_secret: "0".repeat(40), grant_type: "authorization_code",
  });
});

test("refresh uses the refresh grant and preserves the upstream response", async () => {
  const result = await request("POST", "/refresh", JSON.stringify({ client_id: "123", refresh_token: "test-refresh" }));
  assert.equal(result.status, 200);
  assert.deepEqual(forwarded.at(-1).body, {
    client_id: "123", refresh_token: "test-refresh", client_secret: "0".repeat(40), grant_type: "refresh_token",
  });
  assert.deepEqual(JSON.parse(result.body), { access_token: "test-response" });
});

test("invalid JSON is rejected before contacting Strava", async () => {
  const before = forwarded.length;
  const result = await request("POST", "/token", "{broken");
  assert.equal(result.status, 400);
  assert.equal(forwarded.length, before);
});

const test = require("node:test");
const assert = require("node:assert/strict");

function responseRecorder() {
  const headers = {};
  let statusCode = null;
  let body = null;
  return {
    headers,
    get statusCode() { return statusCode; },
    get body() { return body; },
    setHeader(name, value) { headers[name] = value; },
    status(code) { statusCode = code; return this; },
    json(value) { body = value; return this; }
  };
}

test("BP02 direct search fails closed without a BP42 authorization adapter", async () => {
  const handler = require("../api/search.js");
  const prior = process.env.SALTWATER_DATABASE_URL;
  process.env.SALTWATER_DATABASE_URL = "postgresql://disabled.invalid/not-used";
  try {
    const res = responseRecorder();
    await handler({ method: "GET", query: { q: "harbour" } }, res);
    assert.equal(res.statusCode, 503);
    assert.match(res.body.error, /BP42 authorization/i);
    assert.equal(res.headers["Cache-Control"], "private, no-store, max-age=0");
  } finally {
    if (prior === undefined) delete process.env.SALTWATER_DATABASE_URL;
    else process.env.SALTWATER_DATABASE_URL = prior;
  }
});

test("BP04 direct archive search stays denied even when its legacy feature flag is enabled", async () => {
  const handler = require("../api/bp04-search.js");
  const priorEnabled = process.env.SALTWATER_BP04_SEARCH_ENABLED;
  const priorUrl = process.env.SALTWATER_DATABASE_URL;
  process.env.SALTWATER_BP04_SEARCH_ENABLED = "true";
  process.env.SALTWATER_DATABASE_URL = "postgresql://disabled.invalid/not-used";
  try {
    const res = responseRecorder();
    await handler({ method: "GET", query: { q: "harbour", type: "business" } }, res);
    assert.equal(res.statusCode, 503);
    assert.match(res.body.error, /BP42 authorization/i);
    assert.equal(res.headers["Cache-Control"], "private, no-store, max-age=0");
  } finally {
    if (priorEnabled === undefined) delete process.env.SALTWATER_BP04_SEARCH_ENABLED;
    else process.env.SALTWATER_BP04_SEARCH_ENABLED = priorEnabled;
    if (priorUrl === undefined) delete process.env.SALTWATER_DATABASE_URL;
    else process.env.SALTWATER_DATABASE_URL = priorUrl;
  }
});

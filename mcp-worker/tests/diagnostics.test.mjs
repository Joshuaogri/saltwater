import test from "node:test";
import assert from "node:assert/strict";
import { safeErrorDetails } from "../.test-build/diagnostics.js";

test("preserves fetch error and nested network cause", () => {
  const error = new TypeError("fetch failed", {
    cause: new Error("DNS lookup failed")
  });
  assert.deepEqual(safeErrorDetails(error), {
    errorName: "TypeError",
    errorMessage: "fetch failed; cause: DNS lookup failed"
  });
});

test("redacts the configured access key and bearer credentials", () => {
  const details = safeErrorDetails(
    new Error("request failed with key secret-value and Bearer abc123"),
    "secret-value"
  );
  assert.equal(details.errorMessage, "request failed with key [redacted] and Bearer [redacted]");
});

test("handles non-Error values and bounds the message", () => {
  const details = safeErrorDetails("x".repeat(600));
  assert.equal(details.errorName, "Error");
  assert.equal(details.errorMessage.length, 400);
});

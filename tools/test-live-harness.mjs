import assert from "node:assert/strict";
import { test } from "node:test";
import { probeErrorSuppressed } from "./live/harness.mjs";

const LABEL = "http://127.0.0.1:9/ui/label-index.json";
const FAVICON = "http://127.0.0.1:9/favicon.ico";

test("optional probes suppress only their 404", () => {
  assert.equal(probeErrorSuppressed({ url: LABEL, status: 404 }), true);
  assert.equal(probeErrorSuppressed({ url: LABEL, status: 500 }), false);
  assert.equal(probeErrorSuppressed({ url: LABEL, status: 403 }), false);
  assert.equal(probeErrorSuppressed({ url: FAVICON, status: 404 }), true);
  assert.equal(probeErrorSuppressed({ url: "http://127.0.0.1:9/ui/bundle.json", status: 404 }), false);
});

test("label-index network failure and non-404 log errors are not suppressed", () => {
  assert.equal(probeErrorSuppressed({ url: LABEL, failed: true }), false);
  assert.equal(probeErrorSuppressed({ url: FAVICON, failed: true }), true);
  assert.equal(probeErrorSuppressed({ url: LABEL, logText: "Failed to load resource: 404" }), true);
  assert.equal(probeErrorSuppressed({ url: LABEL, logText: "Failed to load resource: 500" }), false);
});

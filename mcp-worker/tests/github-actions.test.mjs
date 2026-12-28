import test from "node:test";
import assert from "node:assert/strict";
import { confirmationFor, isAllowedWorkflow, isDispatchableWorkflow } from "../.test-build/github-actions.js";

test("BP27 production installation is visible in read-only run history but not dispatchable", () => {
  assert.equal(isAllowedWorkflow("bp27-production-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp27-production-install.yml"), false);
});

test("BP04 typed production import is explicitly allowlisted", () => {
  assert.equal(isAllowedWorkflow("bp04-production-typed-import.yml"), true);
  assert.equal(
    confirmationFor("bp04-production-typed-import.yml"),
    "DISPATCH_BP04_PRODUCTION_TYPED_IMPORT"
  );
});

test("unlisted production workflows remain blocked", () => {
  assert.equal(isAllowedWorkflow("bp04-production-restore.yml"), false);
  assert.equal(isAllowedWorkflow("bp03-production-civilian-import-v2.yml"), false);
  assert.equal(isAllowedWorkflow("arbitrary.yml"), false);
});

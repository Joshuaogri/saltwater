import test from "node:test";
import assert from "node:assert/strict";
import { confirmationFor, isAllowedWorkflow, isDispatchableWorkflow } from "../.test-build/github-actions.js";

// The BP33-BP40 workflow allowlist extension is deployed by the guarded Cloudflare MCP job.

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

test("BP05 production verification is visible in read-only history but not dispatchable", () => {
  assert.equal(isAllowedWorkflow("bp05-production-neon-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp05-production-neon-install.yml"), false);
});

test("BP30 custody-authority production install is visible in read-only history but not dispatchable", () => {
  assert.equal(isAllowedWorkflow("bp30-bp26-custody-authority-neon-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp30-bp26-custody-authority-neon-install.yml"), false);
});

test("BP33 production Neon installation is explicitly allowlisted", () => {
  assert.equal(isAllowedWorkflow("bp33-production-neon-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp33-production-neon-install.yml"), true);
  assert.equal(confirmationFor("bp33-production-neon-install.yml"), "DISPATCH_BP33_PRODUCTION_INSTALL");
});

test("BP33 disposable validation and BP35-BP40 verification remain read-only in plugin history", () => {
  for (const workflow of [
    "bp33-owner-disposable.yml",
    "bp33-production-read-only-verify.yml",
    "bp34-postgres-focused.yml",
    "bp35-focused.yml",
    "bp37-production-verification.yml",
    "bp38-02-neon-read-only-verification.yml",
    "bp39-registered-record-types-neon-install.yml",
    "bp40-focused.yml"
  ]) {
    assert.equal(isAllowedWorkflow(workflow), true, workflow);
    assert.equal(isDispatchableWorkflow(workflow), false, workflow);
  }
});

test("BP34 read-only production preflight is dispatchable through the explicit workflow guard", () => {
  assert.equal(isAllowedWorkflow("bp34-production-preflight.yml"), true);
  assert.equal(isDispatchableWorkflow("bp34-production-preflight.yml"), true);
  assert.equal(confirmationFor("bp34-production-preflight.yml"), "RUN_BP34_PRODUCTION_PREFLIGHT");
});

test("BP34-BP36 production install requires the exact explicit confirmation", () => {
  assert.equal(isAllowedWorkflow("bp34-bp36-production-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp34-bp36-production-install.yml"), true);
  assert.equal(confirmationFor("bp34-bp36-production-install.yml"), "DISPATCH_BP34_BP36_PRODUCTION_INSTALL");
});

test("BP34-BP36 production workflow is visible to guarded dispatch and read-only history", () => {
  assert.equal(isAllowedWorkflow("bp34-bp36-production-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp34-production-preflight.yml"), true);
  assert.equal(confirmationFor("bp34-production-preflight.yml"), "RUN_BP34_PRODUCTION_PREFLIGHT");
});

test("unlisted production workflows remain blocked", () => {
  assert.equal(isAllowedWorkflow("bp04-production-restore.yml"), false);
  assert.equal(isAllowedWorkflow("bp03-production-civilian-import-v2.yml"), false);
  assert.equal(isAllowedWorkflow("arbitrary.yml"), false);
});

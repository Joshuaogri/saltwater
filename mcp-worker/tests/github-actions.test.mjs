import test from "node:test";
import assert from "node:assert/strict";
import { BP41_APPROVED_CHAT_REFERENCE, confirmationFor, isAllowedWorkflow, isDispatchableWorkflow } from "../.test-build/github-actions.js";

// Completed production installs and focused validations stay read-only in workflow history.
// BP41's production preflight is dispatchable but itself performs no production writes.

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

test("completed BP33 production installation remains visible but cannot be dispatched again", () => {
  assert.equal(isAllowedWorkflow("bp33-production-neon-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp33-production-neon-install.yml"), false);
});

test("BP33 disposable validation and BP35-BP40 verification remain read-only in plugin history", () => {
  for (const workflow of [
    "bp33-owner-disposable.yml",
    "bp33-production-neon-install.yml",
    "bp33-production-read-only-verify.yml",
    "bp34-postgres-focused.yml",
    "bp35-focused.yml",
    "bp35-production-read-only-verify.yml",
    "bp37-production-verification.yml",
    "bp38-02-neon-read-only-verification.yml",
    "bp39-registered-record-types-neon-install.yml",
    "bp40-focused.yml",
    "bp41-focused.yml",
    "bp41-postgres-focused.yml"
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

test("completed BP34-BP36 production install remains visible but cannot be dispatched again", () => {
  assert.equal(isAllowedWorkflow("bp34-bp36-production-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp34-bp36-production-install.yml"), false);
});

test("BP34-BP36 install remains visible in read-only workflow history", () => {
  assert.equal(isAllowedWorkflow("bp34-bp36-production-install.yml"), true);
  assert.equal(isDispatchableWorkflow("bp34-bp36-production-install.yml"), false);
});

test("unlisted production workflows remain blocked", () => {
  assert.equal(isAllowedWorkflow("bp04-production-restore.yml"), false);
  assert.equal(isAllowedWorkflow("bp03-production-civilian-import-v2.yml"), false);
  assert.equal(isAllowedWorkflow("arbitrary.yml"), false);
});


test("BP41 focused and PostgreSQL acceptance workflows are read-only in plugin history", () => {
  for (const workflow of ["bp41-focused.yml", "bp41-postgres-focused.yml"]) {
    assert.equal(isAllowedWorkflow(workflow), true, workflow);
    assert.equal(isDispatchableWorkflow(workflow), false, workflow);
  }
});

test("BP41 production preflight is dispatchable but read-only", () => {
  assert.equal(isAllowedWorkflow("bp41-production-preflight.yml"), true);
  assert.equal(isDispatchableWorkflow("bp41-production-preflight.yml"), true);
  assert.equal(confirmationFor("bp41-production-preflight.yml"), "RUN_BP41_PRODUCTION_PREFLIGHT");
});

test("BP41 production install remains allowlisted for the explicitly approved recovery workflow and 1 MiB ceiling", () => {
  const workflow = "bp41-production-install.yml";
  assert.equal(isAllowedWorkflow(workflow), true);
  assert.equal(isDispatchableWorkflow(workflow), true);
  assert.equal(confirmationFor(workflow), "DISPATCH_BP41_PRODUCTION_INSTALL");
});

test("BP41 production install guard is pinned to the explicit December 29 migration 0027 and 1 MiB approval", () => {
  assert.equal(
    BP41_APPROVED_CHAT_REFERENCE,
    "CHAT-AUTHORIZATION-2026-12-29-BP41-NEON-INSTALL-0027-APPROVE-1MIB"
  );
});


test("Neon production migration workflow is allowlisted for the explicitly approved BP03 migration 0029", () => {
  const workflow = "neon-production-migration-apply.yml";
  assert.equal(isAllowedWorkflow(workflow), true);
  assert.equal(isDispatchableWorkflow(workflow), true);
  assert.equal(confirmationFor(workflow), "RUN_NEON_PRODUCTION_MIGRATION");
});

test("Neon production migration dispatch accepts version 29 and still rejects version 28", async () => {
  const { dispatchWorkflow } = await import("../.test-build/github-actions.js");
  await assert.rejects(
    dispatchWorkflow(
      undefined,
      "neon-production-migration-apply.yml",
      "RUN_NEON_PRODUCTION_MIGRATION",
      undefined,
      undefined,
      undefined,
      "preflight",
      "28"
    ),
    /restricted to BP03 migration version 29/
  );
  await assert.rejects(
    dispatchWorkflow(
      undefined,
      "neon-production-migration-apply.yml",
      "RUN_NEON_PRODUCTION_MIGRATION",
      undefined,
      undefined,
      undefined,
      "preflight",
      "29"
    ),
    /GitHub Actions integration is not configured/
  );
});

test("BP03/BP33 guarded production installer is explicitly dispatchable and visible in run history", () => {
  const workflow = "bp03-bp33-production-neon-install.yml";
  assert.equal(isAllowedWorkflow(workflow), true);
  assert.equal(isDispatchableWorkflow(workflow), true);
  assert.equal(confirmationFor(workflow), "DISPATCH_BP03_BP33_PRODUCTION_INSTALL");
});

test("BP03/BP33 production dispatch requires exact authorization, fresh size and a maximum 2 MiB growth budget", async () => {
  const { dispatchWorkflow } = await import("../.test-build/github-actions.js");
  const workflow = "bp03-bp33-production-neon-install.yml";
  const confirmation = "DISPATCH_BP03_BP33_PRODUCTION_INSTALL";
  const approval = "CHAT-AUTHORIZATION-2026-12-30-BP03-BP33-NEON-INSTALL-APPROVED";
  await assert.rejects(
    dispatchWorkflow(undefined, workflow, confirmation, "NOT-APPROVED", "159531008", "2097152"),
    /explicit chat authorization reference/
  );
  await assert.rejects(
    dispatchWorkflow(undefined, workflow, confirmation, approval, "unknown", "2097152"),
    /exact current Neon database size/
  );
  await assert.rejects(
    dispatchWorkflow(undefined, workflow, confirmation, approval, "159531008", "2097153"),
    /no greater than 2 MiB/
  );
  await assert.rejects(
    dispatchWorkflow(undefined, workflow, confirmation, approval, "159531008", "2097152"),
    /GitHub Actions integration is not configured/
  );
});


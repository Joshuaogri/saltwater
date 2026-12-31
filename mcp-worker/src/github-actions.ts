const OWNER = "Joshuaogri";
const REPO = "saltwater";
const BRANCH = "main";
const BP04_PACKAGE_SHA256 = "2c61a10214bd721fdbd2dfc7c4a470b535573f5d24d631ca3ddbfac543ce7b8f";
const BP04_MAX_ALLOWED_GROWTH_BYTES = 2_147_483_648;
export const BP41_APPROVED_CHAT_REFERENCE = "CHAT-AUTHORIZATION-2026-12-29-BP41-NEON-INSTALL-0027-APPROVE-1MIB";

const WORKFLOWS = {
  "bp08-production-install.yml": "DISPATCH_BP08_PRODUCTION_INSTALL",
  "bp08-production-materialise.yml": "DISPATCH_BP08_PRODUCTION_MATERIALISE",
  "bp04-production-typed-import.yml": "DISPATCH_BP04_PRODUCTION_TYPED_IMPORT",
  "bp34-production-preflight.yml": "RUN_BP34_PRODUCTION_PREFLIGHT",
  "bp41-production-preflight.yml": "RUN_BP41_PRODUCTION_PREFLIGHT",
  "bp41-production-install.yml": "DISPATCH_BP41_PRODUCTION_INSTALL",
  "neon-production-migration-apply.yml": "RUN_NEON_PRODUCTION_MIGRATION",
  "bp03-bp33-production-neon-install.yml": "DISPATCH_BP03_BP33_PRODUCTION_INSTALL",
  "bp04-game-runtime-archive-only.yml": "DISPATCH_BP04_GAME_RUNTIME_ARCHIVE_ONLY"
} as const;

const READABLE_WORKFLOWS = new Set([
  ...Object.keys(WORKFLOWS),
  "bp27-production-install.yml",
  "bp05-production-neon-install.yml",
  "bp30-bp26-custody-authority-neon-install.yml",
  "bp34-production-preflight.yml",
  "bp34-bp36-production-install.yml",
  "bp33-owner-disposable.yml",
  "bp33-production-neon-install.yml",
  "bp33-production-read-only-verify.yml",
  "bp34-bp36-production-install.yml",
  "bp34-postgres-focused.yml",
  "bp35-focused.yml",
  "bp35-production-read-only-verify.yml",
  "bp37-production-verification.yml",
  "bp38-02-neon-read-only-verification.yml",
  "bp39-registered-record-types-neon-install.yml",
  "bp40-focused.yml",
  "bp41-focused.yml",
  "bp41-postgres-focused.yml",
  "bp41-production-preflight.yml",
  "bp41-production-install.yml"
]);

export type WorkflowId = "bp08-production-install.yml"
  | "bp08-production-materialise.yml"
  | "bp04-production-typed-import.yml"
  | "bp34-production-preflight.yml"
  | "bp41-production-preflight.yml"
  | "bp41-production-install.yml"
  | "neon-production-migration-apply.yml"
  | "bp03-bp33-production-neon-install.yml"
  | "bp04-game-runtime-archive-only.yml";
export type ReadableWorkflowId = WorkflowId
  | "bp27-production-install.yml"
  | "bp05-production-neon-install.yml"
  | "bp30-bp26-custody-authority-neon-install.yml"
  | "bp34-production-preflight.yml"
  | "bp34-bp36-production-install.yml"
  | "bp33-owner-disposable.yml"
  | "bp33-production-neon-install.yml"
  | "bp33-production-read-only-verify.yml"
  | "bp34-bp36-production-install.yml"
  | "bp34-postgres-focused.yml"
  | "bp35-focused.yml"
  | "bp35-production-read-only-verify.yml"
  | "bp37-production-verification.yml"
  | "bp38-02-neon-read-only-verification.yml"
  | "bp39-registered-record-types-neon-install.yml"
  | "bp40-focused.yml"
  | "bp41-focused.yml"
  | "bp41-postgres-focused.yml"
  | "bp41-production-install.yml"
  | "bp03-bp33-production-neon-install.yml";

export function isAllowedWorkflow(value: string): value is ReadableWorkflowId {
  return READABLE_WORKFLOWS.has(value);
}

export function isDispatchableWorkflow(value: string): value is WorkflowId {
  return Object.prototype.hasOwnProperty.call(WORKFLOWS, value);
}

export function confirmationFor(value: WorkflowId): string {
  return WORKFLOWS[value];
}

function headers(token: string): Record<string, string> {
  return {
    "Accept": "application/vnd.github+json",
    "Authorization": `Bearer ${token}`,
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "Saltwater-Workflow-Controller"
  };
}

function configuredToken(token: string | undefined): string {
  if (!token || token.length < 30) throw new Error("GitHub Actions integration is not configured.");
  return token;
}

async function requireSuccessfulBp04DisposableValidation(token: string): Promise<void> {
  const response = await fetch(
    `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/bp04-typed-import-disposable.yml/runs?branch=${BRANCH}&per_page=1`,
    { headers: headers(token) }
  );
  if (!response.ok) {
    throw new Error(`BP04 production dispatch blocked: disposable validation lookup failed (${response.status}).`);
  }
  const data = await response.json() as {
    workflow_runs?: Array<{ id?: number; status?: string; conclusion?: string; head_sha?: string }>;
  };
  const latest = data.workflow_runs?.[0];
  if (!latest || latest.status !== "completed" || latest.conclusion !== "success") {
    throw new Error("BP04 production dispatch blocked: the latest disposable PostgreSQL 18 typed-import validation is not successful.");
  }
}

export async function dispatchWorkflow(
  tokenValue: string | undefined,
  workflow: WorkflowId,
  confirmation: string,
  approvalReference?: string,
  expectedDatabaseBytes?: string,
  maxGrowthBytes?: string,
  mode?: "preflight" | "apply",
  throughVersion?: string,
  expectedPlanSha256?: string,
  expectedBranchId?: string
): Promise<{ ok: true; workflow: string; ref: string; message: string }> {
  if (!isDispatchableWorkflow(workflow)) throw new Error("Workflow is not dispatchable.");
  if (confirmation !== confirmationFor(workflow)) {
    throw new Error("Dispatch confirmation did not match the selected workflow.");
  }
  if (workflow === "neon-production-migration-apply.yml") {
    if (throughVersion !== "29") throw new Error("The approved production migration dispatch is restricted to BP03 migration version 29.");
    if (mode !== "preflight" && mode !== "apply") throw new Error("Choose preflight or apply for the production migration workflow.");
    const inputs: Record<string, string> = { mode, through_version: "29" };
    if (mode === "apply") {
      if (!expectedPlanSha256 || !/^[a-f0-9]{64}$/.test(expectedPlanSha256)) throw new Error("Apply requires the exact reviewed preflight plan SHA-256.");
      if (!expectedDatabaseBytes || !/^\d{1,15}$/.test(expectedDatabaseBytes)) throw new Error("Apply requires the exact preflight database byte baseline.");
      if (!maxGrowthBytes || !/^\d{1,15}$/.test(maxGrowthBytes) || Number(maxGrowthBytes) <= 0 || !Number.isSafeInteger(Number(maxGrowthBytes))) throw new Error("Apply requires a positive reviewed maximum database-growth limit in bytes.");
      if (approvalReference !== `APPROVED:${expectedPlanSha256}`) throw new Error("Approval reference must exactly match APPROVED:<preflight plan SHA-256>.");
      inputs.expected_plan_sha256 = expectedPlanSha256;
      inputs.expected_database_bytes = expectedDatabaseBytes;
      inputs.approval_reference = approvalReference;
      inputs.max_growth_bytes = maxGrowthBytes;
    }
    const token = configuredToken(tokenValue);
    const response = await fetch(
      `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/${workflow}/dispatches`,
      { method: "POST", headers: { ...headers(token), "Content-Type": "application/json" }, body: JSON.stringify({ ref: BRANCH, inputs }) }
    );
    if (response.status !== 204) {
      const detail = (await response.text()).slice(0, 500);
      throw new Error(`GitHub workflow dispatch failed (${response.status}): ${detail}`);
    }
    return { ok: true, workflow, ref: BRANCH, message: "GitHub accepted the migration preflight/apply dispatch. Retrieve the run from workflow status shortly." };
  }
  if (workflow === "bp04-game-runtime-archive-only.yml") {
    if (expectedBranchId !== "br-small-frog-bdu9xqr9") throw new Error("BP04 game-runtime operations are restricted to the exact saltwater-game-runtime Neon branch.");
    const token = configuredToken(tokenValue);
    let inputs: Record<string, string>;
    if (approvalReference === "CHAT-AUTHORIZATION-2026-12-31-BP04-GAME-RUNTIME-BUSINESS-BRIDGE-001") {
      if (expectedDatabaseBytes !== "133054464") throw new Error("BP04 business bridge requires the freshly verified game-runtime database baseline of 133054464 bytes.");
      if (maxGrowthBytes !== "40000000") throw new Error("BP04 business bridge growth ceiling must remain exactly 40000000 bytes.");
      inputs = {
        confirm_business_bridge: "true",
        expected_branch_id: expectedBranchId,
        expected_database_bytes: expectedDatabaseBytes,
        max_growth_bytes: maxGrowthBytes,
        approval_reference: approvalReference
      };
    } else {
      if (expectedDatabaseBytes !== "132939776") throw new Error("BP04 archive-only install requires the freshly verified game-runtime database baseline of 132939776 bytes.");
      if (approvalReference !== "CHAT-AUTHORIZATION-2026-12-31-BP04-GAME-RUNTIME-ARCHIVE-ONLY-001") throw new Error("BP04 archive-only install requires the exact chat authorization reference.");
      inputs = {
        confirm_runtime_install: "true",
        expected_branch_id: expectedBranchId,
        expected_database_bytes: expectedDatabaseBytes,
        approval_reference: approvalReference
      };
    }
    const response = await fetch(
      `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/${workflow}/dispatches`,
      { method: "POST", headers: { ...headers(token), "Content-Type": "application/json" }, body: JSON.stringify({ ref: BRANCH, inputs }) }
    );
    if (response.status !== 204) {
      const detail = (await response.text()).slice(0, 500);
      throw new Error(`GitHub BP04 game-runtime dispatch failed (${response.status}): ${detail}`);
    }
    const operation = approvalReference === "CHAT-AUTHORIZATION-2026-12-31-BP04-GAME-RUNTIME-BUSINESS-BRIDGE-001"
      ? "compact BP04 business lifecycle bridge"
      : "BP04 archive-only installation";
    return { ok: true, workflow, ref: BRANCH, message: `GitHub accepted the guarded ${operation} dispatch.` };
  }
  if (!approvalReference?.trim() || approvalReference.length > 120) throw new Error("A specific approval reference is required.");
  const inputs: Record<string, string> = { approval_reference: approvalReference.trim() };

  if (workflow === "bp08-production-materialise.yml") {
    if (!expectedDatabaseBytes || !/^\d{7,15}$/.test(expectedDatabaseBytes)) throw new Error("Materialisation requires the exact current Neon database size in bytes.");
    const growth = maxGrowthBytes ?? "33554432";
    if (!/^\d{7,8}$/.test(growth) || Number(growth) > 33554432) throw new Error("Maximum growth must be a positive byte limit no greater than 32 MiB.");
    inputs.apply = "true";
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = growth;
  }

  if (workflow === "bp04-production-typed-import.yml") {
    if (!expectedDatabaseBytes || !/^\d{7,15}$/.test(expectedDatabaseBytes)) {
      throw new Error("BP04 typed import requires the exact current Neon database size in bytes.");
    }
    if (!maxGrowthBytes || !/^\d{7,10}$/.test(maxGrowthBytes)) {
      throw new Error("BP04 typed import requires the measured disposable-import growth limit in bytes.");
    }
    const growth = Number(maxGrowthBytes);
    if (!Number.isSafeInteger(growth) || growth <= 0 || growth > BP04_MAX_ALLOWED_GROWTH_BYTES) {
      throw new Error("BP04 maximum growth must be positive and no greater than 2 GiB.");
    }
    inputs.confirm_bp04_typed_import = "true";
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = maxGrowthBytes;
    inputs.expected_package_sha256 = BP04_PACKAGE_SHA256;
  }

  if (workflow === "bp08-production-install.yml") inputs.apply = "true";

  // BP41 installation is pinned to the reviewed production target, fresh preflight size, explicit 2026-12-29 approval, and 1 MiB total-growth ceiling.
  if (workflow === "bp03-bp33-production-neon-install.yml") {
    if (!/^CHAT-AUTHORIZATION-[A-Za-z0-9-]{8,100}$/.test(approvalReference ?? "")) {
      throw new Error("BP03/BP33 production installation requires an explicit chat authorization reference.");
    }
    if (!expectedDatabaseBytes || !/^\d{7,15}$/.test(expectedDatabaseBytes)) {
      throw new Error("BP03/BP33 installation requires the exact current Neon database size in bytes.");
    }
    const growth = Number(maxGrowthBytes);
    if (!maxGrowthBytes || !/^\d{1,10}$/.test(maxGrowthBytes) || !Number.isSafeInteger(growth) || growth <= 0 || growth > 2097152) {
      throw new Error("BP03/BP33 maximum growth must be positive and no greater than 2 MiB.");
    }
    inputs.apply_production = "true";
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = maxGrowthBytes;
  }

  if (workflow === "bp41-production-install.yml") {
    if (approvalReference !== BP41_APPROVED_CHAT_REFERENCE) {
      throw new Error("BP41 production installation requires the exact explicit chat authorization reference.");
    }
    if (expectedDatabaseBytes !== "158638080") {
      throw new Error("BP41 recovery installation requires the exact verified post-migration database size of 158638080 bytes.");
    }
    if (maxGrowthBytes !== "1048576") {
      throw new Error("BP41 installation growth ceiling must remain exactly 1048576 bytes (1 MiB from the original baseline).");
    }
    inputs.apply = "true";
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = maxGrowthBytes;
  }

  const token = configuredToken(tokenValue);
  if (workflow === "bp04-production-typed-import.yml") {
    await requireSuccessfulBp04DisposableValidation(token);
  }
  const response = await fetch(
    `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/${workflow}/dispatches`,
    {
      method: "POST",
      headers: { ...headers(token), "Content-Type": "application/json" },
      body: JSON.stringify({ ref: BRANCH, inputs })
    }
  );
  if (response.status !== 204) {
    const detail = (await response.text()).slice(0, 500);
    throw new Error(`GitHub workflow dispatch failed (${response.status}): ${detail}`);
  }
  return {
    ok: true,
    workflow,
    ref: BRANCH,
    message: "GitHub accepted the dispatch. Retrieve the run from workflow status shortly."
  };
}

export async function getWorkflowRuns(
  tokenValue: string | undefined,
  workflow: ReadableWorkflowId
): Promise<unknown> {
  if (!isAllowedWorkflow(workflow)) throw new Error("Workflow is not allowlisted.");
  const token = configuredToken(tokenValue);
  const response = await fetch(
    `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/${workflow}/runs?branch=${BRANCH}&per_page=5`,
    { headers: headers(token) }
  );
  if (!response.ok) throw new Error(`GitHub run lookup failed (${response.status}).`);
  const data = await response.json() as { workflow_runs?: Array<Record<string, unknown>> };
  return (data.workflow_runs ?? []).map((run) => ({
    id: run.id,
    name: run.name,
    status: run.status,
    conclusion: run.conclusion,
    head_sha: run.head_sha,
    created_at: run.created_at,
    html_url: run.html_url
  }));
}

export async function getWorkflowRun(
  tokenValue: string | undefined,
  runId: number
): Promise<unknown> {
  if (!Number.isSafeInteger(runId) || runId <= 0) throw new Error("A valid GitHub Actions run ID is required.");
  const token = configuredToken(tokenValue);
  const response = await fetch(
    `https://api.github.com/repos/${OWNER}/${REPO}/actions/runs/${runId}`,
    { headers: headers(token) }
  );
  if (!response.ok) throw new Error(`GitHub run lookup failed (${response.status}).`);
  const run = await response.json() as Record<string, unknown>;
  return {
    id: run.id,
    name: run.name,
    status: run.status,
    conclusion: run.conclusion,
    head_sha: run.head_sha,
    created_at: run.created_at,
    updated_at: run.updated_at,
    html_url: run.html_url
  };
}

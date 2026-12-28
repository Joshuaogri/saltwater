const OWNER = "Joshuaogri";
const REPO = "saltwater";
const BRANCH = "main";
const BP04_PACKAGE_SHA256 = "2c61a10214bd721fdbd2dfc7c4a470b535573f5d24d631ca3ddbfac543ce7b8f";
const BP04_MAX_ALLOWED_GROWTH_BYTES = 2_147_483_648;

const WORKFLOWS = {
  "bp08-production-install.yml": "DISPATCH_BP08_PRODUCTION_INSTALL",
  "bp08-production-materialise.yml": "DISPATCH_BP08_PRODUCTION_MATERIALISE",
  "bp04-production-typed-import.yml": "DISPATCH_BP04_PRODUCTION_TYPED_IMPORT",
  "bp34-production-preflight.yml": "RUN_BP34_PRODUCTION_PREFLIGHT",
  "bp34-bp36-production-install.yml": "DISPATCH_BP34_BP36_PRODUCTION_INSTALL",
  "bp33-production-neon-install.yml": "DISPATCH_BP33_PRODUCTION_INSTALL"
} as const;

const READABLE_WORKFLOWS = new Set([
  ...Object.keys(WORKFLOWS),
  "bp27-production-install.yml",
  "bp05-production-neon-install.yml",
  "bp30-bp26-custody-authority-neon-install.yml",
  "bp34-production-preflight.yml",
  "bp34-bp36-production-install.yml",
  "bp33-owner-disposable.yml",
  "bp33-production-read-only-verify.yml",
  "bp34-postgres-focused.yml",
  "bp35-focused.yml",
  "bp37-production-verification.yml",
  "bp38-02-neon-read-only-verification.yml",
  "bp39-registered-record-types-neon-install.yml",
  "bp40-focused.yml"
]);

export type WorkflowId = "bp08-production-install.yml"
  | "bp08-production-materialise.yml"
  | "bp04-production-typed-import.yml"
  | "bp34-production-preflight.yml"
  | "bp34-bp36-production-install.yml"
  | "bp33-production-neon-install.yml";
export type ReadableWorkflowId = WorkflowId
  | "bp27-production-install.yml"
  | "bp05-production-neon-install.yml"
  | "bp30-bp26-custody-authority-neon-install.yml"
  | "bp34-production-preflight.yml"
  | "bp34-bp36-production-install.yml"
  | "bp33-owner-disposable.yml"
  | "bp33-production-read-only-verify.yml"
  | "bp34-postgres-focused.yml"
  | "bp35-focused.yml"
  | "bp37-production-verification.yml"
  | "bp38-02-neon-read-only-verification.yml"
  | "bp39-registered-record-types-neon-install.yml"
  | "bp40-focused.yml";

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
  approvalReference: string,
  expectedDatabaseBytes?: string,
  maxGrowthBytes?: string
): Promise<{ ok: true; workflow: string; ref: string; message: string }> {
  if (!isDispatchableWorkflow(workflow)) throw new Error("Workflow is not dispatchable.");
  if (confirmation !== confirmationFor(workflow)) {
    throw new Error("Dispatch confirmation did not match the selected workflow.");
  }
  if (!approvalReference.trim() || approvalReference.length > 120) throw new Error("A specific approval reference is required.");
  const inputs: Record<string, string> = { approval_reference: approvalReference.trim() };

  if (workflow === "bp08-production-materialise.yml") {
    if (!expectedDatabaseBytes || !/^\d{7,15}$/.test(expectedDatabaseBytes)) throw new Error("Materialisation requires the exact current Neon database size in bytes.");
    const growth = maxGrowthBytes ?? "33554432";
    if (!/^\d{7,8}$/.test(growth) || Number(growth) > 33554432) throw new Error("Maximum growth must be a positive byte limit no greater than 32 MiB.");
    inputs.apply = "true";
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = growth;
  }

  if (workflow === "bp33-production-neon-install.yml") {
    if (!expectedDatabaseBytes || !/^\\d{7,15}$/.test(expectedDatabaseBytes)) {
      throw new Error("BP33 production installation requires the exact current Neon database byte baseline.");
    }
    if (!maxGrowthBytes || !/^\\d{7,10}$/.test(maxGrowthBytes)) {
      throw new Error("BP33 production installation requires an explicit storage-growth ceiling.");
    }
    const growth = Number(maxGrowthBytes);
    if (!Number.isSafeInteger(growth) || growth <= 0 || growth > 2_097_152) {
      throw new Error("BP33 maximum growth must be positive and no greater than 2 MiB.");
    }
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = maxGrowthBytes;
  }

  if (workflow === "bp34-bp36-production-install.yml") {
    if (!expectedDatabaseBytes || !/^\d{7,15}$/.test(expectedDatabaseBytes)) {
      throw new Error("BP34/BP36 production installation requires the exact Neon database byte baseline.");
    }
    if (!maxGrowthBytes || !/^\d{1,10}$/.test(maxGrowthBytes)) {
      throw new Error("BP34/BP36 production installation requires an explicit maximum database growth limit.");
    }
    const growth = Number(maxGrowthBytes);
    if (!Number.isSafeInteger(growth) || growth <= 0 || growth > 1_048_576) {
      throw new Error("BP34/BP36 maximum growth must be positive and no greater than 1 MiB.");
    }
    const match = /^APPROVED:([0-9a-f]{64})$/.exec(approvalReference.trim());
    if (!match) throw new Error("BP34/BP36 approval reference must contain the exact preflight plan SHA-256.");
    inputs.expected_plan_sha256 = match[1];
    inputs.expected_database_bytes = expectedDatabaseBytes;
    inputs.max_growth_bytes = maxGrowthBytes;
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

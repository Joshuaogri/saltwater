const OWNER = "Joshuaogri";
const REPO = "saltwater";
const BRANCH = "main";

const WORKFLOWS = {
  "bp08-production-install.yml": "DISPATCH_BP08_PRODUCTION_INSTALL",
  "bp08-production-materialise.yml": "DISPATCH_BP08_PRODUCTION_MATERIALISE",
  "bp08-production-read-only-preflight.yml": "DISPATCH_BP08_READ_ONLY_PREFLIGHT"
} as const;

export type WorkflowId = keyof typeof WORKFLOWS;

export function isAllowedWorkflow(value: string): value is WorkflowId {
  return Object.prototype.hasOwnProperty.call(WORKFLOWS, value);
}

export function confirmationFor(value: WorkflowId): string {
  return WORKFLOWS[value];
}

function headers(token: string): HeadersInit {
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

export async function dispatchWorkflow(
  tokenValue: string | undefined,
  workflow: WorkflowId,
  confirmation: string
): Promise<{ ok: true; workflow: string; ref: string; message: string }> {
  if (confirmation !== confirmationFor(workflow)) {
    throw new Error("Dispatch confirmation did not match the selected workflow.");
  }
  const token = configuredToken(tokenValue);
  const response = await fetch(
    `https://api.github.com/repos/${OWNER}/${REPO}/actions/workflows/${workflow}/dispatches`,
    {
      method: "POST",
      headers: { ...headers(token), "Content-Type": "application/json" },
      body: JSON.stringify({ ref: BRANCH })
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
  workflow: WorkflowId
): Promise<unknown> {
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

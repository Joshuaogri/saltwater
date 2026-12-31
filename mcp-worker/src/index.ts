import { env as workerEnv } from "cloudflare:workers";
import {
  OAuthProvider,
  type OAuthHelpers
} from "@cloudflare/workers-oauth-provider";
import { McpServer } from "@modelcontextprotocol/server";
import { createMcpHandler } from "agents/mcp/server";
import { z } from "zod";
import { safeErrorDetails } from "./diagnostics.js";
import { dispatchWorkflow, getWorkflowRun, getWorkflowRuns, type ReadableWorkflowId, type WorkflowId } from "./github-actions.js";

interface Env {
  MCP_RESOURCE: string;
  MCP_BRIDGE_TOKEN: string;
  GITHUB_ACTIONS_TOKEN?: string;
  SALTWATER_LOGIN_PASSPHRASE: string;
  SALTWATER_PLAYER_ACCESS_KEY: string;
  OAUTH_KV: KVNamespace;
  OAUTH_PROVIDER: OAuthHelpers;
}

interface BootstrapResponse {
  ok?: boolean;
  active?: boolean;
  credential?: string;
}

interface CommandResponse {
  ok?: boolean;
  message?: string;
}

const API_BASE = "https://saltwater-player-api.vercel.app";
const MAX_COMMAND_LENGTH = 256;
const SESSION_COOKIE = "__Host-saltwater-session";
const SESSION_TTL_SECONDS = 900;
const LOGIN_WINDOW_SECONDS = 900;
const MAX_LOGIN_FAILURES = 5;
const PLAYER_USER_ID = "saltwater-player";
const REQUIRED_SCOPE = "saltwater:command";
const PRODUCTION_SCOPE = "saltwater:production-workflows";
const encoder = new TextEncoder();

function constantTimeEqual(left: string, right: string): boolean {
  let difference = left.length ^ right.length;
  const length = Math.max(left.length, right.length);
  for (let index = 0; index < length; index += 1) {
    difference |= (left.charCodeAt(index) || 0) ^ (right.charCodeAt(index) || 0);
  }
  return difference === 0;
}

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
}

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlDecode(value: string): Uint8Array {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(normalized + "=".repeat((4 - normalized.length % 4) % 4));
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

async function sessionKey(passphrase: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(passphrase),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

async function issueSessionCookie(passphrase: string): Promise<string> {
  const issuedAt = Math.floor(Date.now() / 1000);
  const nonce = base64UrlEncode(crypto.getRandomValues(new Uint8Array(18)));
  const payload = `${issuedAt}.${nonce}`;
  const signature = new Uint8Array(
    await crypto.subtle.sign("HMAC", await sessionKey(passphrase), encoder.encode(payload))
  );
  return `${SESSION_COOKIE}=${payload}.${base64UrlEncode(signature)}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=${SESSION_TTL_SECONDS}`;
}

function readCookie(request: Request, name: string): string | null {
  const cookies = request.headers.get("Cookie") ?? "";
  const prefix = `${name}=`;
  const item = cookies.split(";").map((part) => part.trim()).find((part) => part.startsWith(prefix));
  return item ? item.slice(prefix.length) : null;
}

async function hasLoginSession(request: Request, passphrase: string): Promise<boolean> {
  if (passphrase.length < 32) return false;
  const value = readCookie(request, SESSION_COOKIE);
  if (!value) return false;

  const parts = value.split(".");
  if (parts.length !== 3) return false;

  const issuedAt = Number(parts[0]);
  const now = Math.floor(Date.now() / 1000);
  if (!Number.isInteger(issuedAt) || issuedAt > now + 60 || now - issuedAt > SESSION_TTL_SECONDS) {
    return false;
  }

  try {
    return await crypto.subtle.verify(
      "HMAC",
      await sessionKey(passphrase),
      base64UrlDecode(parts[2]),
      encoder.encode(`${parts[0]}.${parts[1]}`)
    );
  } catch {
    return false;
  }
}

function safeAuthorizeReturnTo(value: string, request: Request): string | null {
  try {
    const target = new URL(value, request.url);
    if (
      target.origin !== new URL(request.url).origin ||
      target.pathname !== "/authorize" ||
      target.username ||
      target.password
    ) {
      return null;
    }
    return `${target.pathname}${target.search}`;
  } catch {
    return null;
  }
}

function loginPage(returnTo: string, message = ""): string {
  return `<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Saltwater sign in</title>
<style>
body{font:16px system-ui,sans-serif;max-width:440px;margin:10vh auto;padding:24px;line-height:1.5}
main{border:1px solid #ccc;border-radius:12px;padding:24px}
label{display:block;margin:18px 0 8px}
input{box-sizing:border-box;width:100%;padding:12px;font:inherit}
button{margin-top:18px;padding:11px 18px;font:inherit;cursor:pointer}
.error{color:#a21d1d}
</style></head>
<body><main><h1>Saltwater sign in</h1>
<p>Enter the private Saltwater access passphrase to continue.</p>
${message ? `<p class="error">${escapeHtml(message)}</p>` : ""}
<form method="post" action="/login">
<input type="hidden" name="returnTo" value="${escapeHtml(returnTo)}">
<label for="passphrase">Private passphrase</label>
<input id="passphrase" name="passphrase" type="password" autocomplete="current-password" required maxlength="1024">
<button type="submit">Continue</button>
</form></main></body></html>`;
}

function consentPage(
  details: {
    clientName: string;
    clientDomain?: string;
    redirectHost: string;
    redirectIsLoopback: boolean;
    scope: string[];
  },
  handle: string
): string {
  const clientName = escapeHtml(details.clientName);
  const publisher = details.clientDomain
    ? `Published by <strong>${escapeHtml(details.clientDomain)}</strong>.`
    : "This app registered itself; its publisher is not independently verified.";
  const scopes = Array.from(new Set([...details.scope, REQUIRED_SCOPE, PRODUCTION_SCOPE]))
    .map((scope) => `<label><input type="checkbox" name="scope" value="${escapeHtml(scope)}" checked> ${escapeHtml(scope)}</label>`)
    .join("<br>");
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Authorize Saltwater access</title>
<style>
body{font:16px system-ui,sans-serif;max-width:560px;margin:8vh auto;padding:24px;line-height:1.5}
main{border:1px solid #ccc;border-radius:12px;padding:24px}
button{padding:11px 18px;margin:18px 8px 0 0;font:inherit;cursor:pointer}
</style></head><body><main>
<h1>Authorize ${clientName}?</h1>
<p>${publisher}</p>
<p>Access will be sent to <strong>${escapeHtml(details.redirectHost)}</strong>.</p>
${details.redirectIsLoopback ? "<p><strong>This sends access to an app on your computer. Continue only if you just started this sign-in.</strong></p>" : ""}
<p>This grants the app access to Saltwater player commands and the separate production-workflow administration permission. Approve only if you intend to authorize both capabilities.</p>
<form method="post" action="/authorize">
<input type="hidden" name="handle" value="${escapeHtml(handle)}">
${scopes}
<button type="submit" name="decision" value="approve">Allow access</button>
<button type="submit" name="decision" value="deny">Deny</button>
</form></main></body></html>`;
}

async function digestHex(value: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function handleLogin(request: Request, env: Env): Promise<Response> {
  const origin = request.headers.get("Origin");
  if (origin && origin !== new URL(request.url).origin) {
    return new Response("Forbidden", { status: 403, headers: { "Cache-Control": "no-store" } });
  }

  const form = await request.formData();
  const returnTo = safeAuthorizeReturnTo(String(form.get("returnTo") ?? ""), request);
  const supplied = String(form.get("passphrase") ?? "");
  if (!returnTo || !env.SALTWATER_LOGIN_PASSPHRASE || env.SALTWATER_LOGIN_PASSPHRASE.length < 32) {
    return new Response("Sign-in is not configured correctly.", { status: 503 });
  }

  const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
  const rateKey = `saltwater-login-fail:${await digestHex(ip)}`;
  const failures = Number(await env.OAUTH_KV.get(rateKey) ?? "0");
  if (failures >= MAX_LOGIN_FAILURES) {
    return new Response("Too many failed attempts. Try again in 15 minutes.", {
      status: 429,
      headers: { "Cache-Control": "no-store", "Retry-After": String(LOGIN_WINDOW_SECONDS) }
    });
  }

  if (
    supplied.length === 0 ||
    supplied.length > 1024 ||
    !constantTimeEqual(supplied, env.SALTWATER_LOGIN_PASSPHRASE)
  ) {
    await env.OAUTH_KV.put(rateKey, String(failures + 1), { expirationTtl: LOGIN_WINDOW_SECONDS });
    return new Response(loginPage(returnTo, "The passphrase was not accepted."), {
      status: 401,
      headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" }
    });
  }

  await env.OAUTH_KV.delete(rateKey);
  return new Response(null, {
    status: 303,
    headers: {
      Location: returnTo,
      "Set-Cookie": await issueSessionCookie(env.SALTWATER_LOGIN_PASSPHRASE),
      "Cache-Control": "no-store"
    }
  });
}

async function handleAuthorization(request: Request, env: Env): Promise<Response> {
  const oauth = env.OAUTH_PROVIDER;

  if (request.method === "GET") {
    const authRequest = await oauth.parseAuthRequest(request);
    if (!await hasLoginSession(request, env.SALTWATER_LOGIN_PASSPHRASE ?? "")) {
      const url = new URL(request.url);
      const returnTo = `${url.pathname}${url.search}`;
      return new Response(loginPage(returnTo), {
        headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" }
      });
    }

    const details = await oauth.describeConsent(authRequest);
    const consent = await oauth.beginConsent(authRequest);
    consent.headers.set("Content-Type", "text/html; charset=utf-8");
    consent.headers.set("Cache-Control", "no-store");
    return new Response(consentPage(details, consent.handle), { headers: consent.headers });
  }

  if (request.method === "POST") {
    if (!await hasLoginSession(request, env.SALTWATER_LOGIN_PASSPHRASE ?? "")) {
      return new Response("Sign-in required.", { status: 401, headers: { "Cache-Control": "no-store" } });
    }
    const origin = request.headers.get("Origin");
    if (origin && origin !== new URL(request.url).origin) {
      return new Response("Forbidden", { status: 403, headers: { "Cache-Control": "no-store" } });
    }

    const form = await request.formData();
    const handle = String(form.get("handle") ?? "");
    if (!handle) return new Response("Authorization request expired. Start again.", { status: 400 });

    if (form.get("decision") !== "approve") {
      const denied = await oauth.denyConsent(request, handle);
      return new Response(null, { status: 302, headers: denied.headers });
    }

    const scopes = form.getAll("scope").map(String);
    if (!scopes.includes(REQUIRED_SCOPE) || !scopes.includes(PRODUCTION_SCOPE)) {
      return new Response("Saltwater command and production-workflow permissions are both required for this connected administration bridge. Start authorization again and approve both permissions.", {
        status: 400,
        headers: { "Cache-Control": "no-store" }
      });
    }

    const approved = await oauth.approveConsent(request, handle, { scope: scopes });
    const { redirectTo } = await oauth.completeAuthorization({
      request: approved.request,
      userId: PLAYER_USER_ID,
      metadata: { label: "Saltwater Player Access" },
      scope: approved.request.scope,
      props: { userId: PLAYER_USER_ID }
    });
    approved.headers.set("Location", redirectTo);
    return new Response(null, { status: 302, headers: approved.headers });
  }

  return new Response("Method not allowed", {
    status: 405,
    headers: { Allow: "GET, POST", "Cache-Control": "no-store" }
  });
}

async function executeSaltwaterCommand(
  env: Env,
  commandText: string
): Promise<string> {
  if (
    typeof commandText !== "string" ||
    commandText.trim().length === 0 ||
    commandText.length > MAX_COMMAND_LENGTH
  ) {
    return "Command rejected: enter one valid Saltwater command (maximum 256 characters).";
  }

  if (!env.SALTWATER_PLAYER_ACCESS_KEY) {
    return "Saltwater command service is not configured.";
  }

  let stage = "bootstrap_fetch";
  try {
    const bootstrapResponse = await fetch(`${API_BASE}/api/player/bootstrap`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ access_key: env.SALTWATER_PLAYER_ACCESS_KEY }),
      redirect: "error"
    });

    if (!bootstrapResponse.ok) {
      const requestId = bootstrapResponse.headers.get("x-vercel-id") ?? "";
      console.error("Saltwater bootstrap rejected", {
        status: bootstrapResponse.status,
        requestId: requestId.slice(0, 100)
      });
      return `Saltwater sign-in failed at bootstrap (HTTP ${bootstrapResponse.status}).`;
    }

    stage = "bootstrap_json";
    const bootstrap = await bootstrapResponse.json() as BootstrapResponse;
    if (
      bootstrap.ok !== true ||
      typeof bootstrap.credential !== "string" ||
      bootstrap.credential.length === 0 ||
      bootstrap.credential.length > 512
    ) {
      return "Saltwater could not issue a player session.";
    }

    stage = "command_fetch";
    const commandResponse = await fetch(`${API_BASE}/api/player/command`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${bootstrap.credential}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({ command_text: commandText }),
      redirect: "error"
    });

    if (!commandResponse.ok) {
      return "Saltwater command service is temporarily unavailable.";
    }

    stage = "command_json";
    const result = await commandResponse.json() as CommandResponse;
    const message = typeof result.message === "string"
      ? result.message.slice(0, 2000)
      : "No command response was returned.";

    return result.ok === true
      ? `Saltwater: ${message}`
      : `Command rejected: ${message}`;
  } catch (error) {
    const details = safeErrorDetails(error, env.SALTWATER_PLAYER_ACCESS_KEY);
    console.error("Saltwater upstream request failed", {
      stage,
      errorName: details.errorName,
      errorMessage: details.errorMessage
    });
    return `Saltwater connection failed at ${stage}. Retry once; if it repeats, inspect the Worker invocation log.`;
  }
}

function createSaltwaterMcpServer(env: Env): McpServer {
  const server = new McpServer({
    name: "Saltwater Player Bridge",
    version: "1.0.0"
  });

  server.registerTool(
    "saltwater_command",
    {
      description:
        "Execute one command in the existing Saltwater single-player police simulation. " +
        "Uses the configured player identity and the existing Saltwater API authorization and audit controls. " +
        "Use the command syntax supported by Saltwater. Maximum 256 characters.",
      inputSchema: {
        command_text: z.string().min(1).max(MAX_COMMAND_LENGTH)
      }
    },
    async ({ command_text }) => ({
      content: [{
        type: "text",
        text: await executeSaltwaterCommand(env, command_text)
      }]
    })
  );

  server.registerTool(
    "saltwater_dispatch_workflow",
    {
      description:
        "Dispatch one explicitly allowlisted BP workflow in Joshuaogri/saltwater on main. Read-only production preflights may be dispatched with a reference; production writes require separate explicit approval and guarded checksum, target, and database-size inputs. Arbitrary workflow names are rejected.",
      inputSchema: {
        workflow: z.enum(["bp08-production-install.yml", "bp08-production-materialise.yml", "bp04-production-typed-import.yml", "bp34-production-preflight.yml", "bp41-production-preflight.yml", "bp41-production-install.yml", "neon-production-migration-apply.yml", "bp03-bp33-production-neon-install.yml", "bp04-game-runtime-archive-only.yml"]),
        confirmation: z.enum([
          "DISPATCH_BP08_PRODUCTION_INSTALL",
          "DISPATCH_BP08_PRODUCTION_MATERIALISE",
          "DISPATCH_BP04_PRODUCTION_TYPED_IMPORT",
          "RUN_BP34_PRODUCTION_PREFLIGHT",
          "RUN_BP41_PRODUCTION_PREFLIGHT",
          "DISPATCH_BP41_PRODUCTION_INSTALL",
          "RUN_NEON_PRODUCTION_MIGRATION",
          "DISPATCH_BP03_BP33_PRODUCTION_INSTALL",
          "DISPATCH_BP04_GAME_RUNTIME_ARCHIVE_ONLY",
        ]),
        approval_reference: z.string().min(1).max(120).optional(),
        expected_database_bytes: z.string().regex(/^\d{1,15}$/).optional(),
        max_growth_bytes: z.string().regex(/^\d{1,15}$/).optional(),
        mode: z.enum(["preflight", "apply"]).optional(),
        through_version: z.literal("29").optional(),
        expected_plan_sha256: z.string().regex(/^[a-f0-9]{64}$/).optional(),
        expected_branch_id: z.string().optional()
      }
    },
    async ({ workflow, confirmation, approval_reference, expected_database_bytes, max_growth_bytes, mode, through_version, expected_plan_sha256, expected_branch_id }) => {
      try {
        const result = await dispatchWorkflow(env.GITHUB_ACTIONS_TOKEN, workflow as WorkflowId, confirmation, approval_reference, expected_database_bytes, max_growth_bytes, mode, through_version, expected_plan_sha256, expected_branch_id);
        return { content: [{ type: "text", text: JSON.stringify(result) }] };
      } catch (error) {
        return { content: [{ type: "text", text: error instanceof Error ? error.message : "Workflow dispatch failed." }], isError: true };
      }
    }
  );

  server.registerTool(
    "saltwater_workflow_runs",
    {
      description: "List the five most recent runs on main for an allowlisted BP workflow, including disposable validation and production installation. Read-only.",
      inputSchema: {
        workflow: z.enum([
          "bp08-production-install.yml",
          "bp08-production-materialise.yml",
          "bp04-production-typed-import.yml",
          "bp34-production-preflight.yml",
          "bp34-bp36-production-install.yml",
          "bp33-production-neon-install.yml",
          "bp33-production-read-only-verify.yml",
          "bp33-owner-disposable.yml",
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
          "bp41-production-install.yml",
          "bp27-production-install.yml",
          "bp05-production-neon-install.yml",
          "bp30-bp26-custody-authority-neon-install.yml",
          "neon-production-migration-apply.yml",
          "bp03-bp33-production-neon-install.yml",
          "bp04-game-runtime-archive-only.yml"
        ])
      }
    },
    async ({ workflow }) => {
      try {
        const result = await getWorkflowRuns(env.GITHUB_ACTIONS_TOKEN, workflow as ReadableWorkflowId);
        return { content: [{ type: "text", text: JSON.stringify(result) }] };
      } catch (error) {
        return { content: [{ type: "text", text: error instanceof Error ? error.message : "Workflow lookup failed." }], isError: true };
      }
    }
  );

  server.registerTool(
    "saltwater_workflow_run_status",
    {
      description: "Read the status and conclusion of a GitHub Actions run in Joshuaogri/saltwater. Read-only.",
      inputSchema: { run_id: z.number().int().positive() }
    },
    async ({ run_id }) => {
      try {
        const result = await getWorkflowRun(env.GITHUB_ACTIONS_TOKEN, run_id);
        return { content: [{ type: "text", text: JSON.stringify(result) }] };
      } catch (error) {
        return { content: [{ type: "text", text: error instanceof Error ? error.message : "Workflow status lookup failed." }], isError: true };
      }
    }
  );

  return server;
}

const oauthProvider = new OAuthProvider<Env>({
  authorizeEndpoint: "/authorize",
  tokenEndpoint: "/oauth/token",
  clientRegistrationEndpoint: "/oauth/register",
  apiRoute: "/mcp",
  apiHandler: {
    fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
      const handler = createMcpHandler(
        () => createSaltwaterMcpServer(env),
        {
          route: "/mcp",
          allowedOriginHostnames: ["chatgpt.com", "chat.openai.com"]
        }
      );
      return handler(request, env, ctx);
    }
  },
  defaultHandler: {
    async fetch(request: Request, env: Env): Promise<Response> {
      const url = new URL(request.url);
      if (url.pathname === "/healthz" && request.method === "GET") {
        return Response.json(
          { ok: true, service: "saltwater-mcp-bridge" },
          { headers: { "Cache-Control": "no-store" } }
        );
      }
      if (url.pathname === "/authorize") return handleAuthorization(request, env);
      if (url.pathname === "/login" && request.method === "POST") return handleLogin(request, env);
      return new Response("Not found", { status: 404 });
    }
  },
  scopesSupported: [REQUIRED_SCOPE, PRODUCTION_SCOPE],
  requiredScopes: [REQUIRED_SCOPE, PRODUCTION_SCOPE],
  accessTokenTTL: 3600,
  refreshTokenTTL: 30 * 24 * 60 * 60,
  resourceMetadata: { resource: (workerEnv as unknown as Env).MCP_RESOURCE },
  // Keep the previous private bearer credential working during the OAuth migration.
  resolveExternalToken: async ({ token, env }) => {
    const expectedToken = env.MCP_BRIDGE_TOKEN || "";
    if (
      expectedToken.length < 32 ||
      !token ||
      !constantTimeEqual(token, expectedToken)
    ) {
      return null;
    }
    return {
      props: { userId: PLAYER_USER_ID },
      audience: env.MCP_RESOURCE
    };
  }
});

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const requestOrigin = new URL(request.url).origin;
    const resourceOrigin = new URL(env.MCP_RESOURCE).origin;
    if (requestOrigin !== resourceOrigin) {
      return Promise.resolve(new Response(
        "MCP_RESOURCE does not match this Worker origin. Update MCP_RESOURCE and redeploy.",
        { status: 500, headers: { "Cache-Control": "no-store" } }
      ));
    }
    return oauthProvider.fetch(request, env, ctx);
  }
} satisfies ExportedHandler<Env>;

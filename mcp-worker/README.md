# Saltwater MCP bridge

This Worker exposes the authenticated `saltwater_command` tool plus a restricted GitHub Actions controller. Workflow dispatch is limited to the explicitly enumerated allowlist in `src/github-actions.ts`; arbitrary workflow names are rejected.

## Architecture

ChatGPT → Cloudflare Worker → existing Saltwater Player API; GitHub Actions operations are sent only to allowlisted repository workflows.

The Worker does not connect to Neon, create schemas, run migrations, or implement game logic. It bootstraps the configured player through the existing API, then submits the command through the existing authenticated player command endpoint.

## Cloudflare Worker configuration

Set `MCP_RESOURCE` in `wrangler.jsonc` to the exact public MCP URL:

`https://saltwater.ogrijoshua.workers.dev/mcp`

Bind the existing Cloudflare KV namespace as `OAUTH_KV`. The Worker uses it for OAuth grants/tokens and short-lived failed-login counters.

Configure credentials as encrypted Worker secrets. Never commit them or place them in source files. Keep the login passphrase, player API key and legacy bridge token separate.

## OAuth flow

1. The MCP client discovers the Worker OAuth metadata and registers through `/oauth/register`.
2. The browser opens `/authorize` and the user signs in with the private passphrase.
3. A short-lived signed, HttpOnly, Secure, SameSite=Lax session cookie is issued.
4. The user reviews the requesting client's identity, redirect hostname and requested permission, then explicitly approves or denies access.
5. The provider issues resource-bound OAuth access and refresh tokens. MCP requests to `/mcp` are validated by the OAuth provider.
6. The existing `saltwater_command` tool continues to use the existing Player API bootstrap and command endpoints.

Failed passphrase attempts are counted per Cloudflare client IP in KV, with a 15-minute window and a five-failure threshold. KV counters are best-effort rate limiting; the passphrase should remain high entropy.

## Endpoints

- MCP: `https://saltwater.ogrijoshua.workers.dev/mcp`
- Health: `https://saltwater.ogrijoshua.workers.dev/healthz`
- Authorization: `/authorize`
- Token: `/oauth/token`
- Client registration: `/oauth/register`

The health endpoint reveals only Worker availability and does not test or expose the upstream API.

## Workflow controls

- `saltwater_dispatch_workflow` accepts only workflows explicitly listed in the MCP tool schema and dispatcher allowlist.
- `neon-production-migration-apply.yml` is allowlisted for BP03 migration 0028 only. Its preflight mode is read-only; apply mode requires the exact reviewed plan hash, database-size baseline, growth budget, and matching `APPROVED:<plan-hash>` reference.
- This dispatcher guard does not authorize migration 0029, population imports, or any other production write.
- `saltwater_workflow_runs` exposes read-only run history only for workflows in its own allowlist.
- The Worker deployment workflow has a separate deployment gate. The no-database-provisioning deployment path deploys the existing Worker configuration and does not create or alter Neon resources.

## Limits and behaviour

- `saltwater_command` executes player commands through the existing API.
- Player commands are limited to 256 characters and remain subject to the existing Saltwater API authorization and audit controls.
- Upstream credentials and session tokens are never returned to the MCP client.
- No scheduled keep-alive requests are used.


## BP04 game-runtime archive controller

The controller allowlists `bp04-game-runtime-archive-only.yml` for the dedicated game-runtime branch only. Dispatch is pinned to the reviewed database byte baseline, exact branch ID, archive package workflow and explicit approval reference. It installs the BP04 migration stream and compressed archives only; typed property/business rows remain prohibited.

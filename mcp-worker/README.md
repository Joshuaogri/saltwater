# Saltwater MCP bridge

This Worker exposes the authenticated `saltwater_command` tool plus a restricted GitHub Actions controller. BP08 and BP04 workflows are dispatchable; BP27 production installation history is available read-only because BP27 is already installed and its installation workflow is push-triggered.

## Architecture

ChatGPT → Cloudflare Worker → existing Saltwater Player API; GitHub Actions operations are sent only to the allowlisted repository workflows.

The Worker does not connect to Neon, create schemas, run migrations, or implement game logic. It bootstraps the configured player through the existing API, then submits the command through the existing authenticated player command endpoint.

## Cloudflare Worker configuration

Set `MCP_RESOURCE` in `wrangler.jsonc` to the exact public MCP URL:

`https://saltwater.ogrijoshua.workers.dev/mcp`

Bind the existing Cloudflare KV namespace as `OAUTH_KV`. The Worker uses it for OAuth grants/tokens and short-lived failed-login counters.

Configure these as encrypted Worker secrets. Never commit them or place them in source files:

- `SALTWATER_LOGIN_PASSPHRASE`: a unique, high-entropy private passphrase of at least 32 characters. It is used only for the browser sign-in and signing short-lived login cookies.
- `SALTWATER_PLAYER_ACCESS_KEY`: the existing player access key already configured on the Render Player API.
- `MCP_BRIDGE_TOKEN`: the previous private bearer credential, retained temporarily for compatibility with an existing client during OAuth migration. It must be a separate random value of at least 32 characters.\n- `GITHUB_ACTIONS_TOKEN`: a fine-grained GitHub token limited to the `Joshuaogri/saltwater` repository, with Actions read/write permission. Store it only as an encrypted Cloudflare Worker secret; never commit it, expose it to MCP clients, or paste it into chat. Use a short expiry and rotate it when needed.

The login passphrase, player API key and legacy bridge token serve different purposes. Do not reuse them.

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

## Limits and behaviour

- `saltwater_command` executes player commands through the existing API.
- `saltwater_dispatch_workflow` dispatches only the explicitly allowlisted BP08 and BP04 workflows.
- `saltwater_workflow_runs` exposes read-only run history for BP08, BP04 and BP27.
- BP27 production installation is complete: global migration 0023 and BP42 migration 0018 are installed in Neon production. BP27 run history is read-only to prevent accidental reapplication.
- Player commands are limited to 256 characters and remain subject to the existing Saltwater API authorization and audit controls.
- Upstream credentials and session tokens are never returned to the MCP client.
- The first command can be slower if the free Render API has spun down and needs to wake.
- No scheduled keep-alive requests are used.
- Render and Neon are not modified by this Worker integration.

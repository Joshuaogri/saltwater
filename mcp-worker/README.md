# Saltwater MCP bridge

This Worker exposes one authenticated MCP tool, `saltwater_command`, and forwards commands to the existing Saltwater Player API.

## Architecture

ChatGPT → Cloudflare Worker → existing Render Player API → existing Saltwater runtime and Neon database.

The Worker does not connect to Neon, create schemas, run migrations, or implement game logic. It bootstraps the configured player through the existing API, then submits the command through the existing authenticated player command endpoint.

## Cloudflare Worker secrets

Configure these as encrypted Worker secrets. Never commit them or place them in source files:

- `MCP_BRIDGE_TOKEN`: a separate random bearer token for the ChatGPT-to-Worker connection. Use at least 32 characters.
- `SALTWATER_PLAYER_ACCESS_KEY`: the existing player access key already configured on the Render Player API.

The two values serve different purposes. Do not reuse the same token.

## Deploy from GitHub

Connect repository `Joshuaogri/saltwater` to Cloudflare Workers Builds and set the Worker root directory to `mcp-worker`. Keep the production branch set to `main`. Cloudflare detects `wrangler.jsonc` and deploys the Worker from this directory.

After the first deployment, add both encrypted secrets in the Worker Settings → Variables and Secrets page, then redeploy.

## Endpoints

- MCP: `https://<worker-name>.<account-subdomain>.workers.dev/mcp`
- Health: `https://<worker-name>.<account-subdomain>.workers.dev/healthz`

The MCP endpoint requires `Authorization: Bearer <MCP_BRIDGE_TOKEN>`. The health endpoint reveals only Worker availability and does not test or expose the upstream API.

## Limits and behaviour

- One tool: `saltwater_command`.
- Commands are limited to 256 characters and remain subject to the existing Saltwater API authorization and audit controls.
- Upstream credentials and session tokens are never returned to the MCP client.
- The first command can be slower if the free Render API has spun down and needs to wake.
- No scheduled keep-alive requests are used.

<!-- Cloudflare rebuild trigger: 2026-12-13 -->

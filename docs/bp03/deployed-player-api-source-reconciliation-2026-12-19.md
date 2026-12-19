# BP03 deployed player API source and runtime identity check — 2026-12-19

## Result

The exact source revision currently deployed behind the production player API alias is **not established by repository evidence**. Do not use the BP03 development branch's newer runtime SQL references as the basis for production grants or migration decisions.

This review was read-only. No production Neon data, schema, migration ledger, role grant, Vercel deployment, or Render resource was changed or accessed.

## Confirmed repository architecture

### MCP bridge

- `mcp-worker/src/index.ts` defines the Cloudflare Worker MCP bridge.
- It sends bootstrap requests to `https://saltwater-player-api.vercel.app/api/player/bootstrap` and command requests to `https://saltwater-player-api.vercel.app/api/player/command`.
- The Worker has no direct PostgreSQL connection in this request path. It does not select the Neon role or issue SQL.
- `mcp-worker/wrangler.jsonc` identifies the Worker resource as `https://saltwater.ogrijoshua.workers.dev/mcp`.
- `mcp-worker/HYPERDRIVE_SETUP.md` explicitly says the TypeScript PostgreSQL executor is not wired into the live MCP request path and that the Python player API remains active until parity and cutover checks are complete.

### Python player API source

- `api/server.py` defines the FastAPI player API, creates PostgreSQL connections from `SALTWATER_RUNTIME_DATABASE_URL`, and handles both `POST /api/player/bootstrap` and `POST /api/player/command`.
- Bootstrap checks the configured player access key, resolves `sw_player.identity_binding`, and either activates the player or issues a session.
- Command requests pass through `TrustedPlayerHostAdapter` and `PostgresPlayerCommandRuntime`.
- `runtime/player_command_runtime.py` resolves player identity and career data from `sw_player`, `sw_auth`, and `sw_police`, then builds the authorized command application.
- Session issuance in `runtime/postgres_sessions.py` reads `sw_auth.principal` and `sw_auth.policy_version`, then inserts `sw_auth.session`.
- `runtime/player_activation.py` calls `sw_player.bind_accepted_identity` when the player binding is absent.
- The command application dispatches a large catalogue of domain services; the exact set of SQL writes reachable from the deployed runtime cannot be inferred from the bridge alone.

### Deployment-source conflict

The repository contains contradictory historical deployment descriptions:

- The current Worker source calls the Vercel alias.
- `mcp-worker/README.md` and `docs/deployment/PLAYER-API-RENDER.md` describe a Render-hosted Python API.
- `api/player/bootstrap.py` and `api/player/command.py` are explicitly retired fail-closed adapters returning HTTP 410; they are not the active FastAPI implementation.
- `api/server.py` contains the corresponding active FastAPI routes.
- The checked-in `saltwater-mcp-bridge.yml` workflow tests `api/server.py`; it does not deploy it.
- The checked-in `saltwater-cloudflare-mcp.yml` workflow deploys the Worker to Cloudflare from `main`; it does not deploy the Python API.
- The repository root has no Vercel deployment configuration in the inspected branch tree. The Render deployment manifest exists, but Render is prohibited by the operator's standing instruction.

Therefore, this branch does not prove which commit, platform build, or Python entrypoint currently serves the Vercel player API alias.

## Consequence for BP03

The production privilege audit remains valid as a snapshot of the live `saltwater_runtime_app` role's grants. It is **not yet a safe basis for removing or adding grants**, because the exact deployed API revision and its complete reachable SQL write set have not been tied to production.

The following are required before a production privilege diff can be approved:

1. Establish the exact deployed API artifact/revision and entrypoint using read-only deployment metadata, without triggering a build or deployment.
2. Match that artifact to an immutable repository commit.
3. Trace its command router and all reachable database adapters to exact relations and functions.
4. Compare those requirements with the captured production grants and ownership.
5. Prepare a least-privilege diff for review; do not apply it without explicit production authorization.

## Cost and safety boundary

- No Vercel API, deployment, build, usage, or project operation was performed. The operator's authorization gate remains in force.
- No Render operation was performed. Render remains prohibited.
- No production Neon write, migration, import, role change, or schema change was performed.
- GitHub source inspection and documentation only.

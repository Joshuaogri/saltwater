# Saltwater player runtime host contract

**Version:** 1.2  
**Package:** PKG-006  
**Status:** Existing runtime, host adapter, WSGI transport, Vercel Python command route and single-player session bootstrap are implemented in source. The Vercel deployment is not yet live because the project has reached its deployment API quota; end-to-end verification remains pending.

## Trust boundary

The host authenticates its own user/session and constructs a TrustedHostContext in server-side code. It passes that context separately from the model-controlled request. Never accept a serialized TrustedHostContext, host-session reference, Saltwater credential, principal ID, player ID, person ID, role, permission, career or profile from model/tool arguments.

A trusted HostCredentialProvider resolves the host context to the opaque Saltwater game-session credential. The credential remains inside the server process and is passed only to PostgresPlayerCommandRuntime.execute(credential, command_text) through TrustedPlayerHostAdapter. Do not log it, return it, place it in tool output, or include it in exception text.

## Model-visible request

The request has exactly these fields:

| Field | Type | Rule |
|---|---|---|
| command_text | string | One allowlisted command, or `workspace` plus one exact workspace ID; no other arguments or scripts |
| request_reference | string or null | Optional opaque correlation value, 1–128 nonblank characters |

The transport accepts commands recognised by the canonical `runtime.player_commands.parse_player_command` catalogue, except `bingo` (hidden-truth reveal). The parser enforces each command's argument grammar; multiple commands and unknown commands are rejected. The argument-bearing `workspace <id>` form is additionally limited to one exact stable ID: home, operations, cases, people, evidence-scenes, department, legal-custody, resources-finance, reports-notifications or system-status. PKG-005 remains responsible for authorization on every command.

No identity, credential, database, role, permission, session or profile fields are accepted. bingo is not a command and this adapter does not expose a hidden-truth operation.

## Trusted host-side inputs

- TrustedHostContext: constructed by trusted host middleware, contains an opaque host-session reference and an aware expiry time. It is never model-visible.
- HostCredentialProvider.resolve(context): resolves the trusted context to the opaque game-session credential or returns no credential.
- PostgresPlayerCommandRuntime: the only execution capability. It re-verifies the session, resolves the immutable player/person binding, enforces explicit grants and records durable authorization audit through PKG-005.

The adapter cannot issue/revoke sessions, activate players, create identities, grant permissions, access PostgreSQL directly or invoke domain services.

## Response

The response contains only:
- ok: boolean command outcome
- message: command result or a safe generic error

Generic failures:
- Access denied. for missing/expired/unresolved trusted context or credential
- Invalid command. for malformed, multi-command, argument-bearing or unsupported input
- Command unavailable. for provider/runtime failure or unsafe result

No provider exception, SQL detail, session/principal identifier or raw credential is returned. If a result unexpectedly contains the credential, the adapter replaces it with a generic failure.

## Execution sequence

1. Trusted host middleware authenticates the host session and creates TrustedHostContext.
2. The model submits only command_text and optional request_reference.
3. The host invokes TrustedPlayerHostAdapter.execute(context, request); it does not serialize context into model input.
4. The WSGI transport validates the JSON shape and canonical single-command grammar (excluding bingo); the adapter validates trusted context expiry.
5. The injected credential provider resolves the game-session credential.
6. The adapter invokes only PostgresPlayerCommandRuntime.execute(credential, command_text).
7. PKG-005 re-verifies the credential and re-evaluates explicit grants. Revocation is therefore effective on the next command.
8. The host returns the safe command response to the player.

## Failure and operational rules

- Fail closed: absent, expired, invalid or unresolved host context never dispatches a command.
- Fail closed: provider errors and runtime exceptions produce generic responses.
- Do not retry a command automatically after an ambiguous runtime failure; commands may be state-changing.
- Do not treat request_reference as an idempotency key unless a future transport package explicitly defines durable deduplication.
- Do not bypass the PKG-005 runtime for reads or writes.
- Simulation time and pause/player-presence rules remain owned by the runtime kernel.
- `runtime.player_http.create_player_command_wsgi_app(adapter, trusted_context_resolver)` exposes the same-origin `POST /api/player/command` WSGI route. The resolver must authenticate the host's existing server-side session and construct TrustedHostContext; it must ignore browser-supplied identity fields.
- The website posts only `command_text` to that route with same-origin cookies. It never receives a game credential.
- The WSGI factory is transport code, not a deployed service. The hosting application must inject the existing HostCredentialProvider and PostgresPlayerCommandRuntime into TrustedPlayerHostAdapter, mount the WSGI app at `/api/player/command`, and provide its existing trusted session resolver. Until that host wiring exists, the browser console correctly reports the bridge as unavailable.
- No new database, public identity system, MCP server, ChatGPT app/plugin, OAuth integration, provider-specific identity mapping or production secret store is introduced.

## Vercel single-player host integration

The Vercel project is configured with SSO protection for all deployment routes. SSO is an outer access gate, not a player identity provider; Saltwater still verifies its own opaque game session in PostgreSQL. This is a single-player game, so the host resolves the one configured player rather than creating public accounts.

- `api/player/bootstrap.py` exposes same-origin `POST /api/player/bootstrap`. It checks the request Origin, verifies an existing game cookie, and otherwise issues a new game session through the existing `PostgresSessionLifecycle` or `PostgresPlayerActivationService`.
- The bootstrap response sets `saltwater_session` as Secure, HttpOnly, SameSite=Strict, Path=/, with a 12-hour lifetime. The raw credential is never returned in JSON or made available to browser JavaScript.
- `api/player/command.py` exposes same-origin `POST /api/player/command` and mounts the existing WSGI transport. It reads the HttpOnly cookie server-side, constructs `TrustedHostContext`, resolves the credential through the existing host adapter, and lets PKG-005 verify the persisted session and permissions for every command.
- The model/browser request body remains limited to `command_text` and optional `request_reference`; identity and credentials are not accepted in command JSON.
- Vercel environment variables: `SALTWATER_RUNTIME_DATABASE_URL` points to the isolated `saltwater-game-runtime` Neon branch; `SALTWATER_DATABASE_URL` remains the existing read-only website connection. Player/principal IDs are server configuration, not browser inputs.
- The runtime branch contains the approved 0040–0044 runtime, authorization, recruit and identity schema, plus the player-grant lookup migration. The initial player career is bound to its canonical person. Production Neon has not been modified.
- The host handlers are committed to `main`, but are not live until a Vercel deployment succeeds. The current deployment request was rejected by Vercel's daily deployment API quota. No browser session cookie has been issued yet.

## Machine-readable tool contract

The companion player-command-tool.schema.json describes only model-controlled request and model-visible response fields. Trusted context and credentials are deliberately absent.

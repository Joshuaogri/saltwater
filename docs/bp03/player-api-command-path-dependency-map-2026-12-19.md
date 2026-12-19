# BP03 player API command-path dependency map — 2026-12-19

## Scope and limitation

Read-only source inspection of `api/server.py`, `runtime/application.py`, `runtime/player_command_runtime.py`, and the directly composed persistence/security adapters on branch `bp03-clean-schema-integration`.

This maps the repository's current Python player API composition. It does **not** prove that this exact branch or commit is deployed behind the Vercel player API alias. No live API, Vercel, Render, or production database endpoint was contacted.

## Confirmed connection and command path

1. `api/server.py::_connect()` opens psycopg connections using `SALTWATER_RUNTIME_DATABASE_URL`.
2. `POST /api/player/bootstrap` checks the configured access key, reads `sw_player.identity_binding`, and issues a session. If no binding exists, it calls `PostgresPlayerActivationService`.
3. `POST /api/player/command` accepts a bearer credential and sends the command through `TrustedPlayerHostAdapter`.
4. `PostgresPlayerCommandRuntime.execute()` verifies the session, resolves the immutable player identity/career context, composes `create_postgres_player_application()`, binds the authorization gateway, and dispatches the command.
5. The composition root injects the same connection factory into many domain adapters. A successful startup/composition does not mean all of their SQL paths are exercised by every command.

## Directly confirmed identity and security SQL

| Adapter | SQL objects referenced |
|---|---|
| `PostgresPlayerContextResolver` | `sw_player.identity_binding`, `sw_auth.principal`, `sw_player.profile`, `sw_police.career_episode`, `sw_police.personnel` |
| `PostgresSessionLifecycle` | `sw_auth.principal`, `sw_auth.policy_version`, `sw_auth.session` |
| `PostgresPlayerActivationService` | `sw_player.bind_accepted_identity(...)` |
| `PostgresSessionVerifier` | `sw_auth.session`, `sw_auth.principal`, `sw_auth.policy_version`, `sw_auth.principal_role`, `sw_auth.audit`, `sw_auth.matching_permission_grants(...)`, `sw_police.personnel_service_current` |
| `PostgresGrantProvider` | `sw_auth.matching_permission_grants(...)` |
| `PostgresRecordStore` | `sw_core.canonical_record`, `sw_core.canonical_record_event` |
| `PostgresRuntimeStore` | `sw_runtime.state`, `sw_core.event_type`, `sw_core.simulation_event`, `sw_bp03.person_movement` |
| BP02 road travel | `sw_bp03.person_movement`, `sw_core.simulation_event` |

These are source references, not a final grant list. Some operations are function-mediated and the function's own SQL dependencies must be included in the dependency graph.

## Composition-root breadth

`runtime/application.py::create_postgres_player_application()` composes substantially more than identity and command parsing. The source imports and wires persistence adapters for:

- runtime state, simulation events, temporal clock, scheduling and event work;
- recruitment, academy intake/appointments and personnel records;
- chief selection, appointments, terms, succession and mandatory retirement;
- BP02 road navigation/travel and patrol route feasibility;
- BP10 field activity, patrol route execution and NPC patrol actions;
- BP11 dispatch, communications, dispatch lifecycle and recovery;
- BP12 incident supervision, decisions and operational handovers;
- BP15 case ownership and BP16 investigation/specialist/NPC task workflows;
- BP19 interviews and BP20 surveillance;
- BP30 authority resolution, BP36 authorization, BP38 canonical records and BP41 mailbox;
- BP33 civilian employment and rosters, conditionally enabled only when separate read/command connection factories are supplied.

The full set of relation/function requirements must be generated from the exact deployed application revision and every reachable adapter. The composition list alone is not sufficient to justify broad database grants.

## Critical comparison with production

The production catalog snapshot previously captured for the live branch does not contain `sw_bp03`, `sw_hr`, or `sw_property`. This development branch's command path now references `sw_bp03.person`, `sw_bp03.person_movement`, and other BP03 objects. The earlier source review also found BP33 adapters using `sw_hr` and `sw_property`.

Therefore the current development runtime cannot be assumed compatible with the production schema snapshot. Do not grant access to missing schemas or apply migrations merely to make this source work. First establish which runtime/API artifact is actually deployed and whether it is meant to target the legacy or canonical schema.

## Privilege-remediation decision

No privilege changes are recommended or applied in this step.

The existing production privilege capture remains a snapshot of the current `saltwater_runtime_app` grants, not a proven least-privilege target. In particular, do not revoke the existing legacy write grants until the deployed API revision, all command paths, database function dependencies, and any separate runtime/worker roles are tied to immutable source revisions.

## Next required evidence

1. Read-only identification of the deployed API artifact/revision and its configured entrypoint.
2. Immutable commit match for that artifact.
3. Static relation/function dependency extraction across that exact revision's player command composition and routes.
4. Comparison with production catalog object definitions, role grants, ownership, and function EXECUTE privileges.
5. A proposed least-privilege grant delta for review only.

## Change boundary

This work only inspected GitHub source and recorded findings. No Neon data/schema/ledger/role change, Vercel operation, Render operation, deployment, build, or import occurred.

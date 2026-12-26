# BP16 Neon production installation record — 2026-12-26

## Scope

This records the BP16 production schema installation against the Saltwater Neon project, branch `br-still-cloud-bdvaw8u4`, database `neondb`. The SQL source is the exact migration content on GitHub `main`; migration checksums below are recorded in Neon. No game-world records were seeded.

## Production migration state

| Owner | Applied migrations | Latest |
|---|---:|---:|
| BP15 case management | 3/3 | 3 |
| BP16 investigations | 2/2 | 2 |
| BP35 runtime event catalogue | 9/9 | 9 |

BP15 migration 0003, `bp15_bp16_investigation_chronology`:
- SHA-256: `00bf4fbb63e2b065797aefc7dfb9a379dda59713bb4ef18720d2a63324ca7888`

BP16 migration 0001, `bp16_investigation_persistence`:
- SHA-256: `a766a7c134433f176304c0f95fcd1cfc161a0285df9c00909a065b1694c85ea0`

BP16 migration 0002, `bp16_specialist_owner_record_persistence`:
- SHA-256: `b94b24286f603248e699b97acb48ac4f3d2cf40e4f5cd4e7b3ec17c0c6ca955c`

## Ownership and access

- Created `sw_police_investigation_owner` as NOLOGIN, NOINHERIT, non-superuser, non-createdb, non-createrole, non-replication and non-bypass-RLS.
- The Neon migration principal `neondb_owner` has membership to set this owner role.
- BP16 investigation and specialist-owner tables and the BP16 ledger are owned by `sw_police_investigation_owner`.
- The BP15 investigation chronology writer remains owned by `sw_police_owner`.
- `sw_game_command` has execute-only access to the approved writer functions and no direct INSERT/UPDATE/DELETE on BP16 owner tables.
- `sw_game_readonly` has the approved read access and cannot execute the investigation writer.
- Investigation and specialist-owner event tables have enabled append-only UPDATE/DELETE rejection triggers.

## Verification

- GitHub Actions run `51959550855`, “BP15-BP16 disposable persistence verification”, completed successfully. Its migration, chronology, permission, adapter and recovery-related steps all passed.
- A production Neon rollback-only acceptance run created a temporary case and investigation, verified initial save, idempotent replay, stale-version rejection, append-only event history and version-2 readback, then rolled the entire transaction back successfully.
- Post-test counts for the temporary case, case events, investigation and investigation events are all zero.
- Runtime remains STOPPED, `player_present=false`, `world_tick=0`.

## Read-only BP16 NPC readiness preflight — 2026-12-26

A subsequent read-only production query verified that the BP16 readiness reader's required owner interfaces are now present:

- BP08 `roster_slot_eligibility_at_tick` and BP42 `is_player_person_bound`.
- BP06 `personnel_service_current` and career history.
- BP33/HR employment, work/rest policy, attendance and leave decision/cancellation relations.
- 500 current personnel-service rows, 500 active NPC careers, 500 HR employment rows and 384 NPCs eligible under the BP16 roster/readiness predicate at world tick 0.

The canonical runtime state remains stopped, `player_present=false`, `world_tick=0`; no NPC work was started. BP09 migration 0027 was subsequently installed and verified in Neon production: its locked SECURITY DEFINER reservation reader is owned by `sw_police_owner`, executable by `sw_game_command` only, and leaves direct runtime table privileges read-only. The hosted API adapter now injects the BP16 NPC Director assignment, context and task-action providers. The first provider implementation deliberately proposes only explicitly rostered tasks with no source-knowledge or asset prerequisites, and it can start assigned work only; it never fabricates task results. It resolves personnel by the canonical BP06 service number and discovers exact active BP30 decisions through the new scoped decision-reference reader. BP30 migration 0007 provides that reader and is committed on `main`, but is not yet installed in Neon production (2,782-byte migration; BP30 production ledger remains 6/6). Production currently has zero decisions for `investigative_task_assignment`, `investigative_task_start` or `investigative_task_result`. The live production dataset currently has zero investigations, zero investigation events, zero active investigation-team memberships and zero `sw_crime.fact_knowledge` rows; the runtime remains stopped and the player is absent. Consequently the supervisor is now composed in code, but no live NPC investigation can yet run. The remaining gates are BP30 0007 installation, an actual player-created investigation/task/team membership, exact BP30 assignment/start decisions, and owner-backed source-knowledge and asset-result providers for tasks requiring those domains. No Vercel deployment was performed.

## Measured database growth

- Pre-install database size: 156,884,992 bytes.
- Post-install database size: 157,237,248 bytes.
- Observed increase: 352,256 bytes (approximately 0.34 MiB).
- PostgreSQL reports the database as 150 MB after installation.

## Repository branch audit

On 2026-12-26, 50 repository branches including `main` were compared against `main`. Most historical branches are materially behind or divergent. No branch was merged wholesale; potentially useful changes must be cherry-picked or reimplemented selectively after checking their current-main equivalents. `main` remains the source of truth.

## Boundaries

This installation does not start the simulation, create operational cases or investigations, assign the player to police service, advance the world tick, or prove that the hosted Vercel API is live. Hosted deployment remains a separate gate.


## BP16 hosted API provider wiring — 2026-12-26

The following source changes are committed directly to `main`:

- `runtime/bp16_npc_director_providers.py` supplies read-only, database-backed assignment proposals, investigation-team context and task-start proposals.
- `api/server.py::_adapter` injects those three providers into `PostgresPlayerCommandRuntime`, which forwards them to `create_postgres_player_application` and the `BP16NPCInvestigationSupervisor`.
- The provider requires an active simulation with the player present, an effective `TEAM_MEMBER` record, a unique current BP06 personnel identity, matching recorded capabilities/authorities and an effective BP30 decision for the exact actor/action/investigation scope.
- Tasks with `knowledge_refs` or `required_asset_refs` are deliberately not proposed until their authoritative owner-backed context providers are available. The task-action provider starts assigned tasks but does not synthesize `RECORD_RESULT`; results require verified owner-source evidence.
- BP30 migration 0007, `bp30_authorised_decision_reference_reader`, is required for decision discovery. It exposes only matching decision IDs through a SECURITY DEFINER function; game roles retain no direct governance-table access. It remains pending production installation.
- GitHub Actions BP15-BP16 disposable persistence run `51980753381` passed, including the seven NPC Director provider tests and BP42 write-purpose grants. BP30 disposable migration/ACL validation is being rerun after correcting its owner-role fixture and migration-chain assertions.

This is source/API composition evidence, not a hosted deployment or live NPC-shift acceptance.

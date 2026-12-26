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

The canonical runtime state remains stopped, `player_present=false`, `world_tick=0`; no NPC work was started. BP09 production remains at migration 0026/26. BP09 migration 0027 adds the SECURITY DEFINER locked reservation reader required by BP16 asset-dependent task start/result and has passed disposable integration, but is not installed in Neon. BP16 asset-dependent NPC tasks therefore remain fail-closed in production until the BP09 owner migration is explicitly approved and installed. Separately, the hosted player API's `api/server.py::_adapter` does not yet inject trusted BP16 NPC Director proposal, context and task-action providers, so its composed `npc_investigation_supervisor` remains unset. The API host wiring must be completed before claiming live NPC task execution.

## Measured database growth

- Pre-install database size: 156,884,992 bytes.
- Post-install database size: 157,237,248 bytes.
- Observed increase: 352,256 bytes (approximately 0.34 MiB).
- PostgreSQL reports the database as 150 MB after installation.

## Repository branch audit

On 2026-12-26, 50 repository branches including `main` were compared against `main`. Most historical branches are materially behind or divergent. No branch was merged wholesale; potentially useful changes must be cherry-picked or reimplemented selectively after checking their current-main equivalents. `main` remains the source of truth.

## Boundaries

This installation does not start the simulation, create operational cases or investigations, assign the player to police service, advance the world tick, or prove that the hosted Vercel API is live. Hosted deployment remains a separate gate.

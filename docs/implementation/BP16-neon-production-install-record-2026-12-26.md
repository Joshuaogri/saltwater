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

## Measured database growth

- Pre-install database size: 156,884,992 bytes.
- Post-install database size: 157,237,248 bytes.
- Observed increase: 352,256 bytes (approximately 0.34 MiB).
- PostgreSQL reports the database as 150 MB after installation.

## Repository branch audit

On 2026-12-26, 50 repository branches including `main` were compared against `main`. Most historical branches are materially behind or divergent. No branch was merged wholesale; potentially useful changes must be cherry-picked or reimplemented selectively after checking their current-main equivalents. `main` remains the source of truth.

## Boundaries

This installation does not start the simulation, create operational cases or investigations, assign the player to police service, advance the world tick, or prove that the hosted Vercel API is live. Hosted deployment remains a separate gate.

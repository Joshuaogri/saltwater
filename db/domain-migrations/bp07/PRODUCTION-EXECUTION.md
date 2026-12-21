# BP07 production execution record

## Scope and approval

Production installation of BP07 migration 0001 and opening-career materialisation for the verified BP06 cohort. This operation does not create promotions, rank assignments, post appointments, transfers, retirements, or command-succession decisions.

## Exact target and preflight

- Project: Saltwater Neon production.
- Database: `neondb`, PostgreSQL 18.7.
- Migration principal: `neondb_owner`.
- Production baseline size: 128,753,664 bytes (123 MiB).
- BP05 migration ledger: 10/10.
- BP06 migration ledger: 4/4.
- BP06 personnel: 500; active primary engagements: 500.
- Personnel composition: 398 sworn, 20 reserve, 82 civilian.
- BP05 authorised posts: 524.
- Runtime state remained `state=0, player_present=false, bootstrap_open=true, world_tick=0`.
- BP07 owner role, ledger and career tables were absent before apply.

## Package and storage report

- Migration source: `0001_bp07_career_foundation.sql`.
- Source bytes: 7,866 (0.0075 MiB).
- SHA-256: `501d23c4fd194113225677ef5e8cf7fd08dc73880c2961190ca01eb346b48ead`.
- Growth ceiling: 2,097,152 bytes (2 MiB).
- Database size after apply: 129,638,400 bytes.
- Observed growth: 884,736 bytes (0.84375 MiB), within the ceiling.

## Applied production result

- BP07 migration ledger: 1/1.
- Career episodes: 500, exactly one per BP06 personnel record.
- Opening career events: 500.
- Career track distribution: 398 sworn, 20 reserve, 82 civilian.
- Rank assignments: 0.
- Post appointments: 0.
- Distinct linked personnel: 500.
- BP06 personnel and active primary engagements remained 500/500.
- BP05/BP06 ledgers remained 10/10 and 4/4.
- Career materialiser replay returned 500 and did not create duplicate episodes/events.
- Attempted career-event update was rejected; no tamper row persisted.
- `sw_police_career_owner` owns BP07 career objects.
- `sw_game_command` can execute the opening materialiser.
- `sw_game_readonly` can SELECT career records and cannot INSERT.
- Read-only and PUBLIC roles cannot execute the materialiser.
- Runtime opening state was not changed.

## Validation evidence

- Disposable PostgreSQL 18 workflow run #23 passed:
  https://github.com/Joshuaogri/saltwater/actions/runs/50869465549
- Production postflight was read-only after the installation transaction and confirmed all counts, ownership, grants, storage growth and idempotency.

## Remaining BP07 operational integration

The foundation and opening career histories are installed. The requested live workflows are not yet complete. Their correct owner interfaces remain absent from the audited production baseline:
- Promotion and confidential board authority: BP30/BP42.
- Unit transfers and unit membership: BP08.
- Retirement and temporal boundaries/current-service projections: BP06/BP37.
- Command succession and chief-term lifecycle: BP05.
- Professional-standards eligibility: BP31.

Do not create substitute BP07-owned copies of those interfaces or treat free-form authority references as validated grants. Continue integration against the authoritative owning packages, then add BP07 migrations and production acceptance tests for each workflow.


## Release 2 — production career read models

- Migration: 0002, `bp07_career_read_models`.
- Source bytes: 1,884 (0.0018 MiB).
- SHA-256: `3af256fb03aedf920aec3624a5d3978e1c00459a56d110c6f634a665f0704a8f`.
- Exact preflight database size: 129,638,400 bytes.
- Database size after migration: 129,662,976 bytes.
- Observed growth: 24,576 bytes (0.0234375 MiB), below the 1 MiB ceiling.
- BP07 ledger: 2/2.
- `sw_police.v_career_profile`: 500 rows, one per career episode.
- `sw_police.v_career_timeline`: 500 opening-event rows.
- Current rank assignments: 0; current post appointments: 0.
- Both views are owned by `sw_police_career_owner`.
- `sw_game_readonly` has SELECT and no INSERT; it cannot execute the materialiser.
- `sw_game_command` retains materialiser EXECUTE.
- Disposable PostgreSQL 18 validation run #39 passed:
  https://github.com/Joshuaogri/saltwater/actions/runs/50870598694

The views are read-only runtime surfaces. They do not add career facts or mutate BP05/BP06 data.

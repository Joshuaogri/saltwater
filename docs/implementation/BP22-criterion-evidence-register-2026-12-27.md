# BP22 — Crime-scene criterion evidence register

**Source of truth:** `docs/blueprint/divisions/BP-22-CRIME-SCENES.md` and the canonical BP17–BP44 acceptance catalogue.
**Formal denominator:** 9 criteria.
**Current disposition:** 8 PASS, 1 PARTIAL, 0 NOT APPLICABLE.
**Scope:** Code and disposable PostgreSQL only. Production Neon migrations have not been applied.

## Reproducible execution evidence

- BP21 foundation + BP22 disposable PostgreSQL acceptance: [GitHub Actions run 52142461249](https://github.com/Joshuaogri/saltwater/actions/runs/52142461249), commit `06b93164d5254cba5e48d7a28011c17b2216d4d7`. All job steps succeeded, including BP22 contract installation into disposable BP38 catalogue, domain/store/player restart acceptance and real PostgreSQL save/restore/correction acceptance.
- BP42 focused verification: [GitHub Actions run 52142253009](https://github.com/Joshuaogri/saltwater/actions/runs/52142253009), commit `cb547757f33867792d52b77a8453ec555d4c45b6`. BP22 output authorization, durable-store, player-interface and disposable PostgreSQL tests passed. The newer BP42 focused verification also passed: [run 52142563063](https://github.com/Joshuaogri/saltwater/actions/runs/52142563063), commit `212e044a47e66adb27242a595286e119127bee4e`.
- Read-only production Neon preflight: [run 52142723078](https://github.com/Joshuaogri/saltwater/actions/runs/52142723078) passed. It verified global migration 0013 and reported only migration 0014 pending; BP42 verified 11/12 migrations with BP42 0012 pending. Production database size remained 157,409,280 bytes. The exact BP22 global plan SHA-256 is `705aee597342e3a4048c841f62b56912a04b2d0e1a885c9a6f89271b6eec2703`; global migration artifact size is 1,955 bytes. This was read-only and made no production writes.
- The BP22 BP39 owner validator is implemented in `runtime/bp22_crime_scene_store.py::validate_bp22_checkpoint_records` and tested for digest match, event completeness and broken-history failure in `tests/pkg001/test_bp22_crime_scene_store.py`.

## Criterion disposition

| Criterion | Required outcome | Evidence | Status |
|---|---|---|---|
| BP22-AT-01 | Stable scene identity and canonical incident/case/location links without duplicate ownership | `test_scene_links_canonical_refs_without_copying`; BP38 PostgreSQL round-trip acceptance | PASS |
| BP22-AT-02 | Authorised scene establishment, control, access, restriction, release and transfer events preserve actor, tick, reason and scope | `test_lifecycle_release_and_reopen`; `test_access_log_records_entries_exits_and_uncertainty`; handover tests | PASS |
| BP22-AT-03 | Boundaries and access points are versioned; uncertain geometry remains explicitly uncertain | `test_boundaries_are_versioned_and_uncertainty_is_explicit`; PostgreSQL extended-record round trip | PASS |
| BP22-AT-04 | Entry/exit log retains person, role, purpose, time, authority context and uncertainty | `test_access_log_records_entries_exits_and_uncertainty`; PostgreSQL access-log restore | PASS |
| BP22-AT-05 | Hazards, contamination risk, controls, severity, escalation and limitations are recorded | `test_hazards_and_contamination_controls_are_recorded_and_escalated`; PostgreSQL hazard restore | PASS |
| BP22-AT-06 | Search activity records area, method, personnel, observations and limitations without converting observation into conclusion | `test_search_activity_records_method_people_observations_and_limits`; PostgreSQL search restore | PASS |
| BP22-AT-07 | Recovery handover to BP23 records source, collector, context, limitations, actor and tick; BP22 does not own exhibit custody | `test_recovery_link_keeps_source_collector_context_and_handover`; PostgreSQL recovery-link restore | PASS |
| BP22-AT-08 | Lifecycle, suspension/release/reopening and scene handover remain historically traceable | `test_lifecycle_release_and_reopen`; `test_recovery_link_keeps_source_collector_context_and_handover`; BP38 append-only version acceptance | PASS |
| BP22-AT-09 | BP42 permissions, BP38 durable persistence, BP39 checkpoint/recovery and BP43 criterion evidence pass end-to-end | BP42 and BP38 disposable acceptance pass; BP39 owner validator is unit-tested; BP43 evidence register created. The BP39 checkpoint functions/tables are not yet installed in production Neon, so a real BP39 capture/restore execution for BP22 remains outstanding. | PARTIAL |

## Implementation inventory

- Domain rules: `runtime/bp22_crime_scenes.py`
- BP38 adapter: `runtime/bp22_crime_scene_store.py`
- Player application wiring: `runtime/application.py`, `runtime/player_interface.py`
- Command grammar/help: `runtime/player_commands.py`
- Global BP38 record contract: `db/migrations/0014_bp22_crime_scene_record_contract.sql`
- BP42 player and record-store grants: `db/domain-migrations/bp42/0012_bp42_bp22_crime_scene_player_grants.sql`
- Disposable/PostgreSQL acceptance: `tests/pkg001/test_bp22_crime_scenes.py`, `test_bp22_crime_scene_store.py`, `test_bp22_player_interface.py`, `test_bp22_postgres_integration.py`

## Outstanding gate

BP22 must not be marked fully complete until BP39's checkpoint manifest functions are available in the target environment and a real checkpoint capture/validation/restore test invokes the BP22 owner validator. Production Neon migration 0014 and BP42 migration 0012 also remain unapplied pending an exact production preflight and explicit production-write authorization.

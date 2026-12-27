# BP22 — Crime-scene criterion evidence register

**Source of truth:** `docs/blueprint/divisions/BP-22-CRIME-SCENES.md` and the canonical BP17–BP44 acceptance catalogue.
**Formal denominator:** 9 criteria.
**Current disposition:** 9 PASS, 0 PARTIAL, 0 NOT APPLICABLE.
**Scope:** Code, disposable PostgreSQL acceptance, and verified production Neon installation.

## Reproducible execution evidence

- BP21 foundation + BP22 disposable PostgreSQL acceptance: [GitHub Actions run 52142461249](https://github.com/Joshuaogri/saltwater/actions/runs/52142461249), commit `06b93164d5254cba5e48d7a28011c17b2216d4d7`. All job steps succeeded, including BP22 contract installation into disposable BP38 catalogue, domain/store/player restart acceptance and real PostgreSQL save/restore/correction acceptance.
- BP42 focused verification: [GitHub Actions run 52142253009](https://github.com/Joshuaogri/saltwater/actions/runs/52142253009), commit `cb547757f33867792d52b77a8453ec555d4c45b6`. BP22 output authorization, durable-store, player-interface and disposable PostgreSQL tests passed. The newer BP42 focused verification also passed: [run 52142563063](https://github.com/Joshuaogri/saltwater/actions/runs/52142563063), commit `212e044a47e66adb27242a595286e119127bee4e`.
- Read-only production Neon preflight: [run 52142723078](https://github.com/Joshuaogri/saltwater/actions/runs/52142723078) passed. It verified global migration 0013 and reported only migration 0014 pending; BP42 verified 11/12 migrations with BP42 0012 pending. Production database size remained 157,409,280 bytes. The exact BP22 global plan SHA-256 is `705aee597342e3a4048c841f62b56912a04b2d0e1a885c9a6f89271b6eec2703`; global migration artifact size is 1,955 bytes. This was read-only and made no production writes.
- The BP22 BP39 owner validator is implemented in `runtime/bp22_crime_scene_store.py::validate_bp22_checkpoint_records` and tested for digest match, event completeness and broken-history failure in `tests/pkg001/test_bp22_crime_scene_store.py`.

## Production Neon installation evidence

- Full BP22/BP39 real PostgreSQL acceptance: [GitHub Actions run 52154727996](https://github.com/Joshuaogri/saltwater/actions/runs/52154727996), commit `ff5ceab919693d0309ba8e4fb110a5bb45f52741`. Passed BP22 save/restore/correction and restart tests, BP39 checkpoint capture/validation/recovery acceptance, and the BP22 owner-specific checkpoint validator against the real PostgreSQL record/version chain. The global fingerprint projection was unchanged by the BP39 owner overlay.
- BP39 focused verification: [run 52155202857](https://github.com/Joshuaogri/saltwater/actions/runs/52155202857), commit `b241a46ff6096bf8718b87e2353806d7842a9094`, passed.
- BP42 disposable actor-session permission acceptance: [run 52154860506](https://github.com/Joshuaogri/saltwater/actions/runs/52154860506), commit `89a45db06eef99c142046d7a3a4a3d488b59a01b`, passed after updating the grant-inventory assertion for the BP22 permission migration.
- Production Neon installation and read-only postflight: [run 52156820297](https://github.com/Joshuaogri/saltwater/actions/runs/52156820297), commit `39c8a9b0aeba9e9b39afddb89cc1ab8abf8ef9aa`, passed. It verified global migration v14, BP39 v1, BP42 v12, the BP22 contract, all BP42 owner checks, and the exact BP22 permission inventory.
- Live production checkpoint and owner acceptance: [read-only production verification run 52157393839](https://github.com/Joshuaogri/saltwater/actions/runs/52157393839) passed. Checkpoint `1a6662b9-13ab-4748-9ebb-15202a14669c` (2026-12-27, world tick 0, schema watermark 14) passed the BP39 schema, runtime/tick, event watermark/work, temporal configuration, population-cap, manifest-identity, structural-integrity, append-only-history, permission, freeze and evidence-identity gates. BP38 domain-record manifest passed with zero mismatched groups. BP22 owner validation passed: 0 checkpoint records/0 current records, matching digest, zero missing event links, zero duplicate event histories and zero broken version links. The checkpoint's separate BP39 `business_minimum` gate failed because `sw_property.business` currently has zero rows; this is the wider BP04 business-registry gate, not a BP22 scene-record or BP22 owner-validation failure. The verification script reports this distinction and does not mislabel the overall BP39 checkpoint as valid.
- Production migration records: BP39 v1 checksum `82e862a42541d0474cc48e2f1f9bef20529f7616453bccdf97f22478dbb7a247`; global BP22 v14 checksum `10790c1e428f94f428bb9631d581c6c47bb1ee8214852405c123c3a960cad6b6`; BP42 v12 checksum `8e7e0f5e62e2fdc887b389f4bcfa9c493606121fd66767349c92fdbbae484d1d`.
- Production database size after installation and the production checkpoint capture: 157,745,152 bytes (157.745 MB), an increase of 335,872 bytes from the 157,409,280-byte pre-install baseline. BP39 migration growth was 278,528 bytes, BP42 migration growth was 32,768 bytes, and the additive checkpoint capture used a further 24,576 bytes. Both migration writes remained below the 1 MiB per-migration ceiling.
- The immutable global migration ledger row v14 retains its originally recorded fingerprint. Because the fingerprint includes the versioned manifest, a separate append-only verification operation records the correct manifest-0014 live fingerprint; `fresh_migrate.py` accepts only this exact target, row, contract, BP39 ledger and audit-attestation combination. The production postflight above verifies it. See `docs/implementation/BP22-production-ledger-attestation.md`.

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
| BP22-AT-09 | BP42 permissions, BP38 durable persistence, BP39 checkpoint/recovery and BP43 criterion evidence pass end-to-end | BP38 real PostgreSQL save/restore/correction; BP39 checkpoint capture/validation/recovery; BP22 owner validator over the checkpointed canonical record/version chain; BP42 focused and standalone permission acceptance; production Neon BP39 v1, global BP22 v14 and BP42 v12 ledgers plus full owner/permission postflight. | PASS |

## Implementation inventory

- Domain rules: `runtime/bp22_crime_scenes.py`
- BP38 adapter: `runtime/bp22_crime_scene_store.py`
- Player application wiring: `runtime/application.py`, `runtime/player_interface.py`
- Command grammar/help: `runtime/player_commands.py`
- Live BP39/BP38/BP22 production checkpoint owner verification: `scripts/verify_bp22_neon_checkpoint.py`
- Global BP38 record contract: `db/migrations/0014_bp22_crime_scene_record_contract.sql`
- BP42 player and record-store grants: `db/domain-migrations/bp42/0012_bp42_bp22_crime_scene_player_grants.sql`
- Disposable/PostgreSQL acceptance: `tests/pkg001/test_bp22_crime_scenes.py`, `test_bp22_crime_scene_store.py`, `test_bp22_player_interface.py`, `test_bp22_postgres_integration.py`

## Final disposition

All 9 formal BP22 criteria are PASS. BP39 checkpoint/recovery v1, global BP22 contract migration 0014 and BP42 permission migration 0012 are installed and independently verified in production Neon. The real production checkpoint and owner-specific BP22 manifest validation passed, in addition to the disposable PostgreSQL capture/restore/recovery acceptance. The overall BP39 checkpoint remains flagged by its separate BP04 business-minimum gate (zero current business rows); this does not fail any BP22 criterion and must remain visible as a separate cross-blueprint issue. No outstanding BP22 installation or acceptance gate remains.

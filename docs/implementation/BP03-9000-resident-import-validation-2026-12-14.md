# BP03 9,000-resident import validation — 2026-12-14

## Decision

**Status: PARTIAL — production import remains blocked.** This work completed source-name validation and tested the BP03 write path and migrations 0050–0055 on an isolated Neon validation branch. It did not write to the production branch.

The production database's migration history is not reconcilable by simply applying migrations 0040–0055. The live schema contains objects from several migrations, but the main migration ledger records only versions 1 and 2; migrations 0045–0047 are absent while later objects from 0048–0049 are present. The current migration runner requires a contiguous, checksum-verified history and a matching schema fingerprint. Do not stamp missing ledger rows or replay migrations against production until an explicit schema-baseline reconciliation is completed.

## Targets and branches

- Repository: `Joshuaogri/saltwater`, branch `main`.
- Neon project: `misty-breeze-20463094`.
- Production branch: `br-still-cloud-bdvaw8u4`.
- Disposable validation branch: `br-lingering-feather-bdemvbz0`, named `bp03-resident-import-validation-20261214`, created from the production branch.
- No production writes, uploads, schema changes or seed imports were performed.

## 1. Production schema and migration-history reconciliation

Live production inspection found:

- `sw_ops.schema_migration` records only versions 1 (`foundation`) and 2 (`migration_integrity`), with checksums and a version-2 schema fingerprint.
- The separate BP02 ledger `sw_geo.bp02_schema_migration` records versions 1 and 2.
- Execution roles `sw_game_command` and `sw_game_readonly` exist and both are NOLOGIN, NOINHERIT, non-superuser and non-privileged.
- Objects associated with migrations 0040–0044 exist, including the actor/session authorization, player identity and recruit-entry relations.
- SW-UNS objects associated with migration 0048 exist, and BP03 population qualification/person functions associated with migration 0049 exist.
- Objects associated with migrations 0045–0047 are missing, including `sw_runtime.schedule`, `sw_runtime.event_work`, `sw_runtime.checkpoint_manifest` and `sw_runtime.event_claim_recovery`.
- Production has 21 event types and zero simulation events. Migration 0041 explicitly requires both tables to be empty before it can run. Its runtime/person structures already exist, so replaying it is not a safe reconciliation method.
- The current migration runner rejects legacy/incomplete migration histories, checksum drift, version gaps and schema-fingerprint drift. No supported baseline-adoption operation was found in the current runner.

**Conclusion:** production contains a partially applied/out-of-order schema relative to the current migration sequence. A reviewed baseline reconciliation is required before migrations can safely be applied. Do not manually insert migration-ledger rows or mark 0040–0049 complete based only on relation presence.

## 2. Migration validation

On the isolated validation branch, migrations 0050–0055 were applied in order using the current `main` SQL sources. All six completed successfully:

- 0050 — canonical person residence to BP02 address.
- 0051 — household membership and BP04/BP02 address crosswalk structures.
- 0052 — individual simulation state.
- 0053 — person routines and movement.
- 0054 — person knowledge boundaries.
- 0055 — person attribute claims.

The branch had the existing production parent schema as its starting point. This validates these six migration scripts against that branch state; it does **not** prove that the entire 0040–0055 sequence is replayable or that production's migration ledger is reconciled. Migrations 0045–0047 remain missing from production.

After the rollback-only import probes, the validation branch had zero people, zero person-residence rows, zero simulation events and zero name-generation batches. The schema changes on this branch are isolated from production.

## 3. SW-UNS validation of the 9,000 civilian names

Source file: `data/people/saltwater-opening-civilian-resident-seed-v1.json`.

- Candidate records: 9,000.
- Unique candidate references: 9,000.
- Unique person source references: 9,000.
- Unique display names: 9,000.
- Exact duplicate full names: 0.
- Candidate manifest SHA-256: `ccba77af3a9430d368cda66db92c5234bd3440c9d6b7af00c1895901e1b22e46`.

The live SW-UNS registry contained two existing reservations, both the approved geographical roots named Saltwater; it contained no person reservations and no prior generation batches.

A rollback-only call on the validation branch used the actual `sw_names.record_generation_batch` and `sw_names.preflight_generation_batch` functions with all 9,000 display names. The database function returned **9,000 validated names**. This exercises SW-UNS normalization, exact conflict detection and the configured 0.90 trigram near-duplicate checks, including the candidate-to-candidate check. The deliberate rollback then left zero generation batches and zero candidate rows.

**Result: PASS for the 9,000-name SW-UNS preflight.** No name reservations were created.

## 4. Dwelling and BP02 address-reference validation

The allocation summary identifies:

- 9,000 candidate allocations.
- 55,558 eligible BP04 dwelling units.
- 46,558 eligible units left unallocated.
- Eight neighbourhoods.
- One candidate per distinct unit; the allocation does not establish household composition, occupancy capacity or actual residence.
- BP02 parcel/address source IDs are derived from BP04 source IDs using the documented stable-hash rule.

Live production currently has:

- 420 BP02 addresses with status `ACTIVE_IN_GAME`.
- 420 BP02 parcels.
- Zero rows in BP04 `property_site`, `street_address`, `unit_space`, `building` and `premises`.
- Zero BP04 import-dataset and import-release rows.

The 9,000 allocation's individual BP04-derived address references have not been cross-checked against the 420 active BP02 address records. The BP04 typed source records needed to independently establish that crosswalk are absent from production. The allocation file remains a candidate mapping, not evidence of residence or occupancy.

**Result: BLOCKED.** Do not assign residences from the allocation until all 9,000 address and parcel references have been checked against active BP02 records. Do not create household memberships from this allocation.

## 5. BP03 write-path and importer validation

The production-safe canonical functions available in the current schema include `sw_people.create_person` and `sw_names.reserve_name`. Migration 0050 adds `sw_people.set_person_residence` on the validation branch.

A rollback-only one-person integration probe on the validation branch:

1. Entered tick-zero bootstrap-ready state with `player_present=false`.
2. Created one canonical person.
3. Replayed the same person source reference and received the same person ID.
4. Assigned one active BP02 address.
5. Replayed the same residence source reference and received the same residence ID.
6. Verified the population counter was exactly 1.
7. Deliberately raised a rollback exception.

The probe reported `ROLLBACK_PROBE_SUCCESS person=3 residence=1 population=1`. A follow-up query confirmed that the probe left zero people, zero residences and zero simulation events.

The existing `runtime/sw_db_001_resident_residence_materializer.py` is explicitly disposable-test-only and refuses databases other than `saltwater_test`. It must not be used as the production importer.

**Result: PASS for the one-person canonical create/residence/replay path on the validation branch. BLOCKED for a 9,000-person end-to-end import.** A production-safe importer still needs to validate both source manifests and all address/parcel references, enforce all-or-nothing transactionality, handle exact replay and reject partial prior imports. It must also be run against a complete disposable 9,000-row dataset before production use.

## Source transfer sizes

| Source | Compressed size |
|---|---:|
| Civilian identity candidates | 253,576 bytes / 0.254 MB |
| Resident dwelling allocation | 244,206 bytes / 0.244 MB |
| **Combined candidate package** | **497,782 bytes / 0.498 MB** |

These are source-file sizes, not the resulting PostgreSQL storage growth. The candidate source retains `production_import_authorized=false`; the user has separately authorised the intended import after prerequisites pass. That source flag must not be silently rewritten.

## Required closure conditions

1. Reconcile the production baseline against the current contiguous GitHub migration history and live schema fingerprint. Resolve the missing 0045–0047 objects and out-of-order 0048–0049 objects through an explicit, reviewed migration-baseline plan.
2. Make BP04 source property/address records available on a disposable validation branch and verify all 9,000 allocation address and parcel references against active BP02 records.
3. Build the production-safe importer using the canonical BP03/SW-UNS functions; keep household creation out of scope.
4. Run the complete 9,000-person import and exact replay tests on the disposable branch. Verify exactly 9,000 people, 9,000 usual residents, 9,000 current residence assignments, 9,000 name reservations linked to one generation batch, population counter 9,000, and no duplicate people/residences/events on replay.
5. Recheck production preconditions immediately before import. Report the exact source transfer size and obtain any required final production-change confirmation before applying the reconciled migrations or importing records.

Until these conditions pass, BP03's 9,000-resident operational materialisation remains **not complete**.


## Follow-up verification — 2026-12-14

A subsequent source-tree inspection corrected one point in the initial assessment: production migration files 0045, 0046 and 0047 are present in GitHub main at:

- `db/migrations/0045_bp37_tick_scheduling.sql`
- `db/migrations/0046_bp35_event_dispatch.sql`
- `db/migrations/0047_bp39_checkpoint_recovery.sql`

They were not absent from source control; their expected objects were absent from the production schema. The three exact scripts were applied sequentially to the isolated validation branch `br-lingering-feather-bdemvbz0` using a single transaction per migration. All statements completed successfully. Follow-up catalog checks confirmed the presence of `sw_runtime.schedule`, `sw_runtime.event_work`, `sw_runtime.event_work_prerequisite`, `sw_runtime.event_work_attempt`, `sw_runtime.checkpoint_manifest` and `sw_runtime.event_claim_recovery`. This is validation-branch evidence only; no migration ledger rows were stamped and production was not changed.

The authoritative BP04 property-world source is also present in GitHub main as `data/property/saltwater-property-world-v1.json.gz`. Its published summary reports 420 addresses, 420 properties, 1,474 buildings, 27,730 premises, 180,733 units and 55,558 household-eligible dwelling units. The compressed source file is 8,970,967 bytes (about 8.97 MB). This is a source package measurement, not a Neon upload.

A fresh production BP02 crosswalk query found 420 active addresses and 420 active parcels. All 420 addresses have a distinct source-address reference and distinct candidate-parcel reference; all 420 parcel links resolve to active BP02 parcels. No active address failed the internal provenance rule that its source reference is `SW-GEO-V1:` plus its recorded candidate parcel ID.

This improves the BP02-side evidence but does not replace the exact 9,000-row allocation-to-address comparison. The BP04 property-world archive is not loaded into production typed/archive tables, and the complete allocation rows have not yet been compared against the active BP02 identifiers. Therefore allocation validation and full 9,000-person import remain blocked. Production remains unchanged.

The migration chain is still not reconciled on production: the ledger records only versions 1 and 2, while schema objects from later migrations exist. Applying 0045–0047 on the validation branch does not repair the production ledger or establish a safe production baseline.

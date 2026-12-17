# BP03 production migration baseline reconciliation — 2026-12-17

## Scope and safety

This reconciliation covers the Saltwater production branch `saltwater-game-runtime` in Neon project `misty-breeze-20463094`, database `neondb`.

The inspection was read-only. No production migration, ledger update, import, permission change, or data write was performed. The world was already running at tick 56; bootstrap migrations and tick-zero imports must not be replayed against it.

## Current live ledger

The main `sw_ops.schema_migration` ledger contains exactly:

| Version | Recorded migration | Finding |
|---:|---|---|
| 1 | `foundation` | Recorded |
| 2 | `migration_integrity` | Recorded |
| 40 | `0040_game_execution_roles` | Recorded |
| 41 | `0041_runtime_population_foundation` | Recorded |
| 42 | `0042_actor_session_authorization` | Recorded |
| 43 | `0043_single_player_recruit_entry` | Recorded |
| 44 | `0044_player_identity_activation` | Recorded |
| 102 | `0102_player_command_authorization_lookup` | Historical record retained |

The separate BP02 ledger `sw_geo.bp02_schema_migration` contains versions 1 and 2. It must remain separate from the main ledger.

The version-102 checksum is the exact checksum of the historical `0102_player_command_authorization_lookup` SQL file. Git history moved the same SQL body to current file `0111_player_command_authorization_lookup.sql`, changing only the migration-label comment. Current migration `0102_bp38_bp20_surveillance_schema_contract.sql` now occupies the 0102 filename/version, so the old ledger row is a real version-identity collision, not a match for today's 0102 file. Do not rewrite the historical version-102 row or replay 0111.

Only ledger version 2 currently has a non-null schema fingerprint. The fingerprints for recorded versions 1, 40–44 and 102 are null. The current runner therefore cannot verify the live schema against the latest recorded migration even after the version gap is addressed. A replacement fingerprint must be computed only after the complete live catalogue has been reconciled; never copy the version-2 fingerprint or a disposable fingerprint into production.

## Current live object evidence

A read-only catalogue check on 2026-12-17 found:

| Migration area | Live objects |
|---|---|
| 0045 scheduling | `sw_runtime.schedule` present |
| 0046 event work | `event_work`, `event_work_attempt`, `event_work_prerequisite` present |
| 0047 checkpoint/recovery | `checkpoint_manifest`, `event_claim_recovery` absent |
| 0048 SW-UNS | generation batch and name reservation relations present |
| 0049 BP03 population union | qualification history and canonical person functions present |
| 0050 BP03 residence | `sw_people.person_residence` present |
| 0051 BP03 household/crosswalk | address-link and household relations absent |
| 0052 individual simulation | `person_simulation_state` present |
| 0053 routines/movement | routine and movement relations present |
| 0054 knowledge | `person_knowledge_item` absent |
| 0055 attribute claims | `person_attribute_claim` absent |
| 0056 BP02 identity bridge | `sw_runtime.bp02_identity_map` present |

The live database also has three canonical people and three population-state rows, 4,918 name reservations, 420 active BP02 addresses, and 420 active BP02 parcels. No BP04 typed import-dataset or import-release relations are installed. These counts and object checks supersede earlier December 12–14 snapshots.

## BP02-to-BP04 source identity cross-check

The live BP02 release row records package SHA-256 `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`, with production seed approval true. The available BP02 source artifact has a different package and property-source checksum, so the package checksums alone are not interchangeable.

The critical canonical identity mapping was compared directly:

- Available BP02 artifact: 420 active addresses and 420 parcels.
- Live production: 420 active addresses and 420 active parcels.
- Sorted `address_id|parcel_id` map SHA-256 in the artifact: `fa7bf6b0adff7af2f4e7088652c4032f51991984bf0cae1fd13641cb2d0ab93b`.
- The same sorted map SHA-256 calculated from the live production `sw_geo.bp02_address` rows: exact match.
- Sorted parcel-ID set SHA-256 in the artifact and live production: `c0538fd865a717b7c4389f6098bafa1aeddb8cb859661d5066d80c85e20ff784`, exact match.
- All 420 production address rows have a linked active parcel; all 420 parcel references are distinct.

This proves the live BP02 address-to-parcel identity set is identical to the package used for the current BP03 crosswalk validation, despite historical differences in package/source metadata. The complete 9,000-allocation crosswalk is separately checked by `runtime.bp03_resident_source_crosswalk`; its CI report must pass before BP03 is considered ready.

## Why the main ledger is not repaired by inserting rows

The current migration runner requires a contiguous, checksum-verified migration prefix and schema-fingerprint continuity. The live ledger is selective, and several migrations have only partial object presence. Therefore:

1. A missing ledger row is not evidence that a migration is unapplied.
2. An object with a familiar name is not proof that its full migration, constraints, triggers, functions, grants and data effects were applied.
3. The live tick is 56, the runtime is running, and existing people/name reservations must be preserved.
4. Migrations with empty-table, bootstrap or BP04 prerequisites must not be replayed unchanged.
5. Never fill the version gaps with guessed checksum rows, mark partial migrations as complete, or stamp a schema fingerprint copied from another database.

A new read-only audit utility, `scripts/audit_migration_baseline.py`, now reports every live ledger checksum against the current repository, all unledgered migrations as `UNVERIFIED_NOT_STAMPED`, the critical object-presence matrix, key counts and runtime state. It never writes to the database.

## Reconciliation decision and remaining live-production action

The discrepancy is now precisely bounded: the recorded ledger is selective; the live schema is a mixed, partial migration state; and the live BP02 identity set is proven to match the current source crosswalk's canonical address/parcel identities.

The remaining production baseline action is a controlled, object-by-object provenance reconciliation using the read-only audit output. Only migrations whose complete effects and exact source checksums are proven may be adopted into a reviewed baseline. Missing or partial migrations must be completed through forward-only, additive, idempotent compatibility migrations that preserve the existing three people, runtime tick, name registry, and BP02 release. No automatic baseline adoption is implemented, and no production ledger row has been changed.

## Disposable migration-chain validation

The full disposable migration validation exposed a syntax error in migration 0094: an unparenthesised `CASE` expression in the roster-plan idempotency comparison. The expression has been corrected in commit `fba0ef2ab48c55edf4adf54584c3cbaa7e435330`. A fresh full validation is running; its final result must be recorded before the migration chain is called complete.

## BP03 deployment decision

BP03's 9,000-person importer must not run on production until:

- the complete 9,000 BP04-to-BP02 crosswalk acceptance passes;
- the full disposable importer and exact replay pass;
- the production migration baseline is reconciled without fabricated ledger entries;
- production runtime and population preconditions are rechecked; and
- the operator explicitly authorises the production import.

The candidate source's `production_import_authorized=false` and allocation's `production_seed_authorized=false` flags remain unchanged.

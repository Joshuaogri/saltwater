# Production migration reconciliation — 2026-12-19

**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Neon project:** `misty-breeze-20463094`  
**Production branch:** `br-still-cloud-bdvaw8u4` (`production`)  
**Database:** `neondb`  
**Assessment:** read-only, except the independently authorised BP02 migration 0003 described below.

## 1. Production branch identity

The production branch was verified directly through Neon and again by GitHub Actions using:

- `current_database() = neondb`
- `current_setting('neon.project_id') = misty-breeze-20463094`
- `current_setting('neon.branch_id') = br-still-cloud-bdvaw8u4`

The separate `saltwater-game-runtime` branch is `br-small-frog-bdu9xqr9`. It is not the production branch. Its eight-entry global ledger, including historical version 0102, must not be reported as the production ledger.

## 2. Global migration ledger

GitHub `main` contains 117 numbered global migrations (0001–0117). Production `sw_ops.schema_migration` contains only:

| Version | Migration | SHA-256 | Finding |
|---:|---|---|---|
| 1 | `foundation` | `d4f874f71eb53a961fd3abe87a9342d0354a006ef04575158d2c72937dbe6aa8` | Exact match |
| 2 | `migration_integrity` | `c77b1878f277de3afd0b1acbb71cc25921afce5f05fbcd5f0b09c922cef0e2a1` | Exact match |

Version 2's stored schema fingerprint is `646c7598cdf0e4d705d91ce5e583677d10785c44977e42c2d79201d8eca118e3`. The live global schema does not match it. The production GitHub-to-Neon global workflow reached the correct production branch, completed its read-only audit and BP02 verification, then correctly stopped at the migration runner with:

`Live schema drift detected: catalogue fingerprint differs from latest migration`

No global migration was applied by that run. Versions 0003–0117 remain unverified against the global ledger. The missing ledger rows must not be filled by guessing or by assuming that object names prove a migration was fully applied.

## 3. Independent BP02 ledger — now synchronised

The separate `sw_geo.bp02_schema_migration` ledger now contains all three current BP02 domain migrations, each with the exact repository checksum:

| Version | Migration | SHA-256 | Finding |
|---:|---|---|---|
| 1 | `0001_source_archive` | `0801ca73441e3170df270d55747ca18ad3b2ede4937dec11c74b106b490c1850` | Verified |
| 2 | `0002_operational_geography` | `1c483229b407dc824cbb2464944394f8b1e997517e6f95d77372010bdec4eb22` | Verified |
| 3 | `0003_runtime_identity_bridge` | `6dffb9964dd28e57d5cb704357004870f2c0d8377b0a02b731fd6345ff6bc760` | Applied and verified |

Migration 0003 was applied to production by the BP02 GitHub Actions migration workflow. It created the independent runtime identity bridge and populated 4,914 mappings:

| BP02 source type | Rows |
|---|---:|
| Districts | 8 |
| Neighbourhoods | 24 |
| Parcels | 420 |
| Roads | 42 |
| Nodes | 367 |
| Segments | 685 |
| Addresses | 420 |
| Access points | 2,948 |
| **Total** | **4,914** |

The resolver was verified against a live district and a live address reference. The successful GitHub Actions run verified the exact BP02 ledger, all 4,914 mappings and both resolver smoke checks. The global `sw_ops.schema_migration` ledger was not touched.

### Measured database size

| Measurement | Bytes | Decimal MB |
|---|---:|---:|
| Immediately before migration 0003 | 24,903,680 | 24.904 |
| After migration 0003 | 26,910,720 | 26.911 |
| **Measured increase** | **2,007,040** | **2.007** |

This was an identity/schema migration, not the BP03 resident import or BP04 source archive import.

## 4. Live production schema and data snapshot

After BP02 migration 0003, the production branch reports:

- `sw_property`: 115 base tables, 4 views and 230 indexes.
- `sw_runtime`: 2 base tables, 4 indexes, 4 routines and 2 non-internal triggers.
- Global routines across the owned `sw_*` schemas: 132.
- Non-internal triggers across those schemas: 69.
- `sw_geo.bp02_address`: 420 rows.
- `sw_geo.bp02_parcel`: 420 rows.
- `sw_runtime.bp02_identity_map`: 4,914 rows.
- `sw_people.person`: 0 rows.
- `sw_people.population_state`: 0 rows.
- `sw_property.import_dataset`: 0 rows.
- `sw_property.import_release`: 0 rows.

The production runtime singleton remains stopped at tick 0, with no player present and bootstrap open. No BP03 residents or BP04 archive datasets were imported.

## 5. Critical object checks from the production audit

The read-only production auditor checked critical migration objects. Before BP02 migration 0003, it found:

- 0045 scheduling, 0046 event work and 0047 checkpoint/recovery objects absent.
- 0048 SW-UNS generation and reservation objects present.
- 0049 population-qualification history and canonical person functions present.
- 0050 residence, 0051 household/address crosswalk, 0052 simulation state, 0053 routines/movement, 0054 knowledge and 0055 attribute-claim objects absent.

BP02 migration 0003 has since created `sw_runtime.bp02_identity_map` and `sw_runtime.resolve_bp02_location(text)`. This is evidence for the independent BP02 migration only; it does not prove that the complete global migration 0056, including its separate name-provenance and person-integration hooks, has been applied.

## 6. Migration runner hardening and disposable validation

The global runner was hardened so that it validates the complete recorded ledger and the live schema fingerprint before executing any pending SQL. A later unknown version, identity collision, checksum mismatch or version gap is therefore rejected before earlier pending migrations can run.

The ledger insert also no longer overwrites a recorded non-null checksum. It may fill a checksum only when the conflicting row has the same migration identity and its checksum is NULL; the runner then reads the row back and verifies the exact checksum.

The disposable PostgreSQL migration workflow passed the migration-chain and database acceptance stages, including:

- Global migrations through 0049 and then 0056.
- The complete remaining global migration sequence through the current head.
- BP02's independent three-migration sequence.
- Checksum/schema drift rejection.
- Legacy NULL-checksum rejection.
- Failed-migration atomic rollback.
- Migration idempotency and the read-only baseline auditor.

The first run's final unit-test step exposed a CI dependency issue: the test discovery imported a module requiring `pytest`, but the workflow had not installed it. The workflow dependency list has been corrected; its rerun must finish before the test suite is marked green.

## 7. Required reconciliation before global production sync

1. Compare the full production catalogue against the exact DDL in global migrations 0003–0117: tables, columns, defaults, constraints, indexes, views, routines, triggers, policies, grants and dependencies.
2. Classify every migration as exact applied, partially present, missing, superseded, conflicting identity or unresolved.
3. Preserve the BP02 independent ledger and the 4,914-row identity bridge.
4. Design and test a transparent baseline/forward-only recovery approach that does not fabricate historical migration rows or replay bootstrap migrations against existing production objects.
5. Re-run the global sync workflow only after the recorded baseline and live schema agree.

**Current decision:** BP02 schema synchronisation is complete through version 3. Global GitHub-to-Neon synchronisation is installed but correctly blocked by the unresolved global baseline fingerprint. No global migration, BP03 resident import, or BP04 archive import was performed in this reconciliation.



## Superseding live verification — 2026-12-19

**This section supersedes the production-state claims in Sections 1–5 above for the current production state.** The earlier contents are retained as historical audit evidence and are not current ledger/schema facts.

A later direct, read-only Neon audit on 2026-12-19 verified the exact target inside PostgreSQL:

| Field | Current live value |
|---|---|
| Project ID | `misty-breeze-20463094` |
| Branch ID | `br-still-cloud-bdvaw8u4` (`production`) |
| Database | `neondb` |
| PostgreSQL | 18.7 |
| Database size | 10,903,552 bytes / 10.904 decimal MB |
| User schemas | `public` only |
| User tables, views, materialized views, sequences, routines | 0 |
| `sw_ops.schema_migration` | absent |
| `sw_geo.bp02_schema_migration` | absent |
| `sw_runtime.bp02_identity_map` | absent |
| `sw_property.import_dataset` | absent |

Neon's branch metadata separately reports a logical-size metric of 49,307,648 bytes; it is not interchangeable with PostgreSQL's `pg_database_size` measurement. The project metadata reports a six-hour history-retention setting, which is not proof of an independent backup or tested restore.

The current `main` tree also lacks `db/migrations/` and `db/domain-migrations/bp02/`; both GitHub Contents API lookups returned 404. Consequently, the earlier statements about 117 current global migration files, live global/BP02 ledgers, 115 `sw_property` tables and 4,914 BP02 identity-map rows are not supported by the current repository tree or current live production catalogue.

No production write occurred during this later verification. Do not recreate old migration files, fabricate ledger rows, run either legacy migration runner, or apply schema/data. The fresh single-ledger 0001 design remains a proposal pending complete Architecture v2, disposable PostgreSQL validation, measured artifact size and specific user approval.

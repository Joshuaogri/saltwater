# BP03 deployment-readiness audit — 2026-11-28

> **Population policy supersession — SW-CANON-003 (2026-12-17):** References in this dated record to a 10,000-person ceiling, 500-person headroom, cap enforcement or cap rejection describe the former policy and historical evidence only. Current canon has no fixed or dynamic citywide population admission ceiling; the 9,500 opening cohort remains a target, not a maximum. BP03 migration 0028 and SW_CORE migration 0029 remove legacy database ceilings; fresh disposable acceptance is required. This notice does not authorise a production Neon write.


## Decision

**NOT READY for production deployment or population import.** This is a read-only audit. No production SQL was executed that changes data, no migrations were applied, and no data was uploaded.

The source sequence 0040–0055 is authored, but it is not yet a safe, self-contained BP03 release package. The blockers below must be resolved before an exact production operation can be proposed.

## Live production baseline (read-only)

Target: Neon project `misty-breeze-20463094`, default branch `br-still-cloud-bdvaw8u4` (production), database `neondb`, PostgreSQL 18.

- `pg_database_size(current_database())`: **16,752,640 bytes / 16.753 MB**.
- User relation total: **9,682,944 bytes / 9.683 MB**.
- General migration ledger `sw_ops.schema_migration`: versions **1 and 2 only**, both have SHA-256 checksums and version 2 has a schema fingerprint.
- Independent BP02 ledger `sw_geo.bp02_schema_migration`: versions **1 and 2 only**.
- BP02 schema is present: 16 base tables in `sw_geo`, including address, parcel, road, segment, route and access-point relations; source archive has one record.
- `sw_core.event_type` and `sw_core.simulation_event` are both empty. Therefore migration 0041's explicit empty-event precondition currently passes.
- No `sw_runtime`, `sw_people`, `sw_names` or `sw_property` base tables are currently installed. The BP04 property tables and BP03 canonical people/runtime tables are absent.
- Roles `sw_game_command` and `sw_game_readonly` are absent. The current database owner `neondb_owner` has CREATEROLE, so role bootstrap is not blocked by that privilege.
- `pg_trgm` is available at version 1.6 but is not installed. Migration 0048 intends to install it in `sw_names`.
- Existing `sw_core.world_config` confirms Saltwater, sovereign city-state=true, one playable city and a 10,000 living-population limit.

## Source package measurements

All values are decimal MB (1 MB = 1,000,000 bytes).

| Package | Bytes | MB |
|---|---:|---:|
| Migrations 0040–0055 (16 files) | 258,443 | 0.258 |
| Civilian resident seed compressed | 253,576 | 0.254 |
| Police-person seed compressed | 14,044 | 0.014 |
| Dwelling-allocation candidate data compressed | 244,206 | 0.244 |
| BP03 compressed data total | 511,826 | 0.512 |
| Combined migration + BP03 data source package | 770,269 | 0.770 |

The accepted opening dataset describes 9,000 civilian resident candidates, 500 police-person candidates and 9,000 dwelling-allocation candidates. The compressed source package is **0.512 MB**. Source bytes are not projected database growth. Actual Neon growth from migration application and row materialisation is **unmeasured**. Production upload remains **0 MB**.

## Blocking findings

### 1. Production release workflow is not scoped to BP04

`.github/workflows/neon-production-migrations.yml` is labelled as a BP04 release, but it invokes `python scripts/migrate.py --apply`. The runner discovers and applies every contiguous pending migration, not a selected version range. With only versions 1 and 2 in the live ledger, that command would attempt migrations **0003–0055**, including the entire BP03 runtime/population sequence. The workflow then runs the BP04 archive-only importer; it does not perform the BP03 person/residence/household relational import.

Do not dispatch this workflow as a BP04-only or BP03-only release. The release process needs explicit migration-range control and separate BP04 archive and BP03 materialisation stages, with exact source hashes, target ledger checks and a recorded restore point.

### 2. Runtime geography is not yet integrated with live BP02 geography

Migration 0041 creates a second identity model, `sw_geo.entity` / `sw_geo.version`, and event spatial references point to that model. Production already has the operational BP02 `sw_geo.bp02_*` model. There is no canonical crosswalk in migration 0041 joining the new identity IDs to BP02 source IDs.

Migration 0048's geography naming trigger is attached to `sw_geo.version`, not to BP02's operational geography records. Migration 0053 stores movement/routine locations as opaque text references without typed BP02 validation. This leaves two geography identity systems and means movement, dispatch and SW-UNS cannot yet reliably share the same authoritative location identities.

Resolve the authoritative geography identity and typed BP02 mapping before claiming integrated population movement or map-aware gameplay.

### 3. SW-UNS person-name actor provenance is incorrect for ordinary person creation

Migration 0048's `sync_person_name()` trigger reserves a person's canonical name with actor `domain-trigger`. Migration 0049's `create_person()` then calls `reserve_name()` with the real actor, but the existing reservation is returned without replacing its original attribution. The recruit path in migration 0043 also inserts the person directly and does not supply a naming actor context. Consequently, canonical name reservations created through these paths can retain generic rather than actual actor provenance.

Correct the trigger/function hand-off so the canonical reservation is created once with the actual authenticated actor, source and reason. This must be fixed before importing the population or accepting recruit creation as provenance-complete.

### 4. BP03 population import and occupancy are not yet deployable as one process

Migration 0051 deliberately requires active BP04 residential property/unit records and an evidence-backed BP04-to-BP02 address crosswalk. It explicitly does not turn dwelling-allocation candidates into household occupancy. The current production database has no BP04 property tables or typed property rows. The existing BP04 production workflow uses archive-only storage, which does not materialise the residential units required by household creation.

A separate, deterministic BP03 import/materialisation workflow is needed. It must preserve the distinction between a dwelling allocation candidate, an assigned residence, and evidenced household occupancy. Do not fabricate household membership from allocation candidates.

### 5. Recovery and NPC knowledge protections are incomplete

- Migration 0047 recovers abandoned BP35 event claims but fails closed while BP37 schedule claims remain. A separate BP37 schedule-claim recovery path is still needed before full checkpoint/recovery readiness.
- Migration 0054 stores opaque information references and provenance, but does not itself implement or enforce the authenticated NPC knowledge-access firewall. The runtime must prevent NPCs from resolving information outside their acquired knowledge and permissions.
- Migration 0053's opaque movement/routine location references likewise need a typed BP02 resolver.

These do not invalidate the tables as isolated schema components, but they prevent claiming full operational runtime readiness.

## Sequence and migration-runner observations

- GitHub `main` contains contiguous migrations 0001–0055.
- The live general ledger has versions 1 and 2 only; BP04 migrations 0003–0039 and BP03 migrations 0040–0055 are not installed.
- Migration 0041's empty `event_type` / `simulation_event` precondition passes on the current live snapshot.
- Migration 0051's BP04 relation preconditions can only pass after migrations 0003–0039 create the required `sw_property` schema.
- `scripts/migrate.py` has no `--through-version` or selected-range option. Its `--apply` mode applies all pending migrations in sequence. It must not be mistaken for a BP03-only deployment mechanism.
- Migration 0048's initial typed naming adapters are not universal across the 44 divisions; BP02 and BP04 domain adapters still need to be implemented and verified.
- The migration sources have only received static review in this audit. They have not been executed together against disposable PostgreSQL. No claim of full SQL execution acceptance is made.

## Required next work before production approval

1. Decide and implement one authoritative BP02/runtime geography identity bridge; wire movement and SW-UNS to it.
2. Correct person-name actor/source/reason provenance at the trigger/function boundary.
3. Build a release runner/workflow that applies an explicitly selected migration range and cannot silently include unrelated BP03/BP04 work.
4. Build and validate the BP03 relational import process, including deterministic person creation, population qualifications, residence links and the evidence-gated household/address crosswalk.
5. Complete BP37 schedule-claim recovery and enforce the NPC knowledge-access firewall before starting live simulation.
6. Execute the exact reviewed migration set together against disposable PostgreSQL 18, then recalculate actual schema growth and representative row-materialisation growth.

## Production safety

**Production writes: none. Data uploaded: 0 MB.** No restore point was created, no production migration was applied, and no population records were inserted. Any future production operation must be presented as an exact migration range and exact data package with source checksums, row counts, measured disposable-database growth and a restore-point reference, then receive the user's explicit approval.


## Follow-on source remediation — BP02 identity bridge and SW-UNS provenance (2026-11-28)

Migration **0056** has now been authored on main: `db/migrations/0056_bp02_runtime_geography_and_person_name_provenance.sql` (15,998 bytes / 0.016 MB; Git blob SHA `2ca92c024916b1efecec8cd0ba93e6da4caefe03`). It creates a typed `sw_runtime.bp02_identity_map` for eight BP02 source tables, links the live BP02 hierarchy into runtime geography, adds a BP02 location resolver and routine/movement location guards, removes generic person-insert name attribution, and records recruit-name reservations against the actual authorising principal. The bridge is designed from 4,914 existing BP02 rows. Read-only parent-reference checks returned zero unresolved links for neighbourhood→district, parcel→neighbourhood, segment→road and address→parcel. District/neighbourhood/road canonical names had no duplicate lower-case values in the inspected snapshot.

Static source checks: one outer BEGIN/COMMIT pair, ten balanced dollar-quote blocks, explicit runtime/parent preconditions, typed location validation and recruitment principal attribution. This is **static review only**; no PostgreSQL execution, disposable-database validation or production write has occurred. Migration 0056 must not be treated as deployed.

Updated migration source size 0040–0056: **274,441 bytes / 0.274 MB**. Accepted BP03 data remains **511,826 bytes / 0.512 MB**. Combined source package: **786,267 bytes / 0.786 MB**. Actual Neon growth remains unmeasured; production upload remains **0 MB**.

Remaining blockers: the all-pending migration workflow still risks applying 0003–0056 as one release; BP03 relational population/residence/household importer is incomplete; BP37 schedule-claim recovery is incomplete; authenticated NPC knowledge-access enforcement is incomplete; and migration 0056 has not been executed against disposable PostgreSQL 18. BP03 remains **NOT READY** for production deployment or population import. Details: `docs/implementation/BP02-runtime-geography-bridge-and-BP03-name-provenance-2026-11-28.md`.


## Bounded migration release and prerequisite correction — 2026-11-28

### BP04 release scope control

The migration runner now supports `--through-version N`, selecting only a contiguous, exact, known migration prefix. It refuses an unknown upper bound, refuses use without `--apply`, and refuses a target lower than the database's already-applied version. With a bounded run, final verification still checks all recorded checksums and the live schema fingerprint while explicitly allowing later migrations to remain pending.

The manual BP04 production workflow now applies **through migration 0039 only** and verifies the ledger's latest version is exactly 39 with zero later versions. Its confirmation input remains `APPLY_BP04_TO_NEON`, and its restore-point reference remains mandatory. It is still a production workflow and has not been dispatched.

### Disposable validation sequence

The PostgreSQL 18 validation workflow is now staged to:
1. Apply the main migration sequence through 0049.
2. Apply the independent BP02 domain schema, build the approved operational geography package and import it into disposable PostgreSQL.
3. Apply main migrations 0050–0056 against the now-present BP02 geography and BP04 property schemas.
4. Verify the independent BP02 ledger and main migration runner idempotency.

This ordering is necessary because migration 0050 requires BP02 addresses, and migration 0056 requires the accepted BP02 operational seed.

### Defect found and corrected

The first disposable PostgreSQL attempt failed at migration 0049. Its preflight used `to_regclass('sw_names.reserve_name')`, which cannot resolve a function. The preflight now uses the exact function signature through `to_regprocedure('sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)')`. Static source inspection found no other function names incorrectly passed to `to_regclass` in migrations 0040–0056.

Migration 0056 now also requires the accepted BP02 operational release record, its production-seed approval, and exact accepted row counts before building the identity bridge. Address-to-parcel mapping uses the typed `parcel_source_id` column; address display names use the supplied address label when present. A read-only cross-domain name-collision query across all 4,914 proposed identities returned zero duplicates.

### Current source measurements

All values are decimal MB.

| Package | Bytes | MB |
|---|---:|---:|
| Migrations 0040–0056, including corrected 0049 | 275,796 | 0.275796 |
| BP03 compressed source data | 511,826 | 0.511826 |
| Combined source package | 787,622 | 0.787622 |

Migration 0056 is 17,297 bytes / 0.017297 MB; current Git blob SHA is `3b0b8c2bde76ed178c1af02347ff1be14695c964`. These are source sizes, not projected database growth. Actual Neon growth remains unmeasured. Production upload remains **0 MB**.

### Validation status

The corrected disposable PostgreSQL 18 workflow has been queued from main. Until it completes successfully, migration execution remains unverified. No production migration or data import has been run. The BP04 workflow's bounded source change is authored but not production-dispatched. BP03 remains **NOT READY** for production deployment or population import.


## Further PostgreSQL validation corrections — 2026-11-28

### Migration 0049 and SW-UNS provenance

The 0049 preflight now resolves `sw_names.reserve_name` with `to_regprocedure`, not `to_regclass`. The controlled `create_person` function now reads the transaction-local `sw_names.generation_batch_id` and passes it into the canonical name reservation, so opening cohort names remain linked to their exact preflighted SW-UNS generation manifest.

### Migration 0052 SQL correction

The first staged PostgreSQL 18 run passed migrations 0001–0051, then stopped at 0052 because the event description `A person's simulation detail tier changed` contained an unescaped SQL apostrophe. The literal is now correctly escaped as `A person''s simulation detail tier changed`. This was a source defect, not a database or BP02 issue.

### Production versus disposable BP02 seed authority

The live Neon BP02 operational release record is approved and pins package SHA-256 `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`. The current repository's disposable package build reports `production_seed_approved=false` and a different package digest (`941fbecf5f06d0f5b321dde91d39d5fcfd38c2bacdf947f7185fda9d8daf8839`). The current source package must therefore not be used to refresh production BP02 data. Migration 0056 now requires the exact approved package hash and approval flag when connected to database `neondb`; disposable databases may use the accepted gameplay seed with production approval false. Exact row counts remain enforced in both contexts.

### Current source sizes

All values are decimal MB.

| Package | Bytes | MB |
|---|---:|---:|
| Migrations 0040–0056, including the 0049/0052/0056 corrections | 276,020 | 0.276020 |
| BP03 compressed source data | 511,826 | 0.511826 |
| Combined source package | 787,846 | 0.787846 |

These are source bytes, not projected Neon growth. Actual production growth remains unmeasured. Production upload remains **0 MB**.

### Latest validation run

The latest corrected disposable PostgreSQL 18 run is [46195146627](https://github.com/Joshuaogri/saltwater/actions/runs/46195146627). Its main migration stage through 0049 has passed. The independent BP02 schema/package/import stage is still running; migration 0056 and the remaining validation steps have not yet completed. The prior run 46194487589 failed at the now-corrected 0052 apostrophe. No production write has occurred.


## Geography naming-boundary correction — 2026-11-28

The prior disposable PostgreSQL run successfully applied migrations 0050–0055, then migration 0056 failed because SW-UNS rejected a near-duplicate geography label. The bridge was incorrectly treating structured address labels and technical parcel/node/segment/access-point identifiers as globally reserved proper names.

Migration 0056 now keeps all eight BP02 source types in the runtime identity map and version graph, but reserves SW-UNS canonical names only for named districts, neighbourhoods and roads. Structured address labels and technical IDs remain display/reference data, not proper names. For any genuine named-geography near-duplicate, the migration now reports both the candidate and conflicting registered name, rather than a generic error.

Current migration 0056 source: **18,502 bytes / 0.019 MB**, Git blob SHA `3b0b8c2bde76ed178c1af02347ff1be14695c964`. Migrations 0040–0056 total **277,072 bytes / 0.277072 MB**; BP03 compressed data remains **511,826 bytes / 0.511826 MB**; combined source package **788,898 bytes / 0.788898 MB**. Actual Neon growth remains unmeasured; production upload remains **0 MB**.

The latest disposable PostgreSQL 18 validation run is [46195729489](https://github.com/Joshuaogri/saltwater/actions/runs/46195729489), currently in progress. The preceding run passed migrations 0001–0055 and BP02 operational import, then exposed the 0056 near-duplicate issue now corrected. No production write has occurred.


## Runtime-branch selective deployment update — 2026-12-12

The production/default-branch audit above remains a separate release assessment. A later, selective BP03 foundation was applied only to Neon branch `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`); the default `saltwater` branch was not changed. Applied runtime components are migrations 0048, 0049, 0050, 0052, 0053 and 0057. Migration 0051 remains deferred because the runtime branch does not yet contain the BP04 property/unit relations required for evidence-backed household membership. No dwelling candidate was converted into occupancy.

The runtime branch now has three canonical people with three initial simulation states, three population-qualification history rows, a population counter of three, and BP03 person-residence, routine and movement relations. The movement ledger is empty because no player journey was executed. Runtime application permissions allow reading the ledger and executing the sourced movement function, but deny direct movement-table DML. The world clock remains at tick 0. See [BP02–BP03 Player Road Travel Runtime Integration](BP02-BP03-player-road-travel-runtime-integration-2026-12-12.md) for exact deployment and CI evidence.

This selective runtime deployment does not mean BP03 is fully complete or that the default production branch has received the BP03 population import. Household occupancy, remaining BP03 capabilities, and a live authenticated player journey remain separate work.

# BP04 property identity and BP03 household preflight — 2026-12-30

**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Target inspected:** Neon project `misty-breeze-20463094`, default branch `br-still-cloud-bdvaw8u4` (`production`), database `neondb`  
**Separate runtime branch:** `br-small-frog-bdu9xqr9` (`saltwater-game-runtime`)  
**Inspection type:** read-only database and repository audit  
**Production writes:** none

## 1. Decision

**Do not repeat the BP04 archive import and do not import the 9,000 residents again.** The 14-dataset BP04 compressed archive and the 9,000 BP03 resident/residence records are already present on the default production branch. However, the archive remains deliberately `archive_only`: the typed operational property identity tables are empty. BP36 household records are persisted through BP38 canonical records rather than dedicated BP03 household tables; the canonical store exists but currently contains no household records. There is also no authoritative household-composition source to import.

The next safe work is the archive-backed BP04 source reconciliation and live lookup proof; do not build a duplicate typed BP04 property database. Household composition is a separate BP36-owned social-context payload using BP38 persistence, and requires a provenance-bearing source before memberships can be created. Do not infer memberships from one-person-per-dwelling candidate allocations.

## 2. Default production — measured state

Read-only Neon queries on 2026-12-30 returned:

| Measure | Current value |
|---|---:|
| Database size (`pg_database_size`) | 159,531,008 bytes (159.53 MB / 152.14 MiB) |
| BP04 migration ledger | 40 versions; latest v40 |
| BP04 base tables / views | 117 / 4 |
| Archived source datasets | 14 |
| Source collections | 109 |
| Source records represented in collection ledger | 1,978,514 |
| Compressed source bytes | 30,994,433 bytes (30.99 MB / 29.56 MiB) |
| Uncompressed source bytes | 587,397,530 bytes (587.40 MB / 560.19 MiB) |
| Stored archive payload bytes | 30,994,433 |
| `source_dataset_archive` total relation size | 29,999,104 bytes |
| Loaded typed source records | 0 |
| Mapping status | all 14 datasets `archive_only` |

The existing release is `SWREL-024F258CD7E0D18809BA`, pinned to source commit `f0dccd52777a5deb4060fe666eded5cebd8ccb1e`, package SHA-256 `2c61a10214bd721fdbd2dfc7c4a470b535573f5d24d631ca3ddbfac543ce7b8f`. The 14 archive rows' stored payload byte count matches the archive manifest total. **This archive already exists in production; do not upload or re-import it.**

The following operational identity tables were individually confirmed empty: `property_site`, `street_address`, `building`, `premises`, `unit_space`, `premises_room`, `access_point`, `access_route`, `site_feature`, `building_component`, `business`, `establishment`, and `occupancy`. The broader BP04 operational registers are also unseeded. The archive reader can decode a source dataset in application memory; it does not create these relational identities.

The property-world archive records 420 property sites, 420 addresses, 1,474 buildings, 27,730 premises, 180,733 units, 110,920 rooms, 19,162 building components, 2,100 site features and 2,984 access points plus 2,984 access routes. It reports 31,785 residential dwelling units and 55,558 household-eligible units. These are source inventory counts, not production operational-row counts.

## 3. BP03 residents and residences — already materialised on default production

The default production branch contains:

| Measure | Current value |
|---|---:|
| Current residence rows | 9,000 |
| Distinct resident people | 9,000 |
| Distinct BP04 unit source IDs | 9,000 |
| Distinct BP04 property source IDs | 116 |
| Distinct BP04 building source IDs | 456 |
| Distinct BP04 premises source IDs | 4,730 |
| Distinct BP04 address IDs | 116 |
| BP02 active addresses / linked parcels | 420 / 420 |

All 9,000 current residence rows are permanent and have BP04 source references. Their common provenance is dataset `SW-PROPERTY-WORLD-V1`, source SHA-256 `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49`, and BP03 allocation manifest SHA-256 `22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`.

These are existing BP03 residence links and must be preserved. Do not rerun the resident importer or create a second set of person/residence rows. However, the referenced BP04 source IDs are not yet backed by typed BP04 identity rows on this branch. This is an unresolved BP03-to-BP04 operational identity dependency, not permission to rewrite residences.

## 4. Household readiness — persistence contract exists; composition source is missing

BP36 intentionally does not create dedicated household tables. Its `runtime/bp36_canonical_records.py` adapter writes typed `household` and `household_membership` payloads through BP38's generic `sw_core.canonical_record` store, with BP42 authorization. The canonical record and event tables exist on default production, but a read-only query found zero records. The absence of a dedicated `sw_people.household` table is therefore not a schema defect. The missing prerequisite is an authoritative household-composition source and persisted household/member records. BP03's current migration ledger remains v6; v7 is the separately tested proposed activity migration and is not installed.

The historical household acceptance SQL proves a two-person disposable fixture only. It is not an opening household dataset and does not establish real household composition. The old `bp03-household-address-acceptance` workflow is explicitly retired because it referenced deleted proposal migrations.

The 9,000 candidate-to-dwelling allocation is one candidate per distinct unit. It does **not** say that every resident lives alone, that every unit is occupied, or that a household equals a person. Do not create 9,000 households, assign household contacts, infer family relationships, or convert `occupancy_state='unassigned'` into a real vacancy/occupancy fact.

Before household records can be created, BP36's canonical-record writer must be integrated with a separately sourced or explicitly generated fictional-canon household-composition dataset with stable IDs, member relationships and provenance. The existing BP36/BP38/BP42 contract should be tested on disposable PostgreSQL; no production household data is ready to import today.

## 5. Dwelling readiness source integrity issue

The current allocation builder in `runtime/opening_resident_dwelling_allocation.py` filters to active dwelling units with active parent property/building/premises, exact BP04 address provenance, and explicit `availability_status='available'`, `suitability_state='suitable'`, and `fitout_state='complete'`. It writes those readiness values and their source references into each selected allocation. This is the right distinction: `occupancy_state='unassigned'` is not treated as proof of vacancy.

The current `main` allocation summary is a **newer/different source release**, not a stale copy of the production release. At the BP04 archive import commit `f0dccd52777a5deb4060fe666eded5cebd8ccb1e`, the allocation summary recorded property-world SHA `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49` and allocation manifest `22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`, exactly matching the source provenance on all 9,000 production residence rows. Current `main` now records property-world SHA `abfe87ae984cd5b03601684eb303fd97c2fb132335c69c9e13f20f33fa0ffdea` and allocation manifest `0b55ed563852e2f8407fff4bcad4d43d353e90ac3db952ee4dd88b923e9bb8a1`. Both summaries report 10,893 readiness-qualified units and 9,000 allocated candidates, but the source hashes differ and row-by-row identity equivalence has not been proven. Preserve the production residence release. For the identity projection, either load from the exact archived `426e...` release or first perform a complete deterministic cross-release reconciliation; do not simply rerun the current `main` importer over existing rows.

The current assessment

The current assessment correctly keeps actual habitability, household composition, actual occupancy and infrastructure capacity unverified. The readiness gate is fictional-canon eligibility, not a real-world inspection.

## 6. Separate live runtime branch

The `saltwater-game-runtime` branch is not a copy of current default production state:

- Runtime remains running at tick 68 with the player present.
- BP04 migration ledger, archive table, property-site table and unit table are absent.
- BP03 `person_residence_current` is absent.
- No household tables are present.

Do not sync branches by changing ticks or copying clocks. Any future BP04/BP03 live-runtime schema or data operation needs its own exact-target preflight and explicit approval.

## 7. Storage and execution gate

The 30,994,433-byte compressed archive is already present. Re-uploading it is unnecessary. The 587,397,530-byte uncompressed source size is not a database-growth estimate.

A historical full typed-relational disposable benchmark measured 633,632,447 bytes on PostgreSQL 18 for its then-current 14-dataset/1,978,514-row workload. That benchmark is **not** an estimate for a smaller identity-only projection, and the proposed projection has not yet been measured against the current exact source. Do not use either gzip bytes or the historical full typed benchmark as the promised storage impact.

Before any production identity projection, build and test a disposable PostgreSQL 18 loader that:
1. Reads the already archived `SW-PROPERTY-WORLD-V1` source snapshot by exact SHA-256.
2. Materialises only the explicitly approved typed identity collections and all required parent rows.
3. Preserves source IDs, dataset provenance and BP02 address/parcel crosswalks.
4. Reconciles all 9,000 existing residence references to exactly one property, building, premises, unit and address without rewriting BP03 residence history.
5. Verifies uniqueness, foreign keys, access semantics and no inferred legal/occupancy facts.
6. Measures database, table, index and TOAST growth before/after; tests idempotent replay and rollback on invalid references.
7. Produces a new release manifest and exact package digest.

Only after that benchmark and a fresh read-only Neon preflight should a specific production change be proposed for explicit approval. Household composition and membership seed data remain a separate BP36-owned release using BP38 canonical persistence.

## 8. Change-control record

- Read-only queries only; no production or live-runtime rows changed.
- No Neon migration, import, upload, restore, branch creation or branch mutation performed.
- Default production tick remains 0 and runtime stopped.
- Live runtime tick remains 68 and runtime running.
- No Vercel build/deployment or Render operation performed.

## Superseding implementation correction — archive-backed identity resolution (2026-12-30)

The earlier recommendation in section 7 to build a disposable typed identity projection is superseded. The BP04 source design intentionally keeps the static property world in its compressed archive and resolves identities through `runtime/bp04_lookup.py` as a read-only, process-local index. Empty permanent typed identity tables are therefore expected under the selected archive-only storage model; they are not, by themselves, a gameplay blocker. Do not materialise a duplicate property database or repeat the BP04 archive import.

A new source reconciliation, `runtime/bp03_bp04_archived_residence_reconciliation.py`, validates the exact archived BP04 property-world release against the exact BP03 allocation release. It checks archive and allocation hashes, all 9,000 unique candidate/unit allocations, and each property → building → premises → unit and property → address relationship, including the BP02 stable identity hashes and source references. It creates no people, residences, households or database rows.

The reconciliation is wired into `.github/workflows/bp04-player-geography-integration.yml` using the pinned source commit `f0dccd52777a5deb4060fe666eded5cebd8ccb1e`. The first workflow attempt exposed a shallow-checkout issue; the workflow now explicitly fetches the pinned commit before reading its source files. The corrected run is `52786895710` and its pinned source reconciliation step passed. The full workflow was still running at the time of this correction.

A fresh read-only production crosswalk query additionally verified 9,000/9,000 residence rows have complete BP04 source references, 9,000 unique allocation references and dwelling units, and matching active BP02 address/parcel rows. All 9,000 address-to-parcel pairs agree. No production or runtime rows were changed.

**Updated gate:** keep the compressed archive as the only persisted static BP04 source. Finish the archive-backed source reconciliation and full integration workflow; then test the actual live runtime connection separately when that runtime is available. Household composition remains a distinct BP03-owned requirement and is not inferred from one-person-per-dwelling allocation.

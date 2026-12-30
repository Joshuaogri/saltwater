# BP03 current gameplay-readiness and repository closeout — 2026-12-30

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Production migration source commit:** `b9692f027232b09c547b76764c84e67df4756dfd`  
**Latest evidence update:** live-runtime compatibility bridge, schema-aware NPC population reader and regression results reconciled on `main`.  
**BP03 blueprint:** updated on `main` to reflect the installed compatibility bridge and remaining gameplay blockers.  
**Production target:** Neon `misty-breeze-20463094 / br-still-cloud-bdvaw8u4 / neondb`  
**Scope:** Current BP03 migrations and tests, BP02 resolver dependency, acceptance workflow, production installation state, BP02/BP04/BP33/BP35/BP37/NPC Director boundaries.  
**Production writes:** BP02 domain migration v10 and BP03 domain migration v6 were applied to the exact default production branch through guarded GitHub Actions run [52748642418](https://github.com/Joshuaogri/saltwater/actions/runs/52748642418). No seed, import, player change, tick change, Vercel build/deployment or Render operation was performed.

## 1. Decision

**BP03 v6 is installed and verified on the default Neon production branch. An additive compatibility bridge is also installed on the separate live runtime branch and preserves its 68 movement rows and tick 68. BP03 is still not fully gameplay-ready: live NPC behaviour is not proven end-to-end, routine records are absent, the live branch has only three police personnel identities (not the 500-person production cohort), and BP04 operational property/household interfaces remain incomplete.**

The current `main` branch contains BP03 domain migration 0006 for effective-dated person routines and sourced movement history plus BP03 v7 for append-only sleep-start and wake-up outcomes. The earlier wake-up-only v7 passed fresh-lineage disposable acceptance; the new requirement for a persisted sleep-start before wake-up is being revalidated. Production remains at BP03 v6 and v7 has not been applied to either Neon branch. The old closeout incorrectly described routines and movement as proposal-only. This document supersedes that outdated assessment.

Default production remains at BP02 domain migrations 0001–0010 and BP03 domain migrations 0001–0006. The BP02 v10 resolver permission and BP03 v6 routine/movement schema are installed. BP03 v7 exists on `main` and is disposable-tested only; it has not been approved or applied to either Neon branch. Direct SELECT on BP02 feature/entity tables remains denied, as intended. The distinct `saltwater-game-runtime` branch was modified only by the separately approved additive BP03 compatibility bridge; its existing schema, 68 movement records, player identity and tick were preserved.

## 2. Current repository evidence

| Item | Current `main` evidence | Status |
|---|---|---|
| BP03 v6 | `db/domain-migrations/bp03/0006_bp03_person_routines_and_movement.sql` | Installed on default production |
| BP03 v7 (proposed) | `db/domain-migrations/bp03/0007_bp03_persistent_person_activity.sql` | Present on `main`; earlier wake-up-only disposable acceptance passed; sleep-start prerequisite extension is being revalidated; not installed in either Neon branch |
| BP02 v10 | `db/domain-migrations/bp02/0010_bp02_z_bp03_location_resolver_grant.sql` | Present |
| Routine/movement acceptance | `tests/database/bp03_routines_movement_acceptance.sql` | Present |
| Legacy runtime compatibility bridge | `db/domain-migrations/bp03-runtime-compat/0001_bp03_legacy_runtime_spatial_bridge.sql` | Installed on live runtime branch; 68/68 movement mappings verified |
| Single-player NPC identity | Every canonical person except the authoritative player-bound person is an NPC, regardless of occupation or rank | Implemented in `runtime/postgres_npc_action_population.py`; regression test covers civilian, police, employed official and nonresident NPCs |
| BP03 routine prerequisite evidence | `runtime/postgres_npc_action_evidence.py` accepts `has_sleep_period` only when an explicit active sleep routine, its configured end time, and a same-day persisted `sleep_start` outcome are all present. A routine plan alone is never treated as proof of sleep; missing activity evidence remains unavailable. |
| BP03 wake-up owner handler | `runtime/bp03_npc_wake_up.py` | Added a BP03 sleep-cycle handler dispatched through the canonical BP35 event engine; it records a scheduled `sleep_start`, then permits `wake_up` only after that same-day persisted outcome and the BP37 local end time. One of each outcome per person/routine/local day; application opt-in `npc_action_bp03_sleep_cycle_enabled` defaults false. |
| NPC population/activity evidence adapter | `runtime/postgres_npc_action_population.py` | Schema-aware legacy/current reader; player excluded through authoritative binding; resident roles preserved; read-only routine and latest-movement evidence supported on canonical tables and live compatibility views; focused tests pass in [run 52767733084](https://github.com/Joshuaogri/saltwater/actions/runs/52767733084) |
| Current disposable workflow | `.github/workflows/bp03-current-lineage-disposable.yml` | Active; includes BP02 v10 and BP03 v7; no production target |
| Production migration source commit | `b9692f027232b09c547b76764c84e67df4756dfd` | Guarded production migration and post-install verification succeeded |
| Prior successful acceptance | Run [52623872599](https://github.com/Joshuaogri/saltwater/actions/runs/52623872599), commit `b24edd112244b95e9eb09394610d1ab805f15f8a` | Historical pass only; predates v6 and current BP02 v10 acceptance |
| Latest BP03 v7 current-lineage acceptance | Run [52779882281](https://github.com/Joshuaogri/saltwater/actions/runs/52779882281), commit `41c0bb2489a473d1f2431e062669b46a968ccc2e` | **SUCCESS for the wake-up-only version** — all disposable lineage steps passed, including migrations 0001–0007, sourced population qualification, append-only wake-up outcomes, exact replay and conflicting-payload rejection, duplicate-day rejection, active-scope and player exclusion, pause safety, BP35 dispatch, BP37 schedule evidence, separate BP04/police source checks and tick-zero rollback. The stricter sleep-start prerequisite is awaiting its own run. |
| Latest complete fast-feedback verification | Run [52778989437](https://github.com/Joshuaogri/saltwater/actions/runs/52778989437), commit `611fb0f17e0a7f5d77d9205f4169878ab4ce3f97` | **SUCCESS — 43/43 jobs for the wake-up-only version**; includes compile, universal non-player NPC identity regression, BP03 routine/activity reader, BP35-dispatched handler and application opt-in composition tests. The expanded sleep-start cycle is awaiting its next full run. No Vercel deployment was performed. |
| Guarded production installation | Run [52748642418](https://github.com/Joshuaogri/saltwater/actions/runs/52748642418), commit `b9692f027232b09c547b76764c84e67df4756dfd` | **SUCCESS** — exact project/branch/database and source checksums verified; BP02 v10 and BP03 v6 applied; post-install checks passed |

BP03 v6 implements:
- append-only, effective-dated routine references and current projection;
- BP02 resolver-only location references, without direct BP02 geometry-table access;
- routine replay/idempotency, conflict checks and succession;
- sourced movement events with certainty, confidence, mode and canonical effective tick;
- movement chronology and continuity checks;
- shared event recording;
- running/player-present guards and paused-state rejection;
- no world-tick advancement by BP03 writers.

The acceptance SQL exercises replay, conflicting routines, succession, movement endpoint resolution, chronology, immutable history, ACL boundaries, paused-state rejection and unchanged tick. These are repository test definitions, not a successful run result. The latest current-lineage workflow run [52765283289](https://github.com/Joshuaogri/saltwater/actions/runs/52765283289) passed on commit `97687a7ec3ec987a44cdd83b5b7f2acf3871b92f`, including the new legacy/current NPC population-reader unit tests and NPC action supervisor contracts. The focused adapter workflow [52765070662](https://github.com/Joshuaogri/saltwater/actions/runs/52765070662) also passed.

## 3. Neon production evidence — default branch

The production facts below were checked on `br-still-cloud-bdvaw8u4` / `neondb`. The guarded installation was run by [GitHub Actions run 52748642418](https://github.com/Joshuaogri/saltwater/actions/runs/52748642418).

| Check | Production result |
|---|---:|
| Canonical people | 9,500 |
| Usual residents | 9,000 |
| Active police-service people | 500 |
| Current residence rows | 9,000 |
| BP02 address/parcel references | 9,000 resolve; zero mismatches |
| BP02 domain migration ledger | Versions 1–10 |
| BP03 domain migration ledger | Versions 1–6 |
| BP03 routine/movement tables and views | Present |
| BP03 routine rows / movement rows on default production | 0 / 0 |
| BP02 resolver EXECUTE for `sw_people_owner` | Granted |
| Direct SELECT on `sw_geo.bp02_feature` / `sw_geo.entity` | Denied, as intended |
| BP03 routine/movement writer functions for `sw_game_command` | Granted |
| Runtime state row | Stopped; player absent; stored tick 0 |

### Measured migration impact

- Database bytes before: 159,358,976.
- Database bytes after: 159,531,008.
- Total growth: **172,032 bytes** (about 168 KiB).
- BP02 v10 measured growth: 0 bytes.
- BP03 v6 measured growth: 172,032 bytes.
- The guarded workflow capped BP02 growth at 1 MiB and combined growth at 5 MiB; both checks passed.
- No production people, residence, police, routine or movement rows were imported or generated.
- The workflow's preflight and postflight both confirmed the production runtime tick remained 0 and player presence remained false.

A fresh Neon snapshot attempt was rejected because the project snapshot limit had been reached. The existing snapshot from 2026-12-20 was left untouched. This is a backup limitation to resolve separately; it did not cause the migration to bypass its target, checksum, growth or tick guards.

The stored Neon production tick is not the live application clock. No attempt was made to synchronize or alter either clock.

### Separate live game runtime branch — compatibility bridge installed; gameplay not yet verified

The live runtime is a separate Neon branch, `saltwater-game-runtime` / `br-small-frog-bdu9xqr9`, parented from the production branch. It was not modified by the BP02 v10 / BP03 v6 production installation.

| Check | Live runtime branch result |
|---|---:|
| Runtime state | Running |
| Player present | Yes |
| Stored runtime-branch tick | 68 |
| Canonical people | 9,003 |
| Existing movement history | 68 rows |
| Existing routine rows | 0 |
| BP02 domain ledger | Versions 1–2 |
| BP03 runtime compatibility ledger | Version 1 |
| `sw_geo.resolve_bp02_location(text)` | Absent |
| BP04 property tables | Absent |
| Legacy movement rows / spatial mappings | 68 / 68 |

The live runtime branch retains its legacy `occurred_tick` / `recorded_tick` movement contract. The separately approved additive bridge `bp03-runtime-compat` v1 now adds spatial-identity sidecars, resolver mapping and compatibility views without rewriting legacy movement rows. It is installed and verified: 68 legacy movements, 68 spatial mappings, 68 compatibility-view movements, zero routine rows, migration ledger v1 present, runtime still running, player still present, tick still 68. The latest disposable compatibility acceptance passed in [run 52766030782](https://github.com/Joshuaogri/saltwater/actions/runs/52766030782), including the population-adapter test step; the earlier bridge acceptance also passed in [run 52751410868](https://github.com/Joshuaogri/saltwater/actions/runs/52751410868). **Do not apply BP03 v6 directly to this branch.**

A read-only `status` command through the Saltwater plugin again returned bootstrap sign-in HTTP 503; no runtime command or game-state change occurred. The schema-aware population reader fix is committed on `main` and passes focused tests, but it has not been deployed to the running application. No Vercel build/deployment or Render operation was performed under the standing restrictions, so the live application cannot yet be assumed to consume this code. The reader's legacy-schema query finds 9,002 NPC candidates (9,000 usual residents and two unbound police personnel) and excludes the one player-bound person. It does not invent BP33 employment or shift data because `sw_hr.employment` is absent. The live branch contains only three police personnel records total (two unbound plus the player-bound person), unlike default production's 500 active police-service people. Consequently, an end-to-end live Director cycle cannot yet be certified.

### BP04 property dependency

BP03 has 9,000 current residence references to BP04 source dwelling identifiers on default production, but the BP04 operational property tables remain empty:
- `sw_property.unit_space`: 0
- `sw_property.property_site`: 0
- `sw_property.building`: 0
- `sw_property.premises`: 0
- `sw_property.street_address`: 0
- `sw_property.occupancy`: 0

The BP04 import datasets remain archive-only with zero loaded records. The property-world source archive is 10.21 MB compressed / 169.17 MB uncompressed for that dataset; the full BP04 archive is 30.99 MB compressed / 587.40 MB uncompressed. These are source archive sizes, not projected final database growth. No import was started. A measured/preflighted growth estimate and separate approval are required before any large import.

Therefore the default-production BP02 geography crosswalk is reconciled and BP03 v6 is installed, but the BP04 operational property join and household membership are not live.

## 4. Cross-blueprint ownership and interfaces

| Owner | BP03 interface and boundary | Remaining evidence |
|---|---|---|
| BP02 geography | BP03 stores stable location references and uses BP02-owned resolver interfaces; BP02 owns spatial identity and geometry | BP02 v10 consumer grant is installed on default production; the live runtime bridge maps all 68 legacy movement endpoints through its existing BP02 identity resolver |
| BP04 property | BP03 residence references identify allocated source dwelling/property records; BP04 owns sites, buildings, premises, addresses, units and occupancy | Operational BP04 records are not materialised; no operational join can yet be certified |
| BP33 employment | BP33 owns employment, contracts, shifts and attendance; BP03 uses canonical person IDs and does not duplicate HR | Interface ownership is present; end-to-end Director outcome remains unproven |
| BP35 events | BP03 uses the shared event foundation and must not create a second event queue/history | Disposable v7 acceptance records the activity through `sw_core.simulation_event`; the BP35 dispatcher test routes wake-up completion to the BP03 owner handler. No second event queue is created. |
| BP37 time/runtime | BP37 owns canonical simulation time and tick; BP03 reads the canonical tick and never advances it | Runtime is stopped in the inspected production state; live cycle not demonstrated |
| NPC Director | Population reader discovers canonical people and evidenced police/employment roles; Director owns scheduling/orchestration | Reader is compatible with both current and legacy schemas and is covered by focused tests. Its read-only activity-evidence method retrieves active routines and latest movement from canonical BP03 tables or legacy compatibility views. The default evidence adapter consumes it for the narrow `has_sleep_period` prerequisite, satisfied only by an explicit `sleep`/`sleep_period` routine; missing or unknown routines remain unavailable. Latest movement is context only and is not proof of route safety, attendance or destination presence. The narrow wake-up handler now passes a disposable BP35 dispatch test and writes through the BP03 v7 owner function; this is not a live application integration or live-runtime proof |

BP36 household/membership record contracts are installed on default production, but no household or membership records are seeded; the contracts are absent on live runtime. Household membership must not be inferred from shared addresses or residence rows.

## 5. Workflow disposition and execution blocker

The updated universal-NPC regression and BP03 current-lineage disposable acceptance passed on 2026-12-30 in [run 52769337641](https://github.com/Joshuaogri/saltwater/actions/runs/52769337641), including migrations 0001–0006, population/residence, routines/movement contracts, legacy/current NPC adapter, supervisor contracts, source identity checks and tick-zero preservation. The focused population-adapter run [52769337620](https://github.com/Joshuaogri/saltwater/actions/runs/52769337620) also passed. The subsequent BP03 evidence-adapter changes are committed on `main`; their dedicated focused CI trigger has been expanded to test `tests.test_postgres_npc_action_evidence` and is awaiting a run.

The two legacy workflows `bp03-individual-simulation-acceptance.yml` and `bp03-household-address-acceptance.yml` remain retired as executable acceptance workflows because they reference deleted proposal/bootstrap paths. They are historical retirement notices, not active tests.

The replacement `.github/workflows/bp03-current-lineage-disposable.yml` is active and already has `workflow_dispatch`. It applies the current BP02/BP03 migration sequence to disposable PostgreSQL and runs the BP03 current-lineage and routines/movement tests.

**Current result:** the workflow was triggered by a commit to its own watched workflow path and completed successfully on current `main`. This removes the previous test-dispatch blocker for this acceptance cycle. Run 52747177980 is the authoritative current BP03 disposable acceptance; the older run 52623872599 remains historical evidence only.

## 6. Readiness matrix

| Layer | Decision |
|---|---|
| Population identity/accounting | READY — production verified |
| 9,000 resident assignments and BP02 address/parcel crosswalk | READY — production verified |
| BP03 routine/movement implementation | SCHEMA INSTALLED ON DEFAULT PRODUCTION; additive live-runtime bridge installed and disposable-tested; 68 historical live movements mapped; zero routine rows and zero production movement rows; no BP03 routine/movement evidence is yet connected to daily NPC behaviour |
| BP02 resolver consumer grant | INSTALLED AND VERIFIED ON DEFAULT PRODUCTION |
| BP04 operational property join | NOT READY — zero operational records |
| Household membership | BP36 household and membership record contracts are installed on default production; zero household/membership records are seeded. BP36 contracts are absent on the live runtime branch, and BP04 operational premises/occupancy tables are empty |
| BP33 employment ownership boundary | Default-production employment source is available; live runtime has no `sw_hr.employment`, so employment is unknown there |
| BP35/BP37 event and time boundaries | Current-lineage acceptance passes; production tick 0 and live tick 68 remain separate; live end-to-end integration is unproven |
| BP36 social context | BP36 household/membership record contracts are installed on default production; zero records are seeded; contracts are absent on live runtime. BP36 uses BP38 canonical records and BP42 authorization; composition remains optional |
| NPC Director population discovery | SCHEMA-COMPATIBLE AND UNIT-TESTED; 9,002 live-branch NPC candidates discovered without exposing the player; live end-to-end gameplay not proven |
| NPC daily-life action execution | PARTIALLY IMPLEMENTED, NOT LIVE — generic base-action success is disabled; the first civilian cycle now requires a persisted BP03 `sleep_start` before `wake_up`, plus BP37 local time and BP35 event dispatch. Application opt-in is `npc_action_bp03_sleep_cycle_enabled` (default false). The wake-up-only predecessor passed 43/43 fast-feedback jobs; the expanded sleep-cycle tests are running separately. No Vercel deployment or live-runtime enablement has occurred. Other civilian actions remain unavailable pending their own owner handlers. |
| BP04/BP03 property and household preflight | [2026-12-30 preflight](BP04-BP03-property-household-preflight-2026-12-30.md) | **READ-ONLY PASS** — archive already present (14 datasets/109 collections/1,978,514 source records); all BP04 typed identity tables empty; 9,000 BP03 residences already exist with BP04 source references; household schema absent; allocation summary is a newer/different source release than production provenance (both summaries report 10,893 readiness-qualified units, but row-level identity equivalence is unproven). No import performed. |
| Overall BP03 gameplay readiness | **NOT READY — population reader and runtime compatibility are repaired, but routines, operational BP04 identities, household schema/source, police-cohort reconciliation and end-to-end NPC gameplay remain** |

## 7. Required completion gates

1. Keep the passing current-lineage disposable workflow wired to BP02/BP03 migration and test changes; rerun it on subsequent changes.
2. Keep the additive live-runtime bridge and its disposable preservation suite under regression; the bridge is installed, and the remaining task is to connect routine/movement evidence to NPC behaviour without taking ownership from BP02, BP33, BP35 or BP37.
3. Do not repeat the BP04 archive upload: the archive is already in default production. Build a targeted BP04 operational identity projection on disposable PostgreSQL 18, measure exact database/table/index/TOAST growth, reconcile all 9,000 existing residence references without rewriting them, then seek separate approval before any production write. Do not use the historical full typed-import benchmark as the projection estimate.
4. Household readiness is not established: current production has no household/member tables and no authoritative household-composition dataset. Resolve the owning BP03/BP36 schema boundary, implement the household schema/writers on disposable PostgreSQL, and only create membership rows from a provenance-bearing composition source. Never infer household membership from a shared address or one-person-per-dwelling allocation. Regenerate and reconcile the stale BP03 allocation summary hashes against the exact archived property-world source before relying on readiness totals.
5. Restore Saltwater plugin sign-in (currently HTTP 503), reconcile the live branch's police-personnel cohort against BP06 without importing or duplicating identities, then run a controlled live integration test proving NPC Director population discovery, eligible action selection, BP03/BP33-owned outcome, idempotent replay, pause/resume, and unchanged ownership of BP35 events and BP37 time.
6. Publish a final BP03 gameplay-ready certificate only after all required gates pass.

**Current closeout:** BP02 v10 and BP03 v6 are installed and verified on default production. The additive live-runtime compatibility bridge is installed; all 68 existing movement rows have spatial mappings and the runtime remains at tick 68 with the player present. The schema-aware population adapter and current-lineage disposable acceptance pass. BP03 is still not gameplay-ready: routine records are absent on both branches and default-production movement records are also zero; the live branch has only three police personnel records versus 500 on default production; BP04's compressed archive is already present but its typed operational identity tables remain empty; the 9,000 BP03 permanent residences already exist and point to BP04 source IDs that still need operational identity rows; household tables are absent and the checked-in allocation summary is a newer/different property-world source release than the one pinned on those residences (both report 10,893 readiness-qualified units, but row-level identity equivalence is unproven); the BP03 wake-up owner handler is wired behind an explicit application opt-in (default false) but is not enabled in the running application, and other NPC daily-life actions remain disabled without owner handlers; and Saltwater sign-in still returns HTTP 503. No population data or simulation clock was altered by this audit or the bridge verification.

## 2026-12-30 follow-up — pinned BP04 archive and BP33 production reconciliation

This follow-up supersedes the BP04 interpretation and parts of the readiness table above where they treat empty typed identity tables as proof that BP04 source identities cannot be resolved.

### BP04 archive-backed identity path

- The exact production archive `SW-PROPERTY-WORLD-V1` is present in `sw_property.source_dataset_archive`, pinned to SHA-256 `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49`. The stored compressed payload is 10,205,713 bytes and the archived source contains 349,767 records.
- The selected BP04 design has a read-only archive reader and lookup path; static property identity rows are not required to be duplicated into the ten permanent typed identity tables. Those tables remain empty, but that fact alone is not a blocker under the archive-backed design.
- Production `sw_people.person_residence_current` contains 9,000/9,000 permanent current residence rows. Every row has a complete BP04 source crosswalk, 9,000 unique allocation references and dwelling-unit references, and exact provenance to the pinned property-world and BP03 allocation hashes.
- The BP02 crosswalk resolves all 9,000 address references and all 9,000 parcel references; every address/parcel pair agrees and both referenced identities are active in game.
- Commit `71152643ba7a1e5143732398aefd4538aaccb15f` added a disposable CI reconciliation of all 9,000 allocation rows against the exact pinned BP04 property-world archive. Its first attempt failed because the historical commit was not in the shallow checkout; the workflow was corrected to fetch the pinned commit explicitly. Run [52786895710](https://github.com/Joshuaogri/saltwater/actions/runs/52786895710) subsequently passed in full, including the final BP04-to-BP02 geometry audit, player command, ChatGPT host-boundary, officer authorization and BP04 lookup/BP02 contracts.
- No typed identity import or duplicate property database is recommended. The remaining proof is the full final geometry audit and a separate live-application test that demonstrates the runtime can read the pinned Neon archive through its archive-backed lookup path. The repository test pass is not a live-runtime result.

### BP33 employment evidence correction

A read-only production query found 500 rows in `sw_hr.employment`, but all 500 person IDs resolve to `sw_police.personnel_service_current`. They represent the police cohort, not the 9,000 civilian population. `sw_hr.civilian_candidate_evidence`, `sw_hr.civilian_requisition`, `sw_hr.employment_weekly_shift`, `sw_hr.employment_weekly_shift_event` and `sw_hr.actual_attendance` each contain zero rows. The 500 existing employment rows have no weekly-shift schedule or weekly-hours values. Thus BP33's ownership boundary and police employment records exist, but civilian employment, work schedules and attendance are not populated; NPC Director must not infer civilian work routines from those police records.

### Household and BP03 activity evidence

- BP36 intentionally stores household and relationship records through BP38's generic `sw_core.canonical_record` / `sw_core.canonical_record_event` store; it does not require dedicated household tables. Default production has all three BP36 schema contracts (`household`, `household_membership`, `relationship`) registered to BP-36 with restricted sensitivity and required source provenance. The canonical tables exist, but a read-only query found zero canonical records, so no household or membership records are currently persisted. `sw_police.unit_membership` is police-unit membership and is not household membership.
- `sw_people.person_routine` and `sw_people.person_movement_event` each contain zero rows on default production. No routine or movement history should be fabricated to make an NPC appear to have slept, travelled or attended work.
- The existing BP03 wake-up/sleep-cycle handler remains behind its application opt-in and has not been proven in the running application. All non-player characters remain NPCs under NPC Director, but each action still requires the relevant owner data and handler.

### Updated decision

BP03 population identity, residence allocation and BP02 geography crosswalk are production-verified. The exact archived BP04 source is present and its 9,000-row BP03 allocation crosswalk passes the new disposable source reconciliation. Empty BP04 typed identity tables are not by themselves a reason to materialise a duplicate. BP03 is **still not gameplay-ready** because household composition/schema, civilian BP33 employment and schedules, persisted BP03 routines/activity, and end-to-end live NPC Director execution remain unproven. Production Neon and the separate live runtime branch were read only in this follow-up; no data, player identity or simulation tick was changed.

## 2026-12-30 follow-up — BP33 employment integration and current owner validation

### Employment system status

BP33 is an existing employment system, not a system that needs to be built from scratch. The production ledger already has BP33 migrations 0001–0016 and contains 500 police employment records. The issue is that civilian employer and candidate source data were not yet connected to the archive-backed BP04 and BP03 contracts.

### Archive-backed employer integration

- Production contains the compressed SW-BUSINESS-REGISTRY-V1 and SW-BUSINESS-OPERATIONS-V1 archives (631,985 and 628,191 compressed bytes respectively). The business operations source contains 70,000 daily schedule rows across 10,000 businesses: 65,800 active, 2,198 temporarily inactive and 2,002 seasonal. Its staff patterns include single_or_split_day, weekday, scheduled, rotating_24_hour, on_call and none.
- Production sw_property.business and sw_property.establishment each contain zero rows. The previous BP33 vacancy generator and employer writer still queried those typed tables and had foreign keys to them, which was incompatible with the chosen BP04 archive-only model.
- runtime/bp04_lookup.py now loads the BP04 business-operations archive and exposes bounded, cached employer staffing profiles. runtime/bp33_civilian_vacancy_generator.py, runtime/bp33_civilian_employment_postgres.py and the BP33 composition now use the trusted BP04 archive lookup for employer and establishment resolution. They do not materialise duplicate business or property rows.
- BP33 migration 0017 (bp33_archive_backed_employer_references) removes the obsolete BP04 typed-business/establishment foreign keys and corresponding SQL lookups while preserving typed organisation foreign keys. The trusted NPC Director application must resolve employer and establishment IDs against BP04 archives before calling the restricted BP33 writers.
- The BP04 staffing profile method filters to active businesses and active/open, current schedules. It does not treat seasonal or temporarily inactive schedules as current vacancies and leaves unsupported employee bands or shift patterns for BP33 to reject.
- BP04Lookup also exposes tick-aware customer opening hours and staff-shift patterns. The BP33 weekly roster reader validates business and establishment identity through that archive lookup and no longer queries typed BP04 business or daily-schedule tables. The roster planner accepts only single_or_split_day and weekday; scheduled, rotating_24_hour and on_call patterns fail closed.
- The source operations archive contains 70,000 daily schedules across 10,000 businesses. Of 9,400 active businesses, 6,274 have patterns supported by the current roster planner and 3,126 use unsupported patterns. `tests/test_bp04_business_operations_source_contract.py` validates those counts and the seven-day schedule shape against the actual repository source file.
- `runtime/application.py` shares one lazily loaded BP04Lookup between BP33 hiring and weekly roster planning and automatically wires the roster supervisor when the restricted read and command connections are configured.

### Candidate source and occupation/skill claims

- BP03 migration 0008 now provides the owner-controlled, append-only person-attribute claim contract and a tick-aware person_attribute_claim_current view. It preserves independent conflicting claims and explicit supersession. The BP33 candidate provider now excludes a person with multiple conflicting confirmed occupations rather than treating one matching claim as sufficient.
- The candidate claim acceptance uses sourced occupation and skill claims. It does not infer a person's occupation or skills from their residence, name or police records.
- The 9,000-person opening civilian seed is names-only. Its explicit demographic policy forbids inferring age/date of birth, sex/gender, ethnicity, nationality/citizenship, occupation, household or personal history. It is therefore not a valid source for employment profiles. A deterministic generator now exists at `runtime/bp33_fictional_canon_profile_source.py`, but it is disabled (`APPROVED_PROFILE_POLICY_REF = None`). It requires an explicitly approved policy reference and a separate eligibility-source reference, accepts only a caller-supplied eligible-worker subset, and creates no age/demographic, identity, residence, household or employment-assignment records. It is not called and no profiles have been persisted. Enabling it requires user approval of the workforce eligibility policy and eligible-person source; the names-only seed cannot provide that.
- BP33 candidate lookup now requires a BP03 current-residence row as well as living status and confirmed claims. Production has 9,000 current civilian residence rows and the 500 police personnel have zero overlap with that residence set, so police personnel cannot be mistaken for civilian job candidates.
- The vacancy generator now requires at least one candidate who satisfies the role's occupation, minimum skills, experience and qualification checks before opening a requisition. With no civilian candidate evidence, it will not create orphan vacancies or accumulate empty requisitions.
- Regulated BP33 occupations now expose canonical qualification requirements, and vacancy plans include those requirements. The candidate-profile generator uses the same catalogue references, so regulated roles cannot be filled merely because a candidate has occupation/skill claims.
- The opening civilian seed (`data/people/saltwater-opening-civilian-resident-seed-v1.json`) is candidates-only and has `production_import_authorized: false`; it cannot be used to infer or import occupation, skills or personal history.
- A read-only production count finds 9,500 canonical people and 9,500 `sw_people.population_state` rows marked living (the 9,000 civilian and 500 police opening cohorts). That establishes life-state coverage, not age, skills, occupation, experience, or qualification evidence.
- The disposable BP33 hiring integration exercises candidate creation, occupation/skill matching, qualification and experience evidence, deceased-candidate exclusion, superseded evidence handling, requisition fill and duplicate-cycle protection.

### Current disposable verification

- [BP33 owner disposable validation run 52797864377](https://github.com/Joshuaogri/saltwater/actions/runs/52797864377) passed all steps using the actual BP03 migration 0008 (not a mock claim table), BP33 migrations 0001–0017, employment lifecycle and work/rest acceptance, opening police employment, archive-backed BP04 reference acceptance, candidate/shift contracts, BP04 lookup and BP33 employer unit tests, migration checksum verification, and the end-to-end civilian hiring integration. The end-to-end employer lookup is fixture-backed; it proves the application no longer requires a typed BP04 business row, but is not a full production-archive runtime test.
- [BP33 focused verification run 52798179839](https://github.com/Joshuaogri/saltwater/actions/runs/52798179839) passed, including the full 70,000-row BP04 business-operations source contract, BP04 opening-hours/shift-pattern lookup, regulated qualification requirements and the disabled/approval-gated fictional profile generator.
- [BP03 current-lineage disposable acceptance run 52793624512](https://github.com/Joshuaogri/saltwater/actions/runs/52793624512) passed all steps, including BP03 migrations 0001–0008, person attribute claims, routines/activity, BP02 location resolution, NPC Director adapters, BP35 dispatch, approved opening civilian and dwelling sources, police-source separation and the tick-zero preservation check.
- The two legacy BP03 acceptance workflows are retired; bp03-current-lineage-disposable.yml is the active owner-led acceptance workflow.

### Production and live-runtime boundary

The above are repository and disposable-PostgreSQL results, not production installation or live gameplay. A fresh read-only check confirms production remains at BP03 migration v6 and BP33 v16; the new BP03 v8 and BP33 v17 migrations are not installed. Production still has 500 police employment rows and zero civilian candidate evidence, civilian requisitions or weekly shifts. No civilian assignments have been generated.
- Read-only production preflight confirms the BP03 v8 prerequisites (`person`, `population_state`, runtime state, event type, simulation event and event sequence) exist, while the claim table/view do not. It also confirms BP33's four obsolete business/establishment foreign keys remain on employment and requisitions, and both typed BP04 tables are empty. This matches the intended purpose of BP33 migration 0017; no migration was applied.

The separate live runtime branch currently has none of sw_property.source_dataset_archive, sw_hr.employment, sw_hr.civilian_requisition, sw_people.bp03_schema_migration or sw_hr.bp33_schema_migration. It therefore cannot yet host the archive-backed BP33 path. The application must have an explicitly verified read path to the production BP04 archive and a separately authorised write/persistence target for live employment; the two Neon branches must not be silently synchronised or treated as the same clock/state.

### Updated decision

The BP33 employment engine and NPC Director hiring path are now disposable-tested against the current owner contracts. The repository-level employer integration no longer depends on duplicate typed BP04 business/property records. BP03 and BP33 still are **not production/gameplay-ready**: migrations 0008 and 0017 require separately authorised production installation, sourced civilian occupation/skill claims and candidate evidence must be populated, and the live runtime branch still lacks the BP03/BP33/BP04 schema and archive path. No production Neon data, player identity, or simulation tick was changed in this follow-up.


## 2026-12-30 follow-up — existing NPC fictional-canon profile source audit

A fresh read-only Neon audit and current-main repository inspection were completed before adding any profile source.

- Default production contains 9,500 rows in `sw_people.profile_history`, but that table stores only given/middle/family-name history and source references. It is not a demographic, occupation, or skills profile.
- Default production contains 9,500 rows in `sw_people.population_qualification_history`, but that table records usual-resident, physically-present and active-police-service population qualification transitions. It is not an education or professional qualification register.
- Production has no `sw_people.person_attribute_claim` / `person_attribute_claim_current`. The BP33 `sw_hr.civilian_candidate_evidence` table already exists under migration v15, with **zero rows** (zero people, zero verified records and zero generated-fictional-canon records). The BP03 and BP33 owner migration ledgers remain v6 and v16 respectively.
- The existing approved 9,000-civilian seed remains names-only and explicitly prohibits inferring occupation, household or personal history. The existing BP33 catalogue already defines 120 occupations, 24 reusable skills, career levels, regulated occupation flags and reusable work-pattern templates. The vacancy generator already maps archive-backed BP04 employer activities to those occupation IDs.
- No pre-existing per-person fictional-canon occupation/skill/experience/qualification source or populated candidate-evidence set was found in the inspected repository paths or production Neon structures.

### Repository addition

- `runtime/bp33_fictional_canon_profile_source.py` adds a deterministic, versioned fictional-canon profile generator for supplied existing BP03 civilian person IDs. It uses a fixed seed and stable per-person hashing; it creates no person, residence, household, employer, schedule or employment row.
- The generator emits BP03 owner-writer payloads for confirmed occupation/skill claims and BP33 owner-writer payloads for occupation-specific experience and, where the catalogue marks an occupation regulated, a clearly fictional canon qualification reference. Every generated evidence payload retains `generated_fictional_canon` provenance and NPC Director actor attribution.
- The caller must supply IDs from the BP03 current-residence plus living-population join and exclude the authoritative player binding. No assignment is made from names, residence address, police records or real-world demographic assumptions.
- `tests/test_bp33_fictional_canon_profile_source.py` covers deterministic output, stable ordering, player exclusion, duplicate/invalid ID rejection, occupation-skill consistency, regulated qualification handling and complete BP03/BP33 writer payloads.
- `.github/workflows/bp33-owner-disposable.yml` now includes the new source and tests in its path filters and disposable test command. Runs triggered by the commits are being checked separately; no pass is claimed until a successful run is observed.

### Production boundary

This is a repository source implementation only. No generated civilian claims or evidence have been persisted to Neon, no employment/requisition/shift records have been created, and no production migration was applied. BP03 v8 and BP33 v17 remain unapplied on production. The live-runtime branch remains separate and is not synchronized with the production branch. Production readiness therefore remains blocked pending successful disposable verification, a guarded migration preflight and separately authorized production installation/materialisation.


The new source and its 9,000-person deterministic cohort test passed in BP33 owner disposable workflow [run 52796252340](https://github.com/Joshuaogri/saltwater/actions/runs/52796252340), head commit `52a555b725797e9e96ee49dd250242783b52da1b`. The run exercised the full BP33 disposable migration and hiring integration as well as the new source tests. The earlier current-source payload contract pass is [run 52795821208](https://github.com/Joshuaogri/saltwater/actions/runs/52795821208). These are disposable-only validations; no production rows were written.


## 2026-12-30 production-install preparation

- Added `.github/workflows/bp03-bp33-production-neon-install.yml`, a manual-dispatch-only installer. Its default `apply_production=false` path is read-only. The write path requires a distinct approval reference, exact current production database bytes, exact Neon project/branch/endpoint attestation, and a total growth ceiling no greater than 2 MiB. No workflow dispatch or production write has been made.
- The workflow preflight requires the expected BP03 v6 / BP33 v16 ledgers, 9,500 people, 9,000 current residences, 500 existing police employment rows, zero civilian requisitions/evidence/weekly shifts, absent BP03 claims objects, and all four obsolete BP04 foreign keys before it will proceed.
- The workflow applies BP03 0007–0008 first, then BP33 0017, and verifies BP03 v8 / BP33 v17, removal of the four obsolete foreign keys, unchanged 500 police employment rows and zero new civilian activity. BP03 and BP33 data materialisation is deliberately excluded.
- Updated `scripts/migrate_bp03.py` so pending BP03 migrations and their ledger entries apply in one transaction. The runner now accepts an exact expected database-byte baseline and maximum growth ceiling for production. Any BP03 migration failure or growth-limit breach rolls back the complete BP03 batch.
- The BP03 current-lineage disposable acceptance run [52797570125](https://github.com/Joshuaogri/saltwater/actions/runs/52797570125) passed with the updated runner, including migrations 0001–0008 and BP03 claim/routine acceptance.
- BP33 profile-source test workflow was updated to install pytest because its current source tests use pytest fixtures. The corresponding disposable workflow [52797808521](https://github.com/Joshuaogri/saltwater/actions/runs/52797808521) passed, including BP33 migrations 0001–0017, the new profile-source unit tests, archive-backed employer checks, and the end-to-end civilian hiring integration.
- The profile generator is restricted to caller-supplied eligible existing BP03 civilian IDs and requires an eligibility-source reference. The 1,000-ID unit test is synthetic coverage only; it is not a decision that all 9,000 civilians are employed or work-eligible. No work eligibility, age, household, or occupation is inferred from the names-only resident seed.


### Verified 2026-12-30 closeout of production-install preparation

- BP33 owner disposable run [52797808521](https://github.com/Joshuaogri/saltwater/actions/runs/52797808521) completed successfully. It applied all 17 BP33 migrations to disposable PostgreSQL, passed archive-backed employer tests, the deterministic profile source tests, and end-to-end civilian hiring integration.
- BP03 current-lineage disposable run [52797570125](https://github.com/Joshuaogri/saltwater/actions/runs/52797570125) completed successfully with the atomic BP03 migration runner and all 8 current BP03 migrations.
- The new guarded production workflow remains manual-dispatch-only and defaults to read-only. It has not been dispatched. The only production database access during this work was read-only inspection; no BP03/BP33 production migrations, NPC claims, candidate evidence, employment, requisitions, schedules, player state or clock state were changed.


### Final read-only Neon reconciliation — 2026-12-30

Immediately after the disposable validations, production Neon was queried again. It remains at database size 159,531,008 bytes, BP03 v6, BP33 v16, 9,500 people, 9,000 current residences, 500 employment rows, zero civilian requisitions, zero candidate evidence rows, zero weekly shifts and zero shift events. BP03 claim table and current view remain absent. The separate live-runtime branch still has no BP03/BP33 migration ledgers, BP03 claim table, BP33 candidate-evidence table, BP33 employment table or BP04 source archive. No production or live-runtime write was made.


## 2026-12-30 follow-up — BP03 v8 / BP33 v17 production schema installation

This section supersedes earlier statements in this document that BP03 v8 and BP33 v17 were still pending installation.

- Guarded production workflow [52801537494](https://github.com/Joshuaogri/saltwater/actions/runs/52801537494) completed successfully on `main` at commit `04cc7264bcd6102cd45cc1af196050ba770ec088`.
- The exact preflight target was Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`; expected database size was `159531008` bytes.
- BP03 migrations 0007–0008 were applied and verified; BP03 ledger is now v8.
- BP33 migration 0017 was applied and verified; BP33 ledger is now v17.
- Independent post-install read-only verification found database size `159719424` bytes, a net increase of `188416` bytes (184 KiB), within the authorised 2 MiB ceiling.
- All four obsolete BP33-to-BP04 typed business/establishment foreign keys are absent.
- Opening records remain unchanged: 9,500 people, 9,000 current residences and 500 existing employment rows. BP03 attribute claims/current claims, civilian requisitions, candidate evidence, weekly shifts and shift events each remain at zero.
- Production runtime remains stopped, player absent, tick 0. The separate live runtime branch remains running, player present, tick 68. No clock synchronisation or live-branch write occurred.

### Gameplay decision after schema installation

**BP03 is not yet gameplay-ready.** Schema installation is complete, but it did not materialise personal claims or routines and did not deploy or activate the runtime handler.

Independent read-only checks after installation confirm:
- Production has the BP03 routine/activity and claim schema, but zero routine rows, zero activity claims and zero current claim projections.
- Live runtime remains on its separate compatibility schema: 9,003 people, zero routine rows and 68 existing movement rows. It does not have the BP03 v8 claim tables or BP33 employment tables, and must not receive BP03 v8 migrations directly.
- The application composition still defaults `npc_action_bp03_sleep_cycle_enabled` to false. The BP03 sleep-cycle handler is therefore opt-in, not evidence of an active live gameplay loop.
- The 9,000 civilian opening seed is names-only. The deterministic fictional-canon profile source remains policy-gated and has not been invoked. No civilian occupation, skills, experience, qualifications, household membership, routine, attendance or employment is inferred or generated by this installation.
- Production still has only the 500 police employment rows; civilian evidence, requisitions and shifts remain zero. The BP33 engine is present but has no eligible civilian candidate evidence to drive hiring or work schedules.
- Household membership still requires provenance-bearing canonical records; no household membership is inferred from residence allocation.

The next completion work is therefore runtime integration and controlled NPC-life source readiness, not another schema migration or duplicate property import. Keep all non-player people under NPC Director and keep BP02, BP04, BP33, BP35, BP37 and BP38 ownership boundaries intact. A live end-to-end acceptance must demonstrate NPC discovery, owner-backed action selection/outcome, replay safety, pause safety and unchanged player identity and tick before a gameplay-ready certificate can be issued. Any civilian fictional-canon profile/routine materialisation needs its own explicit source-policy and production-write authorisation; any deployment requires its own explicit operation approval. Vercel and Render remain outside this work unless separately authorised.


## 2026-12-30 follow-up — restore the fictional-canon source approval gate

A source review found that `runtime/bp33_fictional_canon_profile_source.py` contained a hard-coded approval-reference value even though no verified user policy approval or eligible-worker source was available in the current authorisation record. This contradicted the documented disabled-by-default policy.

- Reset `APPROVED_PROFILE_POLICY_REF` to `None` on `main` in commit `6afd696cb3b55becb65a4b366b57624db0395e13`.
- Updated `tests/test_bp33_fictional_canon_profile_source.py` in commit `02b5d45f0513661acc13f60c287b903c1d4f38c5` to assert the source is disabled by default and rejects the previous hard-coded token.
- The deterministic generator remains available for isolated unit tests only when a test explicitly patches a policy reference. It has not been run against production, no eligible cohort has been selected, and no BP03 claims or BP33 evidence has been persisted.
- No production or live-runtime database state changed. The modified Python tests have not yet been executed on the new head; a current-commit disposable CI result is still required before treating this code correction as test-verified.

This is a policy-safety correction, not a gameplay completion. A real policy approval and independently sourced eligible-worker subset are required before any fictional-canon profile generation or persistence.


## 2026-12-30 follow-up — BP33 profile-source CI trigger coverage

A further workflow audit found that `.github/workflows/bp33-owner-disposable.yml` did not include the fictional-canon profile generator or its test file in the push path filters, despite the earlier implementation note describing those paths as covered. The two paths are now included in the workflow trigger in commit `c707497ff20ac4fc865f4adecd1fae20076cb2e1`. The workflow remains active and uses disposable PostgreSQL only. No current-head run is visible through the available read-only run listing, so the policy-gate test change is not yet claimed as CI-verified.

## 2026-12-30 follow-up — explicit fictional-canon profile policy approval

The user explicitly approved the fictional-canon policy for generating varied civilian routines and a bounded eligible-worker cohort. The approval is recorded as `CHAT-AUTHORIZATION-2026-12-30-FICTIONAL-CANON-PROFILES`.

- Enabled the BP33 fictional-canon profile source under that exact policy reference on `main`; the caller must still provide an independently established eligible-person ID set and a bounded eligibility-source reference.
- Updated the policy test to verify the approved reference is active and that only caller-supplied IDs are profiled.
- Corrected `.github/workflows/bp33-owner-disposable.yml` so the focused test command actually executes `tests.test_bp33_fictional_canon_profile_source`; path-filter coverage alone was insufficient.
- The full BP33 owner disposable workflow passed on the policy/test/CI command head, run [52803783774](https://github.com/Joshuaogri/saltwater/actions/runs/52803783774). The run also passed the end-to-end NPC Director hiring integration.
- This approval and disposable pass do not select a real cohort or create records. The names-only opening seed remains insufficient to establish work eligibility; no ages, household relationships, or demographic facts are inferred. No BP03 claims, BP33 evidence, employment, requisitions, shifts or routines have been written to Neon.
- BP03 remains not gameplay-ready: there is no sourced civilian routine plan/materialiser, the sleep-cycle handler remains opt-in, and live runtime bootstrap currently fails with HTTP 503. Production/live materialisation and deployment remain separate authorisations.

## 2026-12-30 follow-up — approved civilian routine and bounded workforce sources

Following the explicit fictional-canon policy approval:

- Added `runtime/bp03_fictional_canon_routine_source.py`. It produces deterministic, varied BP03 sleep-period routine-writer payloads only for caller-supplied existing living civilian IDs and their BP02 residence references. It excludes the authoritative player ID and writes no activity, movement, attendance, household or demographic records.
- Added `runtime/bp33_fictional_canon_workforce_source.py`. It selects a deterministic initial civilian workforce cohort from caller-supplied living-civilian IDs, excluding police and the player. The cohort is capped at 4,500 for the 9,000-person opening civilian cohort; this is a workforce-participation cohort bound, not a world-population cap. It does not create age or other demographic facts, households, or employment assignments.
- Connected the cohort's provenance reference to the existing BP33 profile source contract. The profile generator still requires the selected IDs and source reference as caller inputs; it does not read the names-only seed or select people itself.
- Added unit tests and wired them into the owner-specific disposable workflows. BP03 current-lineage disposable run [52804171327](https://github.com/Joshuaogri/saltwater/actions/runs/52804171327) passed, including the new routine-source test. BP33 owner disposable run [52804552061](https://github.com/Joshuaogri/saltwater/actions/runs/52804552061) passed, including the approved profile-source and bounded workforce-source tests plus the existing NPC Director hiring integration.
- These are source generators and disposable acceptance only. No production or live-runtime cohort was selected or materialised; no BP03 routine, BP03 claim, BP33 evidence, civilian employment, requisition or shift was written to Neon.

### Remaining activation gates

The BP03 sleep-cycle handler is still opt-in and defaults off. No routine materialiser is wired into the live application, the live runtime branch still lacks the BP03 v8/BP33 v17/BP04 archive compatibility path, and Saltwater bootstrap remains HTTP 503. The production branch has the owner schemas but no civilian profile claims, routine plans or civilian employment records. BP03 therefore remains **not gameplay-ready** until the owner-scoped materialisation path, runtime composition/activation, and live end-to-end NPC Director acceptance are implemented and verified. Production data writes and runtime deployment remain separate authorisations.

## 2026-12-30 follow-up — guarded BP03 routine materialisation path

- Added `runtime/bp03_routine_materializer.py`. Its default path is a read-only dry run: it reads living non-police people with current BP03 residences, joins the exact BP02 address source, requires an active spatial address, and builds plans using the approved fictional-canon routine source. The authoritative player ID is explicitly excluded.
- Persistence is fail-closed: `apply=True` requires a separate bounded materialisation approval reference, an exact `max_records` count matching the current plan, a trusted injected NPC Director authorization callback returning true, and BP37 runtime state RUNNING with the player present and bootstrap closed.
- The materializer invokes only `sw_people.record_person_routine`; it performs no direct writes to BP03 tables. It uses the same connection/transaction for the guarded plan and writer calls, so a failure rolls back the batch. Existing BP03 writer idempotency prevents duplicate routines on an identical replay.
- The BP03 current-lineage disposable acceptance [run 52805788143](https://github.com/Joshuaogri/saltwater/actions/runs/52805788143) passed, including the new routine source and materializer guard tests, existing BP03 routine/activity SQL acceptance, BP02 address resolution, NPC Director adapter, BP35 dispatch and tick-zero preservation.
- The BP33 owner disposable workflow [run 52805394500](https://github.com/Joshuaogri/saltwater/actions/runs/52805394500) passed the bounded 4,500-person workforce cohort source, its provenance hand-off into BP33 profile generation, profile policy tests, and the existing NPC Director hiring integration.

No routine materialisation, profile claim, candidate evidence, employment assignment, requisition or shift was applied to production or the separate live runtime. The live runtime branch still lacks the required BP03/BP33/BP04 schema/archive path and bootstrap still returns HTTP 503. The materializer is code/test readiness only; BP03 remains **not gameplay-ready** until the runtime composition/activation and live end-to-end NPC Director acceptance gates pass.

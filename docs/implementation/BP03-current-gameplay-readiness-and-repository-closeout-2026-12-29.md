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

The current `main` branch contains BP03 domain migration 0006 for effective-dated person routines and sourced movement history, plus a disposable-only BP03 v7 proposal for append-only wake-up outcomes. The current-lineage disposable workflow applies BP02 through v10 and BP03 through v7; production remains at BP03 v6. The old closeout incorrectly described routines and movement as proposal-only. This document supersedes that outdated assessment.

Default production remains at BP02 domain migrations 0001–0010 and BP03 domain migrations 0001–0006. The BP02 v10 resolver permission and BP03 v6 routine/movement schema are installed. BP03 v7 exists on `main` and is disposable-tested only; it has not been approved or applied to either Neon branch. Direct SELECT on BP02 feature/entity tables remains denied, as intended. The distinct `saltwater-game-runtime` branch was modified only by the separately approved additive BP03 compatibility bridge; its existing schema, 68 movement records, player identity and tick were preserved.

## 2. Current repository evidence

| Item | Current `main` evidence | Status |
|---|---|---|
| BP03 v6 | `db/domain-migrations/bp03/0006_bp03_person_routines_and_movement.sql` | Installed on default production |\n| BP03 v7 (proposed) | `db/domain-migrations/bp03/0007_bp03_persistent_person_activity.sql` | Present on `main`; disposable acceptance only; not installed in Neon |
| BP02 v10 | `db/domain-migrations/bp02/0010_bp02_z_bp03_location_resolver_grant.sql` | Present |
| Routine/movement acceptance | `tests/database/bp03_routines_movement_acceptance.sql` | Present |
| Legacy runtime compatibility bridge | `db/domain-migrations/bp03-runtime-compat/0001_bp03_legacy_runtime_spatial_bridge.sql` | Installed on live runtime branch; 68/68 movement mappings verified |
| Single-player NPC identity | Every canonical person except the authoritative player-bound person is an NPC, regardless of occupation or rank | Implemented in `runtime/postgres_npc_action_population.py`; regression test covers civilian, police, employed official and nonresident NPCs |
| BP03 routine prerequisite evidence | `runtime/postgres_npc_action_evidence.py` consumes the schema-aware BP03 activity reader and accepts only an explicit `sleep`/`sleep_period` routine for `has_sleep_period`; missing or unknown routines remain unavailable, never inferred. It reads same-day persisted activity events to prevent repeatedly scheduling an already-completed wake-up. |\n| BP03 wake-up owner handler | `runtime/bp03_npc_wake_up.py` | Added a narrow BP03 handler injected through the shared BP35 NPC action dispatcher; it rechecks the BP37-local sleep schedule and writes only through the BP03 owner function. No generic activity outcome is fabricated. |
| NPC population/activity evidence adapter | `runtime/postgres_npc_action_population.py` | Schema-aware legacy/current reader; player excluded through authoritative binding; resident roles preserved; read-only routine and latest-movement evidence supported on canonical tables and live compatibility views; focused tests pass in [run 52767733084](https://github.com/Joshuaogri/saltwater/actions/runs/52767733084) |
| Current disposable workflow | `.github/workflows/bp03-current-lineage-disposable.yml` | Active; includes BP02 v10 and BP03 v7; no production target |
| Production migration source commit | `b9692f027232b09c547b76764c84e67df4756dfd` | Guarded production migration and post-install verification succeeded |
| Prior successful acceptance | Run [52623872599](https://github.com/Joshuaogri/saltwater/actions/runs/52623872599), commit `b24edd112244b95e9eb09394610d1ab805f15f8a` | Historical pass only; predates v6 and current BP02 v10 acceptance |
| Latest BP03 v7 current-lineage acceptance | Run [52776687713](https://github.com/Joshuaogri/saltwater/actions/runs/52776687713), commit `c6aa2717a80ef65bf0c2c8885dbc8af9d77417e4` | **SUCCESS** — 28 steps; applies BP03 v7 only to disposable PostgreSQL and verifies append-only wake-up outcomes, exact replay, duplicate-day rejection, player exclusion, pause safety, BP35 dispatch, BP37 schedule evidence, and tick-zero rollback. Subsequent exact-replay hardening is awaiting its next CI run. |
| Latest complete fast-feedback verification | Run [52770691451](https://github.com/Joshuaogri/saltwater/actions/runs/52770691451), commit `505736d9eec287d2cc6ba9261dad4647ff2ba746` | **SUCCESS — 43/43 jobs**; includes compile, universal non-player NPC identity regression, BP03 routine-evidence adapter tests and the NPC action catalogue group. Earlier run [52770168872](https://github.com/Joshuaogri/saltwater/actions/runs/52770168872) was cancelled by `cancel-in-progress`; the workflow now queues instead of cancelling an active verification run. |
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
| NPC daily-life action execution | NOT READY — the generic base-action fallback is now disabled: the shared supervisor factory requires both trusted owner prerequisite and outcome callbacks before enabling base actions; civilian extension domains remain unavailable without their own owner handlers. Focused regression group and complete fast-feedback workflow passed in run [52772019399](https://github.com/Joshuaogri/saltwater/actions/runs/52772019399) on commit `86d587cb8f805bc6a1eb6dff6df53e52b1850856` (43/43 jobs), including proof that a stub handler cannot activate an unimplemented civilian action and that base actions require injected owner callbacks. Implemented BP10/BP11 extensions remain separately owner-backed. The BP03 `has_sleep_period` prerequisite now requires an explicit sleep routine on the current configured weekday after its scheduled end; focused BP03 tests passed in run [52772758990](https://github.com/Joshuaogri/saltwater/actions/runs/52772758990). A narrow persistent wake-up handler and BP03 v7 append-only outcome function have since been added to `main`; the current-lineage disposable run [52776687713](https://github.com/Joshuaogri/saltwater/actions/runs/52776687713) passed the owner-function and BP35 dispatch tests. This does not activate NPC actions in the live application or install v7 in Neon. |
| Overall BP03 gameplay readiness | **NOT READY — population reader and runtime compatibility are repaired, but routines, household/property links, police-cohort reconciliation and end-to-end NPC gameplay remain** |

## 7. Required completion gates

1. Keep the passing current-lineage disposable workflow wired to BP02/BP03 migration and test changes; rerun it on subsequent changes.
2. Keep the additive live-runtime bridge and its disposable preservation suite under regression; the bridge is installed, and the remaining task is to connect routine/movement evidence to NPC behaviour without taking ownership from BP02, BP33, BP35 or BP37.
3. Complete BP04 typed materialisation separately, with a measured database-growth estimate and explicit approval. Do not substitute archive presence for operational property rows.
4. Materialise sourced BP36 household and membership records where source data supports them; wire BP03 person references to BP36's BP38 canonical-record store, and validate any BP04 premises references against operational BP04 data. Never infer household membership from a shared address. Test the exact BP02/BP04 address crosswalk and all 9,000 resident allocations.
5. Restore Saltwater plugin sign-in (currently HTTP 503), reconcile the live branch's police-personnel cohort against BP06 without importing or duplicating identities, then run a controlled live integration test proving NPC Director population discovery, eligible action selection, BP03/BP33-owned outcome, idempotent replay, pause/resume, and unchanged ownership of BP35 events and BP37 time.
6. Publish a final BP03 gameplay-ready certificate only after all required gates pass.

**Current closeout:** BP02 v10 and BP03 v6 are installed and verified on default production. The additive live-runtime compatibility bridge is installed; all 68 existing movement rows have spatial mappings and the runtime remains at tick 68 with the player present. The schema-aware population adapter and current-lineage disposable acceptance pass. BP03 is still not gameplay-ready: routine records are absent on both branches and default-production movement records are also zero; the live branch has only three police personnel records versus 500 on default production; BP04 operational property data and household membership records remain unseeded; the new BP03 wake-up owner handler is tested but not wired into the running application, and other NPC daily-life actions remain disabled without owner handlers; and Saltwater sign-in still returns HTTP 503. No population data or simulation clock was altered by this audit or the bridge verification.

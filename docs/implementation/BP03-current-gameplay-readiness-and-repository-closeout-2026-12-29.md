# BP03 current gameplay-readiness and repository closeout — 2026-12-30

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Production migration source commit:** `b9692f027232b09c547b76764c84e67df4756dfd`  
**Closeout documentation commit:** `e14abf27237fec710ed5c03a30a8842fe892a331`  
**BP03 blueprint status update:** `2f0abd2b4971f06ab241a681543de24cfc7bb651`  
**Production target:** Neon `misty-breeze-20463094 / br-still-cloud-bdvaw8u4 / neondb`  
**Scope:** Current BP03 migrations and tests, BP02 resolver dependency, acceptance workflow, production installation state, BP02/BP04/BP33/BP35/BP37/NPC Director boundaries.  
**Production writes:** BP02 domain migration v10 and BP03 domain migration v6 were applied to the exact default production branch through guarded GitHub Actions run [52748642418](https://github.com/Joshuaogri/saltwater/actions/runs/52748642418). No seed, import, player change, tick change, Vercel build/deployment or Render operation was performed.

## 1. Decision

**BP03 v6 is now installed and verified on the default Neon production branch. BP03 is still not fully gameplay-ready because the separate live runtime branch has an older, incompatible BP03/BP02 schema, and BP04 operational property and household interfaces remain incomplete.**

The current `main` branch contains BP03 domain migration 0006 for effective-dated person routines and sourced movement history, a dedicated acceptance test, and a current-lineage disposable workflow that applies BP02 through v10 and BP03 through v6. The old closeout incorrectly described routines and movement as proposal-only. This document supersedes that outdated assessment.

Default production now has BP02 domain migrations 0001–0010 and BP03 domain migrations 0001–0006. The BP02 v10 resolver permission and BP03 v6 routine/movement schema are installed. Direct SELECT on BP02 feature/entity tables remains denied, as intended. The distinct `saltwater-game-runtime` branch was not modified and still has its earlier schema and live tick.

## 2. Current repository evidence

| Item | Current `main` evidence | Status |
|---|---|---|
| BP03 v6 | `db/domain-migrations/bp03/0006_bp03_person_routines_and_movement.sql` | Present |
| BP02 v10 | `db/domain-migrations/bp02/0010_bp02_z_bp03_location_resolver_grant.sql` | Present |
| Routine/movement acceptance | `tests/database/bp03_routines_movement_acceptance.sql` | Present |
| Current disposable workflow | `.github/workflows/bp03-current-lineage-disposable.yml` | Active; includes BP02 v10 and BP03 v6 |
| Production migration source commit | `b9692f027232b09c547b76764c84e67df4756dfd` | Guarded production migration and post-install verification succeeded |
| Prior successful acceptance | Run [52623872599](https://github.com/Joshuaogri/saltwater/actions/runs/52623872599), commit `b24edd112244b95e9eb09394610d1ab805f15f8a` | Historical pass only; predates v6 and current BP02 v10 acceptance |
| Latest-head BP03 disposable acceptance | Run [52747177980](https://github.com/Joshuaogri/saltwater/actions/runs/52747177980), commit `cd9db5d2d7515f715d3a9873c8f6b558557a8037` | **SUCCESS** — all workflow steps passed, including BP02 v10, BP03 v6, routine/movement, source tests and tick-zero rollback |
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

The acceptance SQL exercises replay, conflicting routines, succession, movement endpoint resolution, chronology, immutable history, ACL boundaries, paused-state rejection and unchanged tick. These are repository test definitions, not a successful run result. The latest workflow has not yet been freshly dispatched and passed on the current main head.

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

### Separate live game runtime branch — read-only inspection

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
| `sw_geo.resolve_bp02_location(text)` | Absent |
| BP04 property tables | Absent |

The live runtime branch's existing routine and movement tables use a different legacy column contract from the new production BP03 v6 schema. In particular, its movement history uses `occurred_tick` / `recorded_tick` and has 68 existing records; BP03 v6 uses `effective_tick` and BP02-resolved spatial IDs. The v6 migration intentionally rejects pre-existing routine/movement relations rather than duplicating or overwriting them. **Do not apply BP03 v6 directly to this branch.** A separate additive compatibility migration and regression suite must preserve all 68 existing movement rows and the runtime's tick 68 before any runtime-branch write is considered.

A read-only `status` command through the Saltwater plugin returned bootstrap sign-in HTTP 503. No runtime command or game-state change occurred. Consequently, a live gameplay cycle could not be demonstrated during this audit.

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
| BP02 geography | BP03 stores stable location references and calls `sw_geo.resolve_bp02_location(text)`; BP02 owns spatial identity and geometry | v10 grant must be installed; current production grant is missing |
| BP04 property | BP03 residence references identify allocated source dwelling/property records; BP04 owns sites, buildings, premises, addresses, units and occupancy | Operational BP04 records are not materialised; no operational join can yet be certified |
| BP33 employment | BP33 owns employment, contracts, shifts and attendance; BP03 uses canonical person IDs and does not duplicate HR | Interface ownership is present; end-to-end Director outcome remains unproven |
| BP35 events | BP03 uses the shared event foundation and must not create a second event queue/history | Migration/test acceptance on current head remains outstanding |
| BP37 time/runtime | BP37 owns canonical simulation time and tick; BP03 reads the canonical tick and never advances it | Runtime is stopped in the inspected production state; live cycle not demonstrated |
| NPC Director | Population reader discovers canonical people and employment/police context; Director owns scheduling/orchestration | Full live cycle through eligibility, handler, domain commit, replay and pause/resume is not proven |

Household membership is still not implemented or installed. It must not be inferred from shared addresses or residence rows. If household gameplay is part of the approved BP03 scope, it needs its own BP03-owned model and acceptance tests before readiness can be declared.

## 5. Workflow disposition and execution blocker

The two legacy workflows `bp03-individual-simulation-acceptance.yml` and `bp03-household-address-acceptance.yml` remain retired as executable acceptance workflows because they reference deleted proposal/bootstrap paths. They are historical retirement notices, not active tests.

The replacement `.github/workflows/bp03-current-lineage-disposable.yml` is active and already has `workflow_dispatch`. It applies the current BP02/BP03 migration sequence to disposable PostgreSQL and runs the BP03 current-lineage and routines/movement tests.

**Current result:** the workflow was triggered by a commit to its own watched workflow path and completed successfully on current `main`. This removes the previous test-dispatch blocker for this acceptance cycle. Run 52747177980 is the authoritative current BP03 disposable acceptance; the older run 52623872599 remains historical evidence only.

## 6. Readiness matrix

| Layer | Decision |
|---|---|
| Population identity/accounting | READY — production verified |
| 9,000 resident assignments and BP02 address/parcel crosswalk | READY — production verified |
| BP03 routine/movement implementation | INSTALLED ON DEFAULT PRODUCTION; disposable acceptance passed; live runtime branch compatibility pending |
| BP02 resolver consumer grant | INSTALLED AND VERIFIED ON DEFAULT PRODUCTION |
| BP04 operational property join | NOT READY — zero operational records |
| Household membership | NOT IMPLEMENTED / NOT READY — BP36 household authority and BP04 operational property dependency remain absent |
| BP33 employment ownership boundary | INTERFACE PRESENT; end-to-end gameplay unproven |
| BP35/BP37 event and time boundaries | FOUNDATIONS PRESENT; live integration unproven |
| NPC Director civilian gameplay | NOT PROVEN end-to-end |
| Overall BP03 gameplay readiness | **NOT READY — default production schema installed, but live runtime compatibility, household/property and NPC gameplay gates remain** |

## 7. Required completion gates

1. Keep the passing current-lineage disposable workflow wired to BP02/BP03 migration and test changes; rerun it on subsequent changes.
2. Design and test an additive compatibility migration for the separate live runtime branch. It must preserve all 68 movement rows, retain tick 68, avoid duplicate routine/movement relations, and provide the BP02 resolver interface required by current BP03. Do not apply it to the live branch without separate explicit approval.
3. Complete BP04 typed materialisation separately, with a measured database-growth estimate and explicit approval. Do not substitute archive presence for operational property rows.
4. Implement BP03's household membership link against the authoritative BP36 household model and BP04 occupancy/premises records. Never infer household membership from a shared address. Test the exact BP02/BP04 address crosswalk and all 9,000 resident allocations.
5. Restore Saltwater plugin sign-in (currently HTTP 503), then run a controlled live integration test proving NPC Director population discovery, eligible action selection, BP03/BP33-owned outcome, idempotent replay, pause/resume, and unchanged ownership of BP35 events and BP37 time.
6. Publish a final BP03 gameplay-ready certificate only after all required gates pass.

**Current closeout:** BP02 v10 and BP03 v6 are installed and verified on default production; the disposable BP03 acceptance passed. The separate live runtime branch remains active at tick 68 with its own older schema and 68 movement records. BP04 operational property data and household membership remain incomplete, and live NPC Director gameplay is not yet proven. No production population data or clock was changed by the migration.

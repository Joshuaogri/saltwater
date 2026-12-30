# BP03 current gameplay-readiness and repository closeout — 2026-12-30

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Verified repository head:** `cb54151837db3d70fadb750b8fe6dd59a5e167b8`  
**Production target:** Neon `misty-breeze-20463094 / br-still-cloud-bdvaw8u4 / neondb`  
**Scope:** Current BP03 migrations and tests, BP02 resolver dependency, acceptance workflow, production installation state, BP02/BP04/BP33/BP35/BP37/NPC Director boundaries.  
**Production writes:** None. No Neon production migration, seed, import, tick change, Vercel build/deployment or Render operation was performed.

## 1. Decision

**BP03 is implemented further in the repository than the previous closeout stated, but it is not yet production-installed or proven gameplay-ready.**

The current `main` branch contains BP03 domain migration 0006 for effective-dated person routines and sourced movement history, a dedicated acceptance test, and a current-lineage disposable workflow that applies BP02 through v10 and BP03 through v6. The old closeout incorrectly described routines and movement as proposal-only. This document supersedes that outdated assessment.

Production still has only BP03 migrations 0001–0005 and BP02 migrations 0001–0009. The BP02 v10 resolver permission and BP03 v6 routines/movement schema are absent. The current production privilege check confirms that `sw_people_owner` has schema USAGE on `sw_geo`, but does **not** have EXECUTE on `sw_geo.resolve_bp02_location(text)`; direct SELECT on BP02 feature/entity tables remains denied, as intended.

## 2. Current repository evidence

| Item | Current `main` evidence | Status |
|---|---|---|
| BP03 v6 | `db/domain-migrations/bp03/0006_bp03_person_routines_and_movement.sql` | Present |
| BP02 v10 | `db/domain-migrations/bp02/0010_bp02_z_bp03_location_resolver_grant.sql` | Present |
| Routine/movement acceptance | `tests/database/bp03_routines_movement_acceptance.sql` | Present |
| Current disposable workflow | `.github/workflows/bp03-current-lineage-disposable.yml` | Active; includes BP02 v10 and BP03 v6 |
| Current main head | `c2a88d871c8cd58329309b8e6dd8cb4b424e9e51` | Verified after closeout and acceptance updates |
| Prior successful acceptance | Run [52623872599](https://github.com/Joshuaogri/saltwater/actions/runs/52623872599), commit `b24edd112244b95e9eb09394610d1ab805f15f8a` | Historical pass only; predates v6 and current BP02 v10 acceptance |
| Latest-head BP03 acceptance | Run [52747177980](https://github.com/Joshuaogri/saltwater/actions/runs/52747177980), commit `cd9db5d2d7515f715d3a9873c8f6b558557a8037` | **SUCCESS** — all workflow steps passed, including BP02 v10, BP03 v6, routine/movement, source tests and tick-zero rollback |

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

## 3. Neon production evidence

The production facts below were read-only checked on branch `br-still-cloud-bdvaw8u4`.

| Check | Production result |
|---|---:|
| Canonical people | 9,500 |
| Usual residents | 9,000 |
| Active police-service people | 500 |
| Current residence rows | 9,000 |
| BP02 address/parcel references | 9,000 resolve; zero mismatches |
| BP03 domain migration ledger | Versions 1–5 only |
| BP03 v6 routine/movement tables | Absent |
| BP02 domain migration ledger | Versions 1–9 only |
| BP02 v10 resolver EXECUTE grant | Absent |
| `sw_people_owner` schema USAGE on `sw_geo` | Present |
| Direct SELECT on `sw_geo.bp02_feature` / `sw_geo.entity` | Denied, as intended |
| Runtime state row | Stopped; player absent; stored tick 0 |

The stored Neon tick is not the live application clock. No attempt was made to synchronize or alter either clock.

### BP04 property dependency

BP03 has 9,000 current residence references to BP04 source dwelling identifiers, but the BP04 operational property tables remain empty:
- `sw_property.unit_space`: 0
- `sw_property.property_site`: 0
- `sw_property.building`: 0
- `sw_property.premises`: 0
- `sw_property.street_address`: 0
- `sw_property.occupancy`: 0

The BP04 import datasets remain archive-only with zero loaded records. The property-world source archive is 10.21 MB compressed / 169.17 MB uncompressed for that dataset; the full BP04 archive is 30.99 MB compressed / 587.40 MB uncompressed. These are source archive sizes, not projected final database growth. No import was started. A measured/preflighted growth estimate is required before any large import.

Therefore BP03's BP02 geography crosswalk is reconciled, but the BP04 operational property join is not live in production.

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
| BP03 routine/movement implementation | IMPLEMENTED IN REPOSITORY; production install and latest acceptance pending |
| BP02 resolver consumer grant | REPOSITORY READY; production install pending |
| BP04 operational property join | NOT READY — zero operational records |
| Household membership | NOT IMPLEMENTED / NOT READY |
| BP33 employment ownership boundary | INTERFACE PRESENT; end-to-end gameplay unproven |
| BP35/BP37 event and time boundaries | FOUNDATIONS PRESENT; live integration unproven |
| NPC Director civilian gameplay | NOT PROVEN end-to-end |
| Overall BP03 gameplay readiness | **NOT READY — production and gameplay acceptance gates remain** |

## 7. Required completion gates

1. Keep the passing current-lineage disposable workflow wired to BP02/BP03 migration and test changes; rerun it on subsequent changes.
2. Install BP02 v10 and BP03 v6 into Neon production only after the disposable run passes, the migration checksums and target are confirmed, and the production write has explicit guarded approval.
3. Complete BP04 typed materialisation separately, with a preflighted database-growth estimate and explicit approval. Do not substitute archive presence for operational property rows.
4. Decide and implement household membership only if it remains an approved BP03 gameplay requirement; never infer households from addresses.
5. Run a controlled runtime integration test proving NPC Director population discovery, eligible action selection, BP03/BP33-owned outcome, idempotent replay, pause/resume, and unchanged ownership of BP35 events and BP37 time.
6. Publish a final BP03 gameplay-ready certificate only after all required gates pass.

**Current closeout:** repository implementation advanced; production installation incomplete; operational BP04 property dependency incomplete; live gameplay not proven. No production writes or clock changes were made in this update.

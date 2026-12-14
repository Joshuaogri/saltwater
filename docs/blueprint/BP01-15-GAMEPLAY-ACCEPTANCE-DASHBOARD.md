> **HISTORICAL ACCEPTANCE SNAPSHOT — not the active completion authority after 2026-12-01.** The canonical structure is BP01–BP44 under [SW-CANON-003](decisions/SW-CANON-003-restore-44-blueprint-framework.md). The 33-test BP01–BP15 suite is retained as supplementary evidence only and cannot replace original BP01–BP44 criterion/test catalogues.

# Historical BP01–BP15 Gameplay Acceptance Dashboard

**Snapshot:** 2026-12-01  
**Active scope:** BP01–BP15 only  
**Acceptance authority:** [Consolidated BP06–BP15 requirements and acceptance](BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md)  
**Scope authority:** [Streamlined BP01–BP15 scope](SALTWATER-STREAMLINED-BP01-15-SCOPE.md)

## How to read

- BP01–BP05 are retained under their existing specifications and acceptance records; this new dashboard does not reopen them.
- BP06–BP15 each have three essential acceptance tests: core gameplay, integration, and continuity/integrity.
- Three shared end-to-end tests cover the complete police gameplay loop, NPC/world continuity and save/load integrity.
- Status vocabulary: **Not run**, **Pass**, **Fail**, **Blocked**.
- A pass requires reproducible evidence. Legacy scenario counts and green workflows do not automatically prove a new consolidated test.
- The 33-test suite is a reduced acceptance target, not a claim that all tests have been run or passed.

## Summary

| Measure | Current |
|---|---:|
| Active blueprint divisions | 15 |
| Retained divisions (BP01–BP05) | 5 |
| Consolidated divisions (BP06–BP15) | 10 |
| New division-level acceptance tests | 30 |
| Shared whole-game acceptance tests | 3 |
| Total new consolidated acceptance tests | 33 |
| New consolidated tests passed | 9 |
| New consolidated tests failed | 0 recorded at baseline |
| New consolidated tests not yet reconciled | 24 |

Nine new consolidated tests are now individually mapped to reproducible evidence (BP06, BP07 and BP08). The remaining 24 tests have not yet been reconciled; this does **not** mean no implementation or legacy test evidence exists.

## BP01–BP05 retained baseline

| BP | Division | Current blueprint position |
|---|---|---|
| BP01–BP04 | Foundations, geography, population and built world | Retained under their approved specifications; not reopened by the BP01–BP15 consolidation. |
| BP05 | Police Architecture | **CORE ARCHITECTURE VERIFIED; FORMAL CLOSEOUT PARTIAL.** The institutional structure, hierarchy, posts, command continuity, controlled reorganisation and Chief lifecycle have passed focused disposable acceptance. The 500-person opening cohort and NPC career foundations are also evidenced in disposable workflows. Remaining closeout items are cross-blueprint owner/interface evidence, including funded-post boundary, qualifications, workforce reconciliation and selected restricted-read/interagency traceability. These belong to their owning divisions and must not become duplicate BP05 subsystems. See [BP05 closeout reconciliation](../implementation/BP05-closeout-reconciliation-2026-11-30.md). |
 
BP05 is frozen against feature expansion: do not reopen, redesign or duplicate its architecture. “Core architecture verified” does not mean every cross-blueprint acceptance criterion is closed. The closeout record currently classifies 38 of 49 criteria as Verified, 3 Partial, 6 Blocked by external owner/scope interfaces and 2 Not evidenced external interagency interfaces; the 41 BP05-owned/shared criteria are 92.7% strictly verified. These figures are the latest recorded criterion-level audit, not a claim that BP05 has 100% acceptance.

## Completion percentages — evidence-based snapshot (2026-12-01)

**Interpretation:** A percentage counts only individually verified acceptance criteria/tests. For BP01–BP05 the denominator is the existing criterion inventory. For BP06–BP15 it is the three consolidated minimum gameplay acceptance tests per division. These two bases are shown explicitly and must not be mistaken for a single uniformly weighted project score. A 0% verified-acceptance result means no consolidated test has yet been evidenced; it does **not** mean no code or prior work exists.

| BP | Division | Verified completion | Basis | Wider status / qualification |
|---|---|---:|---|---|
| BP01 | Game Identity, Foundations and Governing Rules | **N/A** | 47 criteria inventoried; criterion-to-evidence reconciliation not complete | Foundational work exists; not defensibly measurable yet. |
| BP02 | Sovereign City-State and Geographical Architecture | **100%** | 37/37 criteria passed | Accepted geography baseline; map/property atlas presentation is a separate cartographic deliverable. |
| BP03 | Population and Individual Simulation | **N/A** | 51 criteria inventoried; criterion-to-evidence reconciliation not complete | Population/identity implementation evidence exists; full criteria traceability is outstanding. |
| BP04 | Built World, Property, Businesses and Organisations | **100%** | 48/48 criteria passed | Strict criterion audit passed; source-data breadth and map presentation continue to be maintained. |
| BP05 | Police Architecture | **77.6%** | 38/49 criteria verified | Core architecture verified and frozen; 3 partial, 6 blocked by external owner/scope interfaces and 2 interagency criteria not evidenced. |
| BP06 | Police Personnel and Careers | **100%** | 3/3 consolidated gameplay tests passed | Verified against approved minimum gameplay scope. |
| BP07 | Police Units, Deployment and Resources | **100%** | 3/3 consolidated gameplay tests passed | Wider division remains **PARTIAL**: shift/duty assignment and broader patrol gameplay remain. |
| BP08 | Patrol, Communications and Incident Response | **100%** | 3/3 consolidated gameplay tests passed | Verified against approved minimum gameplay scope. |
| BP09 | Crime Model and Crime Generation | **0%** | 0/3 consolidated gameplay tests passed | Generator, storage, atomic writer and trusted service implemented; integrated disposable acceptance pending. |
| BP10 | Casework and Investigations | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |
| BP11 | Evidence and Forensic Examination | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |
| BP12 | Arrests, Warrants and Custody | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |
| BP13 | Legal Proceedings and Outcomes | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |
| BP14 | Simulation Runtime, Time and NPC Behaviour | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |
| BP15 | Player Interface, Records and Game Continuity | **0%** | 0/3 consolidated gameplay tests evidenced | Acceptance reconciliation outstanding; not a claim of zero implementation. |

**Do not average these figures into a single project percentage:** BP01 and BP03 are not yet measurable, BP01–BP05 use criterion counts, and BP06–BP15 use the consolidated minimum gameplay test set. BP07's 100% refers only to its three minimum tests; its wider division remains partial.

## BP06–BP15 status

| BP | Division | Required tests | Pass | Fail | Not run | Status |
|---|---|---:|---:|---:|---|
| BP06 | Police Personnel and Careers | 3 | 3 | 0 | 0 | VERIFIED against all three consolidated acceptance tests; recruit/career lifecycle, role eligibility and service/career continuity/history pass; [reconciliation](../implementation/BP06-consolidated-reconciliation-2026-11-30.md) |
| BP07 | Police Units, Deployment and Resources | 3 | 3 | 0 | 0 | PARTIAL wider implementation; all three consolidated acceptance tests pass; shift/duty assignment and broader patrol gameplay remain; [reconciliation](../implementation/BP07-consolidated-reconciliation-2026-11-30.md) |
| BP08 | Patrol, Communications and Incident Response | 3 | 3 | 0 | 0 | VERIFIED against all three consolidated acceptance tests; call-to-response, world integration and incident continuity pass. |
| BP09 | Crime Model and Crime Generation | 3 | 0 | 0 | 3 | NOT RUN; generator, canonical payload adapter, restricted storage, atomic BP12/BP02 writer, trusted PostgreSQL runtime service and regression tests implemented; disposable end-to-end SQL/Python CI pending; [reconciliation](../implementation/BP09-consolidated-reconciliation-2026-12-01.md) |
| BP10 | Casework and Investigations | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP11 | Evidence and Forensic Examination | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP12 | Arrests, Warrants and Custody | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP13 | Legal Proceedings and Outcomes | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP14 | Simulation Runtime, Time and NPC Behaviour | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP15 | Player Interface, Records and Game Continuity | 3 | 0 | 0 | 3 | Not yet reconciled |

## BP06 detailed test evidence

| ID | Test | Status | Evidence note |
|---|---|---|---|
| BP06-AT-01 | NPC recruit/personnel and career lifecycle; consistent personnel and career views | Pass | PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 11, verifies NPC recruitment, supervisor linkage, recruit-to-probationary-to-established progression, current personnel/career agreement, exact replay, initial Constable rank controls and authorised Patrol appointment with BP08 membership. |
| BP06-AT-02 | Eligible officer can be assigned; inactive/unavailable/unqualified officer is rejected | Pass | PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 12, verifies leave blocks appointment, missing/unverified BP32 qualification references block Investigator appointment, and a verified reference permits it with exact replay. |
| BP06-AT-03 | Material personnel/career transition updates current state and preserves history | Pass | PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 13, verifies leave/return, authorised post transfer, rank closure, current service/post/rank projections, exact replay and retained append-only history. |

**BP06 result:** All three consolidated BP06 acceptance tests pass in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), steps 11–13. BP06 is VERIFIED against its approved minimum gameplay scope.


## BP07 detailed test evidence

| ID | Test | Status | Evidence note |
|---|---|---|---|
| BP07-AT-01 | Deployable unit gameplay: eligible staffed unit, command/supervision, required resources and verified availability | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25: two Patrol members including one substantive Sergeant supervisor, effective availability, ready resources and dispatch eligibility; BP11 authorised creation succeeds. |
| BP07-AT-02 | BP05/BP06 integration: only eligible personnel and available/equipped units can be assigned/deployed | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, exercises BP05 rank/post eligibility, BP06 active personnel, BP08 memberships and BP09 resources through BP11 creation. It rejects unavailable Traffic, an understrength Patrol crew and a second active deployment reusing the assigned crew; exact creation replay returns the original event. |
| BP07-AT-03 | Deployment continuity: issue, acknowledgement, status, return/closure without officer/vehicle double-booking | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, verifies issue through return, crew release, restored availability and crew double-booking rejection. Step 22 verifies explicit vehicle reservation, exact replay, rejection of a competing deployment, automatic release on terminal completion and reuse by a subsequent deployment. |

**BP07 result:** All three consolidated gameplay tests pass. BP07 remains PARTIAL as a wider division because shift/duty assignment and broader patrol gameplay remain incomplete. See [BP07 consolidated reconciliation](../implementation/BP07-consolidated-reconciliation-2026-11-30.md).

### BP08 consolidated acceptance results

| Test | Acceptance | Status | Evidence |
|---|---|---|---|
| BP08-AT-01 | A police call creates an incident that is triaged, assessed, allocated, dispatched, answered, attended and resolved | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, verifies police-call source, incident state progression, BP11 dispatch lifecycle, field activity, arrival and resolution. |
| BP08-AT-02 | Canonical location, people, unit readiness, movement and arrival agree across world/police systems | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 25, verifies canonical HQ/hospital/road identity references, active crew, ready Patrol unit/resources, movement checkpoints and arrival at the incident location. |
| BP08-AT-03 | Incident source, material updates, current state and history survive continuity/reopen operations | Pass | PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), step 24, verifies police-call source lineage, canonical incident location, state history, idempotent intake, closure/reopen and retained event records. |

**BP08 result:** All three consolidated gameplay tests pass. BP08 is VERIFIED against its approved minimum gameplay scope.

### BP07 NPC staffing lifecycle foundation (2026-12-01)

Proposals 0089–0092 now provide disposable-tested controlled NPC authorised-post appointment, immutable rank-history closure, post-vacating and atomic inter-unit transfer. The transfer acceptance moves a Constable-level NPC from Patrol to Traffic, checks old/new BP08 membership intervals, exact replay, preservation of rank/career history, and successor reuse of the vacated Patrol post. Full BP05 disposable workflow [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550) passed these NPC lifecycle steps. This was an earlier implementation snapshot. The later PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), steps 19 and 22, supersedes it: all three consolidated BP07 acceptance tests now pass in PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128), steps 22 and 25.
 
### BP07 effective-tick unit readiness and supervisory gate (2026-12-01)

Proposal 0093 and acceptance `bp07_effective_unit_supervisory_readiness_acceptance.sql` now evaluate current unit status, effective personnel membership intervals, BP05 post ownership, active service, substantive rank-qualified supervisory presence and resource allocation dates at the current world tick. The one-Constable Patrol and Traffic fixture units remain non-deployable. Focused BP05 disposable workflow [46622867442](https://github.com/Joshuaogri/saltwater/actions/runs/46622867442) passed all 45 steps, including the BP05 reorganisation regression. This earlier entry recorded only the negative readiness gate. The later positive Patrol integration in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 22, verifies a staffed, supervised, available unit can deploy and return; all three consolidated BP07 tests now pass.

### BP07 implementation correction (2026-11-30)

The authorised deployment writer now validates crew membership at the deployment's effective tick, including start/end bounds, effective BP05 post ownership, and conflicting unreleased deployment assignments. The disposable PostgreSQL workflow now triggers on the writer proposal and its acceptance test. This closes a temporal-validation defect in the deployment writer. Later PKG-001 evidence [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), steps 19 and 22, establishes all three consolidated BP07 acceptance tests as passing.

## Shared whole-game tests

| ID | Test | Status |
|---|---|---|
| GAME-01 | Complete police gameplay loop: incident → response → investigation → evidence → arrest where justified → case outcome | Not run |
| GAME-02 | NPC/world continuity across multiple shifts, schedules, knowledge boundaries and operational state | Not run |
| GAME-03 | Save/load integrity during the gameplay loop, with no lost or duplicated critical state | Not run |

## Reconciliation rules

1. Reuse current code, migrations, workflows and test evidence where they directly prove one of the 33 new tests.
2. Record evidence against the specific consolidated test; do not translate an entire legacy catalogue or workflow into a blanket pass.
3. Keep implementation regression tests that protect important code paths. They are not extra blueprint acceptance obligations.
4. Do not create new tests for every field, status, event or edge case. Add a test only for a material gameplay or integrity risk not covered by the 33-test baseline.
5. Keep BP01–BP05 as they are. No reapproval or retest solely because the later scope was consolidated.
6. Update this dashboard only when a specific test's evidence has been inspected and verified.
7. Production Neon deployment/import is separate and requires the existing explicit approval boundary.

## Next audit sequence

1. BP06: map existing personnel and career implementation evidence to its three tests.
2. BP07: complete staffed-unit and deployment vertical slice, then run the three consolidated tests.
3. Continue BP08–BP15 in order, reusing relevant evidence and identifying only material gaps.


### BP07 positive readiness and BP11 deployment lifecycle evidence (2026-12-01)

The positive Patrol readiness acceptance now proves a controlled Sergeant appointment to an authorised Patrol supervisor post, the resulting BP08 membership, two active members, one rank-qualified supervisor, explicit availability, ready resources and dispatch eligibility. Traffic remains unavailable and non-dispatchable. Focused BP05 disposable workflow [46624601512](https://github.com/Joshuaogri/saltwater/actions/runs/46624601512) passed all 45 steps.

BP11 proposal 0094 synchronises deployment transitions with BP08 unit status and assigned-crew release. PKG-001 run [46630478276](https://github.com/Joshuaogri/saltwater/actions/runs/46630478276), step 21, now exercises the BP11 authorised creation writer against a positively staffed, supervised, available and resource-ready Patrol unit. It tests unavailable Traffic rejection, understrength crew rejection, exact creation replay, active crew double-booking rejection, issue, acknowledgement, mobilisation, start, completion, crew release and restored unit availability, with BP12 acknowledgement provenance. BP07-AT-01 and AT-02 pass. AT-03 passes after the explicit vehicle reservation/double-booking acceptance at step 19. The overall PKG-001 workflow is still completing its 20,000-name BP04 acceptance step; no overall pass is claimed yet.

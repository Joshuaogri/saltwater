# BP01–BP15 Gameplay Acceptance Dashboard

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
| New consolidated tests passed | 0 recorded at baseline |
| New consolidated tests failed | 0 recorded at baseline |
| New consolidated tests not yet reconciled | 27 |

Zero recorded passes means no new consolidated test has yet been individually mapped to reproducible evidence. It does **not** mean no implementation or legacy test evidence exists.

## BP06–BP15 status

| BP | Division | Required tests | Pass | Fail | Not run | Status |
|---|---|---:|---:|---:|---|
| BP06 | Police Personnel and Careers | 3 | 0 | 0 | 3 | PARTIAL implementation; consolidated tests not yet passed; [reconciliation](../implementation/BP06-consolidated-reconciliation-2026-11-30.md) |
| BP07 | Police Units, Deployment and Resources | 3 | 0 | 0 | 3 | PARTIAL implementation; foundational catalogues/readiness exist, playable staffing/deployment acceptance remains unproven; [reconciliation](../implementation/BP07-consolidated-reconciliation-2026-11-30.md) |
| BP08 | Patrol, Communications and Incident Response | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP09 | Crime Model and Crime Generation | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP10 | Casework and Investigations | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP11 | Evidence and Forensic Examination | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP12 | Arrests, Warrants and Custody | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP13 | Legal Proceedings and Outcomes | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP14 | Simulation Runtime, Time and NPC Behaviour | 3 | 0 | 0 | 3 | Not yet reconciled |
| BP15 | Player Interface, Records and Game Continuity | 3 | 0 | 0 | 3 | Not yet reconciled |

## BP06 detailed test evidence

| ID | Test | Status | Evidence note |
|---|---|---|---|
| BP06-AT-01 | NPC recruit/personnel and career lifecycle; consistent personnel and career views | Not run | Workflows [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) and [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) passed 500 dossiers and 500 opening career episodes in disposable PostgreSQL. They do not prove the progression lifecycle end-to-end. |
| BP06-AT-02 | Eligible officer can be assigned; inactive/unavailable/unqualified officer is rejected | Not run | Existing BP05 reporting-reader and officer-session/personnel binding evidence does not prove the new BP07 deployment scenario. |
| BP06-AT-03 | Material personnel/career transition updates current state and preserves history | Not run | Append-only service/career opening history exists; lifecycle transition and historical reconstruction acceptance remain outstanding. |

**BP06 result:** Existing implementation and disposable cohort evidence are retained. The three new consolidated gameplay tests are not marked passed because their complete required outcomes have not yet been demonstrated.


## BP07 detailed test evidence

| ID | Test | Status | Evidence note |
|---|---|---|---|
| BP07-AT-01 | Deployable unit gameplay: eligible staffed unit, command/supervision, required resources and verified availability | Not run | Proposal 0026 defines 31 unit profiles, membership, status and readiness; proposal 0027 supplies resource readiness. Existing opening fixtures intentionally have zero unit memberships and 480 vacant unit posts. |
| BP07-AT-02 | BP05/BP06 integration: only eligible personnel and available/equipped units can be assigned/deployed | Not run | Career-post membership trigger, effective-interval guards and BP05 temporal post-owner readers exist. No complete positive/negative end-to-end deployment scenario was established by inspected evidence. |
| BP07-AT-03 | Deployment continuity: issue, acknowledgement, status, return/closure without officer/vehicle double-booking | Not run | Deployment tables and event vocabulary exist, but inspected acceptance does not prove the complete lifecycle or conflict prevention. |

**BP07 result:** Existing unit, resource and temporal ownership implementation is retained. All three consolidated gameplay tests remain Not run; this is not a claim that the underlying legacy tests failed. See [BP07 consolidated reconciliation](../implementation/BP07-consolidated-reconciliation-2026-11-30.md).

### BP07 NPC staffing lifecycle foundation (2026-12-01)

Proposals 0089–0092 now provide disposable-tested controlled NPC authorised-post appointment, immutable rank-history closure, post-vacating and atomic inter-unit transfer. The transfer acceptance moves a Constable-level NPC from Patrol to Traffic, checks old/new BP08 membership intervals, exact replay, preservation of rank/career history, and successor reuse of the vacated Patrol post. Full BP05 disposable workflow [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550) passed these NPC lifecycle steps. This is implementation regression evidence, not the complete BP07 gameplay acceptance: staffing a unit to its required crew, command/supervision, resources, verified availability and dispatch/return remain unproven. BP07-AT-01/02/03 therefore remain **Not run**.
 
### BP07 effective-tick unit readiness and supervisory gate (2026-12-01)

Proposal 0093 and acceptance `bp07_effective_unit_supervisory_readiness_acceptance.sql` now evaluate current unit status, effective personnel membership intervals, BP05 post ownership, active service, substantive rank-qualified supervisory presence and resource allocation dates at the current world tick. The one-Constable Patrol and Traffic fixture units remain non-deployable. Focused BP05 disposable workflow [46622867442](https://github.com/Joshuaogri/saltwater/actions/runs/46622867442) passed all 45 steps, including the BP05 reorganisation regression. This verifies the negative readiness gate only; it does not prove a positively staffed, supervised, available unit can deploy and return. BP07-AT-01/02/03 remain **Not run**.

### BP07 implementation correction (2026-11-30)

The authorised deployment writer now validates crew membership at the deployment's effective tick, including start/end bounds, effective BP05 post ownership, and conflicting unreleased deployment assignments. The disposable PostgreSQL workflow now triggers on the writer proposal and its acceptance test. This closes a temporal-validation defect in the deployment writer; it does not establish the full BP07 positive/negative operational acceptance. BP07-AT-01/02/03 remain **Not run** pending CI and end-to-end staffed-unit/deployment evidence.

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

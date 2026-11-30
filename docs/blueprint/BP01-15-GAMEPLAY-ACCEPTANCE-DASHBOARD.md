# BP01–BP15 Gameplay Acceptance Dashboard

**Snapshot:** 2026-11-30  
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
| New consolidated tests not yet reconciled | 33 |

Zero recorded passes means no new consolidated test has yet been individually mapped to reproducible evidence. It does **not** mean no implementation or legacy test evidence exists.

## BP06–BP15 status

| BP | Division | Required tests | Pass | Fail | Status |
|---|---|---:|---:|---:|---|
| BP06 | Police Personnel and Careers | 3 | 0 | 0 | 3 | PARTIAL implementation; consolidated tests not yet passed; [reconciliation](../implementation/BP06-consolidated-reconciliation-2026-11-30.md) |
| BP07 | Police Units, Deployment and Resources | 3 | 0 | 0 | 3 | Not yet reconciled |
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
2. BP07: map unit, deployment and resource readiness evidence.
3. Continue BP08–BP15 in order, reusing relevant evidence and identifying only material gaps.

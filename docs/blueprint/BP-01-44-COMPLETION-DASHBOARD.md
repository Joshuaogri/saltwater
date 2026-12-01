# Historical BP-01–BP-44 Completion Dashboard
> **Historical snapshot — superseded as the active project scope on 2026-11-30.** The active programme is now BP01–BP15 only. BP01–BP05 remain unchanged; former BP06–BP44 responsibilities are consolidated under BP06–BP15 in [the streamlined scope map](SALTWATER-STREAMLINED-BP01-15-SCOPE.md). The 44-division counts below describe the former structure and must not be used as the current project completion target. Preserve this page as historical audit evidence. The active [BP01–BP15 Gameplay Acceptance Dashboard](BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md) is now published and replaces this page as the progress authority.

**Snapshot:** 2026-11-30  
**Repository baseline:** `main` at `b705e8e3baa5480e9b8b2a117c3fcb73b4d4c238` (audit starting point)  
**Purpose:** Single project-wide record for specification acceptance, implementation evidence and verified completion.  
**Authority at snapshot time:** This dashboard records the former BP01–BP44 structure only. The active authority is now the BP01–BP15 consolidation map; this page does not amend canon or approve production database writes.

## How to read this dashboard

- **Passed:** an individual, explicitly enumerated acceptance criterion has direct, current, reproducible evidence and its criterion-to-evidence link is recorded.
- **Partial:** the criterion has some implementation or test evidence, but at least one required condition or dependency is still open.
- **Failed:** an acceptance test has demonstrated that the criterion is not met.
- **Unverified:** the criterion has not been individually reconciled to sufficient current evidence. A green workflow or an implemented feature alone does not make every criterion pass.
- **Completion %:** `passed ÷ total explicitly enumerated acceptance criteria × 100`. Partial, failed and unverified items are not counted as passed.
- **N/A:** no defensible criterion denominator has yet been extracted from the division specification. This is an audit gap, not zero work and not 0% completion.

**Important distinction:** A division's numbered acceptance-test catalogue is not automatically its acceptance-criteria denominator. Where a specification currently supplies test IDs but no separately enumerated criterion matrix, the catalogue size is shown separately and the percentage remains N/A until criterion-to-test normalization is completed. This avoids presenting test-case counts as acceptance criteria.

## Project-wide summary

| Measure | Current defensible result |
|---|---:|
| Blueprint divisions | 44 |
| Divisions with an explicit acceptance-criteria denominator extracted | 5 |
| Explicit criteria inventoried in those divisions | 232 |
| Criteria individually recorded as passed | 117 |
| Criteria individually recorded as partial | 0 |
| Criteria individually recorded as failed | 0 |
| Criteria not yet individually verified | 115 |
| Divisions with criterion-level percentages | 5 |
| Divisions with no defensible criterion percentage yet | 39 |

The 117 passed criteria are BP-02 (37/37) and BP-04 (48/48), plus BP-05 (32/49). BP-05's remaining 17 criteria are conservatively unverified pending the owner-interface and final traceability evidence described in its closeout record. BP-01 and BP-03 have explicit criteria inventories, but their existing test evidence has not yet been reconciled criterion-by-criterion in this dashboard.

## Division dashboard

| BP | Division | Explicit criteria total | Passed | Partial | Failed | Unverified | Completion | Acceptance catalogue / evidence note |
|---|---|---:|---:|---:|---:|---:|---:|---|
| BP-01 | Game Identity, Foundations and Governing Rules | 47 | 0 | 0 | 0 | 47 | N/A | 47 explicit criteria; foundational implementation register and focused test evidence exist, but global criterion traceability is incomplete. |
| BP-02 | Sovereign City-State and Geographical Architecture | 37 | 37 | 0 | 0 | 0 | 100% | Completion accepted; workflow [45889071983](https://github.com/Joshuaogri/saltwater/actions/runs/45889071983). |
| BP-03 | Population and Individual Simulation | 51 | 0 | 0 | 0 | 51 | N/A | 51 explicit criteria including health/education extensions; 23/23 lightweight source tests and additional population/identity evidence exist, but the full criterion matrix is not reconciled here. |
| BP-04 | Built World, Property, Businesses and Organisations | 48 | 48 | 0 | 0 | 0 | 100% | Strict 48-row audit and traceability register; [audit](../implementation/BP04-strict-acceptance-audit-2026-11-26.md), [traceability](../implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md), workflow [46184145127](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127). |
| BP-05 | Police Architecture | 49 | 32 | 0 | 0 | 17 | 65.3% | [Closeout reconciliation](../implementation/BP05-closeout-reconciliation-2026-11-30.md); focused architecture workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407); Python regression [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514). |
| BP-06 | Police Personnel | N/A | — | — | — | — | N/A | 30 numbered PERS acceptance test scenarios; [implementation reconciliation](../implementation/BP06-implementation-reconciliation-2026-11-30.md); opening cohort workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117). Criterion-to-test status matrix still required. |
| BP-07 | Career System | N/A | — | — | — | — | N/A | 44 numbered CAREER acceptance scenarios; 500 opening NPC career episodes accepted in workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055); full lifecycle matrix outstanding. |
| BP-08 | Units and Deployment | N/A | — | — | — | — | N/A | 40 numbered UNIT acceptance scenarios; 31 units / 480 authorised posts reconciled in [BP05 architecture workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407); full deployment acceptance remains partial. |
| BP-09 | Police Resources | N/A | — | — | — | — | N/A | Acceptance section exists; numbered criterion/test catalogue and evidence mapping not yet inventoried. |
| BP-10 | Patrol Operations | N/A | — | — | — | — | N/A | 90 numbered PAT test scenarios; field-activity vertical slice exists, but full patrol operating model remains partial. |
| BP-11 | Emergency Communications | N/A | — | — | — | — | N/A | 120 numbered COM test scenarios; criterion/test ownership and full operational acceptance not yet reconciled. |
| BP-12 | Incident Management | N/A | — | — | — | — | N/A | 100 numbered IM test scenarios; criterion/test ownership and full operational acceptance not yet reconciled. |
| BP-13 | Crime Architecture | N/A | — | — | — | — | N/A | 100 numbered CA test scenarios; full design/implementation acceptance not yet reconciled. |
| BP-14 | Crime Generation | N/A | — | — | — | — | N/A | 140 numbered CG test scenarios; full design/implementation acceptance not yet reconciled. |
| BP-15 | Case Management | N/A | — | — | — | — | N/A | 119 CM and 114 EC numbered acceptance items; separate criterion vs event-contract classification is required before percentages. |
| BP-16 | Investigation | N/A | — | — | — | — | N/A | 120 numbered AT test scenarios; criterion/test ownership and full investigative workflow acceptance not yet reconciled. |
| BP-17 | Victims and Witnesses | N/A | — | — | — | — | N/A | 125 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-18 | Suspects and Offenders | N/A | — | — | — | — | N/A | 125 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-19 | Interviews and Interrogations | N/A | — | — | — | — | N/A | 140 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-20 | Surveillance | N/A | — | — | — | — | N/A | 140 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-21 | Intelligence | N/A | — | — | — | — | N/A | 160 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-22 | Crime Scenes | N/A | — | — | — | — | N/A | 109 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-23 | Evidence Management | N/A | — | — | — | — | N/A | 126 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-24 | Forensics | N/A | — | — | — | — | N/A | 143 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-25 | Arrests and Warrants | N/A | — | — | — | — | N/A | 187 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-26 | Custody Management | N/A | — | — | — | — | N/A | 193 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-27 | Legal Processes | N/A | — | — | — | — | N/A | 172 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-28 | Courts and Outcomes | N/A | — | — | — | — | N/A | 170 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-29 | Corrections | N/A | — | — | — | — | N/A | 140 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-30 | Department Governance | N/A | — | — | — | — | N/A | 155 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-31 | Professional Standards | N/A | — | — | — | — | N/A | 147 numbered AT test scenarios; implementation evidence exists; full criterion-level acceptance matrix not yet reconciled. |
| BP-32 | Training and Development | N/A | — | — | — | — | N/A | 161 numbered AT test scenarios; implementation evidence exists; full criterion-level acceptance matrix not yet reconciled. |
| BP-33 | Human Resources | N/A | — | — | — | — | N/A | 150 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-34 | Finance and Procurement | N/A | — | — | — | — | N/A | 180 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-35 | Simulation Engine | N/A | — | — | — | — | N/A | 230 numbered AT test scenarios; BP35-01 slice has focused evidence in [test record](../implementation/test-evidence/BP35-01-run-0001.md); full engine scope remains open. |
| BP-36 | Relationships and Social Context | N/A | — | — | — | — | N/A | 230 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-37 | Time and Scheduling | N/A | — | — | — | — | N/A | 130 numbered AT test scenarios; BP37-01 slice has focused evidence; full time/scheduling scope remains open. |
| BP-38 | Records and Databases | N/A | — | — | — | — | N/A | 160 numbered AT test scenarios (plus separate naming/format references); BP38-01/02 evidence exists; full records/database scope not yet accepted. |
| BP-39 | Persistence and Recovery | N/A | — | — | — | — | N/A | 151 numbered AT test scenarios; BP39-01 slice has focused evidence; full recovery scope remains open. |
| BP-40 | Interface | N/A | — | — | — | — | N/A | 134 numbered AT test scenarios; BP40-01/02 slices have focused evidence; complete gameplay interface remains open. |
| BP-41 | Notifications and Reporting | N/A | — | — | — | — | N/A | 189 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-42 | Security and Permissions | N/A | — | — | — | — | N/A | 142 numbered AT test scenarios; security boundaries have focused integration evidence; full acceptance not yet reconciled. |
| BP-43 | Testing and Quality Assurance | N/A | — | — | — | — | N/A | 143 numbered AT test scenarios plus naming integration reference; test infrastructure exists; full QA acceptance not yet reconciled. |
| BP-44 | Configuration and Change Control | N/A | — | — | — | — | N/A | 160 numbered AT test scenarios plus naming/change-control references; full acceptance not yet reconciled. |

## Audit rules and next reconciliation work

1. Preserve each division's own specification and source evidence; this dashboard is a roll-up, not a replacement for detailed records.
2. Normalize each division's acceptance criteria into stable criterion IDs where the specification currently has only prose or test scenarios. Do not relabel a test case as a criterion merely to create a denominator.
3. For every criterion, record exactly one current state (passed, partial, failed, unverified), the owning division, dependencies, source/test IDs, evidence file or workflow run, and the last verified commit/run.
4. A test can support more than one criterion, but every criterion must identify the exact test assertion(s) that prove it. A workflow pass is not a blanket pass for its entire division.
5. Keep cross-division ownership explicit. A dependent criterion may be partial/unverified in the consuming division while its owning domain is tracked separately; do not implement another division's subsystem to make a percentage rise.
6. Re-audit the dashboard whenever a blueprint, implementation, test, evidence record or relevant workflow changes. Update README's link and the snapshot date.
7. Production Neon deployment/import remains separate from source/gameplay completion and requires the existing explicit approval boundary.

## Historical audit sequence (not the active work plan)

1. Complete criterion-to-test normalization and evidence reconciliation for BP-01 and BP-03.
2. Close BP-05's 17 outstanding criteria at the named BP34/BP07/BP06/BP08/BP33/BP27/BP30 interfaces, then record final criterion-level evidence.
3. Historical action at the time of this snapshot: create criterion-to-test matrices for BP-06 through BP-44. Superseded by the active 33-test consolidated baseline in [BP06-15 requirements and acceptance](BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md).
4. Only after each division's full matrix is reconciled, publish its defensible completion percentage.

**Historical conclusion at this snapshot:** BP-02 and BP-04 were the only divisions shown as fully criterion-verified in this initial consolidated dashboard. BP-05 is 32/49 passed (65.3%) and remains partial. BP-01/BP-03 have explicit denominators but are not counted complete without criterion-level evidence. The remaining divisions retain N/A rather than invented percentages.

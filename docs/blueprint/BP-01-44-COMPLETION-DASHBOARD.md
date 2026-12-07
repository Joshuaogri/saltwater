# BP-01–BP-44 Completion Dashboard
> **MANDATORY SPECIFICATION STANDARD — READ BEFORE EDITING ANY BLUEPRINT**
>
> **Use the original BP-01–BP-44 division specifications only. BP-44 is the required structural and documentation standard for all division work.** Follow its level of detail and control discipline: purpose, binding canon, scope and exclusions, ownership, entities/data, lifecycle and state transitions, rules/invariants, inputs/outputs and interfaces, dependencies, permissions, exceptions, cross-system effects, acceptance criteria/tests, evidence, and change control. Tailor sections to the domain; do not copy BP-44's domain content into other divisions.
>
> **DO NOT use the historical BP01–BP15 consolidated documents as active specifications, merge divisions, or recreate work already completed.** In particular, BP-06 means the original **Police Personnel** specification in `docs/blueprint/divisions/BP-06-POLICE-PERSONNEL.md`; BP-07 Career System and BP-15 Case Management remain separate active divisions. Preserve existing successful implementation and evidence, and map it to the original division requirements before claiming completion.

> **Active status authority — restored 2026-12-01 under SW-CANON-003.** BP01–BP44 are the canonical active divisions. The BP01–BP15 consolidation is historical only; its 33-test suite does not replace the original division requirements or acceptance catalogues. This dashboard is the project-wide criterion/evidence roll-up; each division's detailed specification and reconciliation remain authoritative for its own scope.

**Snapshot:** 2026-12-07  
**Restoration baseline:** `main` at `8f109db2945f710e047b0ab8d58ebd83e105c28a`; restoration decision `SW-CANON-003` committed on `main`.  
**Purpose:** Single project-wide record for specification acceptance, implementation evidence and verified completion.  
**Authority:** Active BP01–BP44 completion dashboard under the approved master blueprint and SW-CANON-003. This dashboard does not authorise production database writes.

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
| Criteria individually recorded as passed | 123 |
| Criteria individually recorded as partial | 4 |
| Criteria individually recorded as failed | 0 |
| Criteria not yet individually verified | 105 |
| Divisions with criterion-level percentages | 5 |
| Divisions with no defensible criterion percentage yet | 39 |

The 123 passed criteria are BP-02 (37/37), BP-04 (48/48) and BP-05 (38/49). BP-05 additionally has 3 partial criteria, 6 criteria blocked by external owner/scope interfaces and 2 interagency criteria not yet evidenced. BP-01 and BP-03 have explicit criteria inventories, but their existing test evidence has not yet been reconciled criterion-by-criterion in this dashboard.

## 2026-12-07 implementation and CI reconciliation

Since the 2026-12-06 snapshot, compact runtime baselines and focused tests have been added or updated across BP12–BP44. These changes improve implementation coverage but do **not** establish completion of the original BP acceptance catalogues. The division register records the bounded implementation and test state; no new criterion denominator or percentage is inferred.

The latest inspected fast-feedback run, [47725576106](https://github.com/Joshuaogri/saltwater/actions/runs/47725576106), completed with failures in the BP16 investigation group and BP44 change-control group:
- BP16's test incorrectly treated the valid OPEN → CLOSED transition as invalid. The assertion now tests an invalid same-state transition.
- BP44's change record omitted its impact-reference field. The field and preservation through approval/transition have been added.

The BP11 disposable SQL acceptance run [47725966939](https://github.com/Joshuaogri/saltwater/actions/runs/47725966939) also failed because its disposable BP08 contract fixture omitted the `unit_membership` relation and membership ID. The fixture has been aligned to the BP08 membership contract.

Corrective commits are on `main`. The current fast-feedback rerun is pending at [47726032410](https://github.com/Joshuaogri/saltwater/actions/runs/47726032410); the corrected BP11 disposable SQL acceptance is queued at [47726032431](https://github.com/Joshuaogri/saltwater/actions/runs/47726032431). Until these runs finish, those fixes are implemented but not yet verified. No Neon operation was performed.

The existing project-wide criterion counts above remain unchanged: only the five divisions with defensible explicit criterion denominators contribute to those totals. The compact BP12–BP44 modules do not convert scenario catalogue counts into criterion completion percentages.

## Division dashboard

| BP | Division | Explicit criteria total | Passed | Partial | Failed | Unverified | Completion | Acceptance catalogue / evidence note |
|---|---|---:|---:|---:|---:|---:|---:|---|
| BP-01 | Game Identity, Foundations and Governing Rules | 47 | 0 | 0 | 0 | 47 | N/A | 47 explicit criteria; foundational implementation register and focused test evidence exist, but global criterion traceability is incomplete. |
| BP-02 | Sovereign City-State and Geographical Architecture | 37 | 37 | 0 | 0 | 0 | 100% | Completion accepted; workflow [45889071983](https://github.com/Joshuaogri/saltwater/actions/runs/45889071983). |
| BP-03 | Population and Individual Simulation | 51 | 0 | 0 | 0 | 51 | N/A | 51 explicit criteria including health/education extensions; 23/23 lightweight source tests and additional population/identity evidence exist, but the full criterion matrix is not reconciled here. |
| BP-04 | Built World, Property, Businesses and Organisations | 48 | 48 | 0 | 0 | 0 | 100% | Strict 48-row audit and traceability register; [audit](../implementation/BP04-strict-acceptance-audit-2026-11-26.md), [traceability](../implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md), workflow [46184145127](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127). |
| BP-05 | Police Architecture | 49 | 38 | 3 | 0 | 8 | 77.6% | [Closeout reconciliation](../implementation/BP05-closeout-reconciliation-2026-11-30.md); latest recorded audit: 38 verified, 3 partial, 6 externally blocked and 2 interagency criteria not evidenced. |
| BP-06 | Police Personnel | N/A | — | — | — | — | N/A | 30 numbered PERS acceptance scenarios; original criterion-to-test matrix and full lifecycle acceptance remain required. Three BP01–BP15 consolidated tests passed as supporting evidence only; they do not discharge BP06's full catalogue. |
| BP-07 | Career System | N/A | — | — | — | — | N/A | 44 numbered CAREER scenarios reconciled in [traceability matrix](../implementation/BP07-CAREER-001-044-traceability-2026-12-04.md): 9 verified, 10 partial, 25 not evidenced (scenario counts, not criteria %). Acting-rank lifecycle passed in [47416358107](https://github.com/Joshuaogri/saltwater/actions/runs/47416358107); CAREER-009 evidence-only snapshot passed targeted step 19 in [47418718029](https://github.com/Joshuaogri/saltwater/actions/runs/47418718029). Full career lifecycle remains partial. |
| BP-08 | Units and Deployment | N/A | — | — | — | — | N/A | 31 units / 480 authorised posts; source now includes command/post reconciliation, NPC-only roster assignment and lifecycle, BP33 availability/work-rest/leave/attendance, Director publication and coverage-shortfall readers. Original 40 UNIT scenarios still require criterion mapping and a passing full disposable PostgreSQL run; opening staffing/rosters and geographic/attachment/deployment lifecycle remain incomplete. See [BP-08 specification](divisions/BP-08-UNITS-AND-DEPLOYMENT.md). |
| BP-09 | Police Resources | N/A | — | — | — | — | N/A | 15 resource models, 527 asset records and 500 allocations are described in the former consolidated work; map each to original BP09 resource criteria and full lifecycle tests. |
| BP-10 | Patrol Operations | N/A | — | — | — | — | N/A | **COMPLETE.** 90 PAT scenarios reconciled: 34 BP10-owned passes and 56 BP10-side interface passes. BP37 NPC patrol scheduling uses authoritative BP08/BP09/BP32/BP33 data, selected-officer verified patrol qualifications, durable BP10 activity execution and accepted BP02 road graph/versioned travel policy. Live disposable-PostgreSQL NPC reader query passed. Stateful acceptance covers distinct outgoing/incoming NPC crews, Director handover acceptance/decline and checkpoint coverage variance; field-report/review and outbox acceptance passed. No access-point mappings fabricated: none have reviewed physical/legal evidence, so unresolved endpoints correctly fail closed. Fast feedback 47661493487 passed 7/7; disposable PostgreSQL 47661287459 passed all 72 executed steps (2 conditional skips), including consolidated BP10 gate. Production Neon unchanged. |
| BP-11 | Emergency Communications | N/A | — | — | — | — | N/A | **PARTIAL — design approved; implementation and COM verification incomplete.** All COM-001–COM-120 have explicit owner/evidence dispositions in [traceability register](../implementation/BP11-COM-001-120-TRACEABILITY-2026-12-06.md). BP11 now has runtime and durable PostgreSQL slices for contact intake/read, text messages, interagency requests, outage/recovery and versioned text records. A controlled bridge to canonical BP12 incidents now creates incidents from assessed contacts and supports explicit duplicate/source links without merging or closing incidents. Fast feedback passed 8/8 jobs; the contact/message/interagency/outage/text-record disposable suites passed in [run 47666931811](https://github.com/Joshuaogri/saltwater/actions/runs/47666931811). The new BP11-to-BP12 bridge acceptance is running in [47668073730](https://github.com/Joshuaogri/saltwater/actions/runs/47668073730). Still outstanding: player/NPC application composition, staffing and console capacity, channel coverage and outage fallback, BP42 redaction, BP38/BP39 retention integration and remaining COM-specific acceptance. Audio/bodycam storage is excluded. Production Neon unchanged. See [operating decisions](../implementation/BP11-OPERATING-DECISIONS-2026-12-06.md). |
| BP-12 | Incident Management | N/A | — | — | — | — | N/A | 100 numbered IM scenarios; incident operations, source lineage, response and continuity slices exist under former consolidated BP08. Full original IM acceptance remains unverified. |
| BP-13 | Crime Architecture | N/A | — | — | — | — | N/A | 100 numbered CA test scenarios; full design/implementation acceptance not yet reconciled. |
| BP-14 | Crime Generation | N/A | — | — | — | — | N/A | 140 numbered CG scenarios; deterministic generator, canonical adapter, restricted storage and atomic writer exist under former consolidated BP09. Map to original BP14 criteria and run full acceptance before verification. |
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
| BP-35 | Simulation Engine | N/A | — | — | — | — | N/A | 230 numbered AT scenarios; BP35-01 deterministic event-intake/dispatch slice has focused verification in [test record](../implementation/test-evidence/BP35-01-run-0001.md); NPC/world simulation, replay and full engine scope remain open. |
| BP-36 | Relationships and Social Context | N/A | — | — | — | — | N/A | 230 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-37 | Time and Scheduling | N/A | — | — | — | — | N/A | 130 numbered AT scenarios; BP37-01/02 clock, schedule eligibility and calendar/timezone foundations have focused evidence; full calendar/recurrence/cancellation/recovery scope remains open. |
| BP-38 | Records and Databases | N/A | — | — | — | — | N/A | 160 numbered AT scenarios plus naming/format references; foundation migration, schema/permission checks and a BP02 read/search API exist. Full domain record search and database acceptance remain open. |
| BP-39 | Persistence and Recovery | N/A | — | — | — | — | N/A | 151 numbered AT scenarios; BP39-01 checkpoint/recovery slice has focused evidence; full backup, restore and continuity acceptance remains open. |
| BP-40 | Interface | N/A | — | — | — | — | N/A | 134 numbered AT scenarios; player command interface, application composition and 44-division website navigation prototype exist; trusted runtime integration and complete text workflows remain open. |
| BP-41 | Notifications and Reporting | N/A | — | — | — | — | N/A | 189 numbered AT test scenarios; full criterion/test ownership and acceptance not yet reconciled. |
| BP-42 | Security and Permissions | N/A | — | — | — | — | N/A | 142 numbered AT scenarios; permission-reader, auth/persistence and hidden-truth boundaries have focused evidence; full security catalogue remains unverified. |
| BP-43 | Testing and Quality Assurance | N/A | — | — | — | — | N/A | 143 numbered AT scenarios plus naming integration reference; CI, disposable PostgreSQL, Python and domain acceptance infrastructure exist; full cross-division criterion/evidence coverage remains open. |
| BP-44 | Configuration and Change Control | N/A | — | — | — | — | N/A | 160 numbered AT test scenarios plus naming/change-control references; full acceptance not yet reconciled. |

## Audit rules and next reconciliation work

1. Preserve each division's own specification and source evidence; this dashboard is a roll-up, not a replacement for detailed records.
2. Normalize each division's acceptance criteria into stable criterion IDs where the specification currently has only prose or test scenarios. Do not relabel a test case as a criterion merely to create a denominator.
3. For every criterion, record exactly one current state (passed, partial, failed, unverified), the owning division, dependencies, source/test IDs, evidence file or workflow run, and the last verified commit/run.
4. A test can support more than one criterion, but every criterion must identify the exact test assertion(s) that prove it. A workflow pass is not a blanket pass for its entire division.
5. Keep cross-division ownership explicit. A dependent criterion may be partial/unverified in the consuming division while its owning domain is tracked separately; do not implement another division's subsystem to make a percentage rise.
6. Re-audit the dashboard whenever a blueprint, implementation, test, evidence record or relevant workflow changes. Update README's link and the snapshot date.
7. Production Neon deployment/import remains separate from source/gameplay completion and requires the existing explicit approval boundary.

## Active 44-division reconciliation work

1. Complete criterion-to-test normalization and evidence reconciliation for BP-01 and BP-03.
2. Close BP-05's 11 criteria not yet fully verified (4 partial and 7 unverified) at the named BP34/BP07/BP06/BP08/BP33/BP27/BP30 interfaces, then record final criterion-level evidence.
3. Create and maintain criterion-to-test matrices for BP-06 through BP-44. Consolidated BP01–BP15 tests may be mapped as supplementary evidence, but cannot replace the original acceptance catalogues.
4. Only after each division's full matrix is reconciled, publish its defensible completion percentage.

**Historical conclusion at this snapshot:** BP-02 and BP-04 were the only divisions shown as fully criterion-verified in this initial consolidated dashboard. BP-05 is 38/49 verified (77.6%) and remains partial. BP-01/BP-03 have explicit denominators but are not counted complete without criterion-level evidence. The remaining divisions retain N/A rather than invented percentages.

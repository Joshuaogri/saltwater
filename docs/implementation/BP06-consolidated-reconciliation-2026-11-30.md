> **HISTORICAL CONSOLIDATED RECONCILIATION — superseded as BP ownership authority on 2026-12-01 by [SW-CANON-003](../blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md).** This former combined BP06 evidence is retained. Its tests and implementation must be mapped separately to original BP06 Police Personnel, BP07 Career System and any other owning division. Three consolidated tests do not discharge the original BP06/PERS catalogue.

# BP06 consolidated reconciliation — 2026-11-30

**Active owner:** BP06 Police Personnel and Careers  
**Legacy sources:** former BP06 Police Personnel; former BP07 Career System; selected BP31/BP32/BP33 features  
**Acceptance authority:** [BP06–BP15 consolidated requirements](../blueprint/BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md)  
**Status:** PARTIAL — existing personnel and opening career foundations retained; consolidated gameplay acceptance not yet passed  
**Branch:** main  
**Production Neon:** unchanged

## 1. Consolidated ownership

BP06 now owns the minimum personnel and career gameplay surface together:
- one canonical BP03 person reference per police personnel dossier;
- service engagement and current service state;
- service number and service history;
- substantive career/rank episode and career history;
- recruit/probation and basic promotion/appointment lifecycle needed for the player to understand and progress a police career;
- supervision and eligibility references consumed by operational deployment;
- essential qualification references, leave/availability and final personnel outcomes as inputs from their owning domains.

BP06 does not absorb the authoritative systems for police structure (BP05), operational unit/deployment (BP07), academy/training records (only essential verified outcomes are consumed), general HR/payroll, professional-standards investigations, finance, or permission enforcement. Those are either simplified integrations or deferred features, not new active systems.

## 2. Existing implementation and evidence retained

| Existing capability | Evidence | Relevance to consolidated BP06 |
|---|---|---|
| Canonical BP03 person linkage | Proposal 0033; opening cohort workflow | Required foundation |
| Personnel dossier and service engagement | Proposal 0024; workflow 46496067117 | Required foundation |
| Service-number and append-only service history | Proposal 0024 | Required foundation; lifecycle acceptance remains |
| Service transition writer | Proposal 0024 | Reuse; transition behaviour not yet accepted |
| Population qualification synchronisation | BP06 event trigger; opening cohort workflow | Reuse; complete state reconciliation not yet accepted |
| Typed/effective-dated supervision | Existing BP06 tables and BP05 reader workflow | Reuse; lifecycle acceptance remains |
| Officer session/personnel binding | PostgresOfficerSessionVerifier, PostgresPersonnelReferenceVerifier | Reuse where required for player/officer commands |
| Opening 500 personnel dossiers | [Workflow 46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) | Passed disposable provisioning evidence |
| Opening 500 BP07 NPC career episodes/history events | [Workflow 46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) | Passed disposable opening-episode evidence |

The two cohort workflows used disposable PostgreSQL, not production Neon. They prove opening materialisation and idempotent import, not career progression, full service lifecycle, post occupancy or unit deployment. No substantive ranks, appointments, posts or BP07 operational memberships were invented by these runs.

## 3. Consolidated BP06 acceptance mapping

The active BP06 acceptance suite has only these three tests:

| ID | Required outcome | Existing evidence mapped | Current status |
|---|---|---|---|
| BP06-AT-01 | Create/recruit an NPC officer and progress the minimum service/career lifecycle; personnel and career views agree | PKG-001 run [46636593589](https://github.com/Joshuaogri/saltwater/actions/runs/46636593589), step 11, passes NPC recruitment from a canonical identity, supervisor linkage, recruit-to-probationary-to-established service/career progression, current view agreement, exact replay, Constable entry rank, authorised Patrol post and BP08 membership. | Pass |
| BP06-AT-02 | Operational eligibility integration: inactive/unavailable/unqualified personnel cannot be assigned to an incompatible role; eligible personnel can be assigned | PKG-001 run [46637912117](https://github.com/Joshuaogri/saltwater/actions/runs/46637912117), step 12, verifies leave-state rejection, missing/unverified qualification rejection, BP32-sourced verified qualification recording/replay and successful Investigator appointment. | Pass |
| BP06-AT-03 | Promotion/transfer/leave/suspension/separation updates current state without erasing prior service/career history | PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 13, passes leave/return, transfer between authorised posts, immutable rank closure, current service/post/rank projections, exact replay and retained event/assignment history. | Pass |

**No consolidated BP06 acceptance test is marked passed yet.** This is deliberately conservative: the existing tests and implementation are preserved, but no legacy workflow is treated as blanket proof of the broader new gameplay tests.

## 4. Work retained versus deferred

**Retain and reuse:** canonical identity linkage; dossiers; service engagement; service-number history; service event ledger; career episode/history; current supervision references; existing read models and officer-session binding where needed.

**Implement only to close the three tests:** minimum service/career progression path; operational eligibility interface; current-versus-historical service/career reconstruction across a few material transitions.

**Defer:** full recruitment campaigns; complex promotion boards and appeals; exhaustive acting/secondment combinations; detailed performance scoring; payroll, benefits and workforce analytics; full academy administration; full professional-standards casework; every legacy PERS/CAREER scenario.

## 5. Minimal next implementation sequence

BP06's three approved minimum gameplay acceptance tests are complete and passing. Proceed to the next incomplete blueprint division; do not reopen BP06 unless a regression or new approved requirement is identified.
5. Do not implement all 30 PERS and 44 CAREER legacy scenarios as a prerequisite.

## 6. Explicit boundaries

- BP01–BP05 remain unchanged and are not reopened by this consolidation.
- Former BP07 is merged into BP06; it is no longer a separate active blueprint.
- Former BP08/BP09 responsibilities are consolidated under new BP07.
- All work stays on main. No branches or PRs.
- Production Neon remains unchanged; this reconciliation authorises no production writes/imports.

## 7. NPC recruit-to-career progression vertical slice added (2026-12-01)

Proposals `0096_bp06_controlled_npc_substantive_rank_assignment.sql` and `0097_bp06_npc_recruit_and_career_progression.sql` add the missing minimum NPC career path:
- recruit an existing living, population-included BP03 NPC identity into sworn police service under an active established NPC supervisor;
- create the BP06 personnel dossier, service number, recruit-supervisor relationship and recruit-stage NPC career episode together;
- progress recruit to probationary service, then confirm into established service, synchronising BP06 service state, personnel standing and BP07 career stage;
- assign only the initial Constable rank through the new controlled writer (higher entry ranks are rejected rather than silently treated as promotions);
- use the existing controlled BP07 NPC post-appointment writer to occupy a compatible authorised Patrol post and create BP08 membership.

Service and career history are appended, exact replay is supported, and the existing personnel/career current projections are checked together in `tests/pkg001/bp06_npc_recruit_progression_acceptance.sql`. The test and proposals are committed to main and are now integrated into the disposable PKG-001 workflow. BP06-AT-01 passed in run [46636593589](https://github.com/Joshuaogri/saltwater/actions/runs/46636593589), step 11. BP06-AT-02 and BP06-AT-03 remain Not run. Production Neon remains unchanged.

## 8. BP06-AT-01 integrated acceptance passed (2026-12-01)

The current disposable PKG-001 run [46636593589](https://github.com/Joshuaogri/saltwater/actions/runs/46636593589), step 11, passed the NPC recruit-to-established career and post lifecycle acceptance. The test verifies the complete vertical slice from canonical BP03 identity through BP06 service dossier and recruit supervision, recruit and probationary career stages, established service, initial Constable rank, authorised Patrol post and BP08 membership. It also checks exact replay and agreement between current personnel and career projections. No production Neon write was made.

BP06 remains PARTIAL: operational eligibility/qualification integration (AT-02) and broader service/career continuity with historical reconstruction (AT-03) are still open. The overall PKG-001 workflow is continuing later acceptance checks; no overall workflow pass is claimed.

## 9. Minimal qualification-reference and role gate added (2026-12-01)

Proposal `0098_bp06_qualification_reference_and_role_gate.sql` adds only the BP06/BP07 interface needed to consume verified BP32 outcomes: append-only qualification references with issuer/version/status/validity, a current qualification projection, and effective-dated position requirements. The Investigator position now references `SWPS-QUAL-INVESTIGATIVE-PRACTICE`; the controlled NPC post-appointment path rejects missing, unverified, suspended, revoked or expired references. BP32 remains the owner of standards, training and assessment; no academy/course-management system is added.

The disposable acceptance fixture `tests/pkg001/bp06_qualification_eligibility_acceptance.sql` covers leave rejection, missing/unverified qualification rejection, verified reference recording and idempotent replay, then a successful Investigator appointment. The proposal and test are wired into PKG-001; BP06-AT-02 passed in run [46637912117](https://github.com/Joshuaogri/saltwater/actions/runs/46637912117), step 12. It verifies that leave blocks appointment, missing/unverified qualifications block the Investigator role, and a verified BP32 outcome reference permits appointment. Production Neon remains unchanged.

## 10. BP06-AT-02 operational eligibility acceptance passed (2026-12-01)

PKG-001 run [46637912117](https://github.com/Joshuaogri/saltwater/actions/runs/46637912117), step 12, passed the consolidated operational eligibility test. The test demonstrates:
- a personnel service engagement on leave cannot be appointed to an operational post;
- an active officer without the required Investigator qualification is rejected;
- an unverified BP32 qualification reference remains insufficient;
- a verified BP32 outcome reference permits the appointment;
- exact replay returns the same qualification record without duplication.

The qualification model is deliberately a reference/validity interface only. BP32 retains ownership of qualification standards, training and assessment; no academy or course-management subsystem is introduced. BP06-AT-03 passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 13. All three consolidated BP06 tests now pass. The overall PKG-001 workflow is continuing later acceptance checks; no overall workflow pass is claimed.

## 11. BP06-AT-03 continuity acceptance prepared and integrated (2026-12-01)

Proposals `0090`, `0091` and `0092` are now applied in the PKG-001 disposable workflow after the BP08 temporal post-ownership foundation. The new `tests/pkg001/bp06_service_career_continuity_acceptance.sql` covers a single NPC through:
- active service to leave and return, with service events retained;
- transfer from one authorised Patrol post to another at the next simulation tick, with current-post projection switched and both appointment records retained;
- immutable Constable-rank closure at the following tick, with the current-rank projection changed while the original assignment and closure ledger remain intact;
- exact replay of transfer and rank closure.

The test is integrated into PKG-001 but has not yet passed. BP06-AT-03 passed in run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 13. Production Neon remains unchanged.

## 12. BP06 minimum gameplay scope verified (2026-12-01)

All three consolidated BP06 acceptance tests passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346):
- Step 11 — NPC recruit-to-established personnel, rank and authorised post lifecycle.
- Step 12 — active-service and BP32-sourced verified qualification eligibility.
- Step 13 — service leave/return, authorised post transfer, immutable rank closure and retained history.

The BP06 dashboard is now VERIFIED with 3/3 acceptance tests passing. BP32 remains owner of qualification standards/training/assessment; BP06 stores only verified qualification references and enforces role eligibility. No production Neon writes were made. The full PKG-001 workflow remains in progress on later checks.

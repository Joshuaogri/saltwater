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
| BP06-AT-01 | Create/recruit an NPC officer and progress the minimum service/career lifecycle; personnel and career views agree | 500 dossiers and 500 opening career episodes exist in separate successful disposable workflows. Proposals 0096/0097 and a new acceptance fixture now define an NPC recruit-to-established, Constable-rank and authorised-post path; disposable CI wiring and a passing run are still pending. | Not run |
| BP06-AT-02 | Operational eligibility integration: inactive/unavailable/unqualified personnel cannot be assigned to an incompatible role; eligible personnel can be assigned | BP05 reporting reader and officer-session/personnel binding evidence exist, but the consolidated BP07 assignment eligibility scenario has not been demonstrated. | Not run |
| BP06-AT-03 | Promotion/transfer/leave/suspension/separation updates current state without erasing prior service/career history | Append-only service events and career-opening history exist; full lifecycle and historical reconstruction acceptance remain unproven. | Not run |

**No consolidated BP06 acceptance test is marked passed yet.** This is deliberately conservative: the existing tests and implementation are preserved, but no legacy workflow is treated as blanket proof of the broader new gameplay tests.

## 4. Work retained versus deferred

**Retain and reuse:** canonical identity linkage; dossiers; service engagement; service-number history; service event ledger; career episode/history; current supervision references; existing read models and officer-session binding where needed.

**Implement only to close the three tests:** minimum service/career progression path; operational eligibility interface; current-versus-historical service/career reconstruction across a few material transitions.

**Defer:** full recruitment campaigns; complex promotion boards and appeals; exhaustive acting/secondment combinations; detailed performance scoring; payroll, benefits and workforce analytics; full academy administration; full professional-standards casework; every legacy PERS/CAREER scenario.

## 5. Minimal next implementation sequence

1. Wire proposals 0096/0097 and `bp06_npc_recruit_progression_acceptance.sql` into disposable PKG-001 CI, then resolve any failures before marking BP06-AT-01 passed.
2. Add one integrated eligibility scenario through BP07 covering active versus leave/suspended personnel; identify the minimum qualification gate still required.
3. Reconcile existing service-transition, rank-closure and post-transfer evidence into one continuity test for BP06-AT-03.
4. Record exact workflow/test evidence for BP06-AT-01 through BP06-AT-03.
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

Service and career history are appended, exact replay is supported, and the existing personnel/career current projections are checked together in `tests/pkg001/bp06_npc_recruit_progression_acceptance.sql`. The test and proposals are committed to main, but the disposable PKG-001 workflow has not yet been updated to apply/run them. Therefore BP06-AT-01 remains Not run; no pass is claimed. Production Neon remains unchanged.

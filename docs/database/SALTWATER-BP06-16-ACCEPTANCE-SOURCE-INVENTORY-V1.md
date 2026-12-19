# BP06–BP16 Acceptance Source and Denominator Inventory

**Version:** 0.1 — source inventory, 2026-12-19  
**Status:** IN PROGRESS — NOT A FORMAL CRITERION REGISTER  
**Authority:** Original active BP06–BP16 specifications on GitHub `main`. The historical BP01–BP15 consolidation is not used as active authority.

## 1. Purpose

The active BP01–BP44 dashboard requires a defensible distinction between formal acceptance criteria and numbered test scenarios. The original BP06–BP16 specifications are not uniform: some contain numbered scenario catalogues, some contain criterion-to-test tables, and BP16 has a 120-item formal criterion catalogue. This inventory records what the sources actually contain without converting scenario counts into formal criterion denominators.

## 2. Source inventory

| BP | Active source | Source item type | Count / status | Database ownership family |
|---|---|---|---:|---|
| BP06 | `BP-06-POLICE-PERSONNEL.md` | PERS acceptance scenarios | 30 scenarios | Personnel dossier, service episodes, appointments, personnel-file history |
| BP07 | `BP-07-CAREER-SYSTEM.md` | CAREER acceptance scenarios | 44 scenarios | Career episodes, recruit lifecycle, rank/position transitions, promotion and service-credit decisions |
| BP08 | `BP-08-UNITS-AND-DEPLOYMENT.md` | UNIT acceptance scenarios | 40 scenarios | Unit hierarchy, establishments/posts, memberships, attachments, rosters and deployment orders |
| BP09 | `BP-09-POLICE-RESOURCES.md` | RES acceptance scenarios | 58 scenarios | Asset/stock identity, custody, maintenance, reservations, inspections, defects and readiness |
| BP10 | `BP-10-PATROL-OPERATIONS.md` | PAT acceptance scenarios | 90 scenarios | Patrol plans/execution, field activity, checkpoints, observations, route and handover records |
| BP11 | `BP-11-EMERGENCY-COMMUNICATIONS.md` | COM acceptance scenarios | 120 scenarios | Contact/call intake, CAD, dispatch, message/radio records, acknowledgement and communication history |
| BP12 | `BP-12-INCIDENT-MANAGEMENT.md` | Completion outcomes and focused integration tests | No separately numbered criterion denominator found in the source | Incident master, source-call links, command/supervision and incident chronology |
| BP13 | `BP-13-CRIME-ARCHITECTURE.md` | Criterion-to-test reconciliation table | 10 outcome rows | Versioned offence taxonomy, crime-family catalogue and classification decisions |
| BP14 | `BP-14-CRIME-GENERATION.md` | Focused test suite and generated scenario catalogues | 48 tests in the cited expanded run; 1,600 base archetypes and 1,960 detailed context archetypes are data catalogue sizes, not criteria | Occurrence identity, concealed truth, generated actor/context links and provenance |
| BP15 | `BP-15-CASE-MANAGEMENT.md` | Focused unit and disposable PostgreSQL integration coverage | No separately numbered formal criterion denominator found in the source | Case master, status/ownership history, case events and typed links to incidents/occurrences/investigations |
| BP16 | `BP-16-INVESTIGATION.md` | Formal INV-AT acceptance criteria | 120 criteria | Investigation, leads, hypotheses, decisions, tasks, teams, specialist references and chronology |

**Scenario subtotal:** BP06–BP11 contain 382 numbered scenarios (30 + 44 + 40 + 58 + 90 + 120). This is a test-scenario inventory, **not** 382 formal acceptance criteria.

## 3. BP16 disposition conflict — do not use an unverified summary

The current BP16 specification contains inconsistent criterion-disposition snapshots:
- Its opening status reports 91 PASS, 20 PARTIAL and 9 NOT APPLICABLE (120 total).
- Its later closeout text reports 65 PASS, 31 PARTIAL and 24 BLOCKED (120 total).

These are materially different outcomes. The later text includes current detailed blockers and should not be silently overwritten, but the authoritative BP43 TestDefinition/TestResult evidence register must be reconciled to the exact current commit before using either count as the definitive current status. For database design, all 120 INV-AT IDs remain in scope regardless of their current status.

The active BP16 specification explicitly states that the 120 IDs have BP43 evidence definitions/results, but that does not mean all are passed. The database mapping must preserve the distinction between PASS, PARTIAL, BLOCKED and approved N/A.

## 4. Existing focused test-source inventory

The following owning test files exist in the current tree (file existence is not test execution evidence):

| BP | Candidate test files |
|---|---|
| BP06 | `tests/pkg001/test_bp06_personnel_reference.py`, `test_bp06_npc_personnel_career_acceptance.sql`, `test_bp06_npc_recruit_progression_acceptance.sql`, `test_bp06_population_cap_acceptance.sql`, `test_bp06_personnel_file_index_acceptance.sql`, and additional BP06 acceptance files |
| BP07 | `tests/pkg001/test_bp07_dependency_contracts.py`, `test_bp07_promotion_board.py`, `test_bp07_retirement.py`, plus BP07 career/appointment/retirement SQL acceptance files |
| BP08 | `tests/pkg001/test_bp08_deployment_event_handler.py`, `test_bp08_roster_scheduler.py`, plus UNIT and cross-blueprint SQL acceptance files |
| BP09 | `tests/pkg001/test_bp09_resource_service.py`, `test_bp09_crime_occurrence_service.py`, `test_bp09_lifecycle_chain_contract.py`, and RES SQL acceptance files |
| BP10 | `tests/pkg001/test_bp10_field_activity.py`, `test_bp10_field_activity_handover_handler.py`, `test_bp10_field_activity_read.py`, `test_bp10_npc_patrol_postgres.py`, `test_bp10_patrol_route_execution.py`, plus PAT SQL acceptance files |
| BP11 | `tests/pkg001/test_bp11_application.py`, `test_bp11_cad_lifecycle.py`, `test_bp11_contact_intake.py`, `test_bp11_dispatch_lifecycle.py`, `test_bp11_message_transport.py`, `test_bp11_recovery.py`, plus COM SQL acceptance files |
| BP12 | `tests/pkg001/test_bp12_incident_service.py`, `test_bp12_command_handover_postgres.py`, `test_bp12_incident_supervision.py`, `test_bp12_authorised_operational_timeline.py`, plus BP10/BP12 handover SQL acceptance |
| BP13 | `tests/pkg001/test_bp13_crime_classification.py`, `test_bp13_game_crime_hierarchy.py`, `test_bp13_reference_catalogues.py`, `test_bp13_supplementary_sources.py` |
| BP14 | `tests/pkg001/test_bp14_crime_generation.py`, `test_bp14_occurrence_expansion.py`, `test_bp14_realism.py`, plus shared hidden-truth firewall tests |
| BP15 | `tests/pkg001/test_bp15_case_management.py`, `test_bp15_case_owner_assigned_handler.py`, `test_bp15_player_case_commands.py`, `test_postgres_case_port.py` |
| BP16 | `tests/pkg001/test_bp16_investigation.py`, `test_bp16_acceptance_reconciliation.py`, `test_bp16_postgres_integration.py`, `test_bp16_specialist_bridge.py`, `test_bp16_specialist_owner_integrity.py`, `test_bp16_specialist_read_authorization.py`, `test_bp16_bp43_evidence_reconciliation.py` |

## 5. Database design implications

1. Do not allocate one physical table per scenario. Scenario IDs map to the domain-owned records and state transitions already described in the BP01–BP44 ownership matrix.
2. BP06 owns personnel dossiers; BP07 owns career progression; BP08 owns units and deployment; BP09 owns police resource custody/readiness; BP10 owns patrol/field activity; BP11 owns calls/CAD/dispatch; BP12 owns the incident master. Preserve these ownership boundaries even where a transaction crosses several BPs.
3. BP13 owns classification catalogues and decisions; BP14 owns occurrence truth and generator provenance; BP15 owns case lifecycle; BP16 owns investigation work and its leads/tasks/decisions. Do not collapse these into one crime/case table.
4. BP12 must link BP11 calls and BP10 field events rather than copying their authoritative source records.
5. BP16 specialist records remain owned by BP17–BP27. BP16 links exact typed owner records and persists its own investigation activity; it must not create a second specialist record store.
6. The 382 BP06–BP11 scenarios and 120 BP16 criteria require criterion/scenario-to-record/test mapping. BP12–BP15 need source-specific criterion normalization where no separate formal denominator exists.
7. The current live Neon production database has no application schemas or tables. Runtime SQL and existing disposable acceptance are design evidence only; they do not prove production persistence.

## 6. Next traceability work

- Extract all 120 BP16 INV-AT IDs and map each to its owning record family, BP38 persistence path, exact test/evidence reference and current disposition.
- Reconcile the 30/44/40/58/90/120 scenario catalogues against BP43 evidence without calling them formal criteria.
- Map BP12–BP15's acceptance outcome tables to exact owning tests and persistence interfaces.
- Resolve the BP16 conflicting status snapshots against the BP43 evidence register.
- Continue application SQL/runtime dependency extraction before producing the physical Architecture v2 table/column catalogue.

No code, test, schema, migration, Neon data or deployment was changed by this inventory.


## 7. BP16 criterion-level register

The full 120-item BP16 database traceability register has now been created at [SALTWATER-BP16-CRITERION-DATABASE-TRACEABILITY-V1.md](SALTWATER-BP16-CRITERION-DATABASE-TRACEABILITY-V1.md). It maps each INV-AT ID to the owning investigation record family, persistence class and candidate test/evidence group. The conflicting BP16 status snapshots remain unresolved and must be reconciled against the BP43 evidence ledger before any completion percentage is reported.


## 8. BP12–BP15 source-specific mapping

The source-specific acceptance normalisation for BP12–BP15 is now recorded in [SALTWATER-BP12-15-ACCEPTANCE-DATABASE-TRACEABILITY-V1.md](SALTWATER-BP12-15-ACCEPTANCE-DATABASE-TRACEABILITY-V1.md). It preserves BP12's six completion outcomes, BP13's ten criterion-to-test rows, BP14's suite/catalogue acceptance and BP15's narrative/test-function coverage without inventing formal criterion IDs.

The targeted BP12 runtime scan also discovered `sw_incident`, increasing the known runtime schema namespace count from 13 to 14. The runtime dependency inventory and schema reconciliation documents have been corrected. The complete runtime tree scan remains open.


## 9. BP06–BP11 scenario index

The 382 BP06–BP11 scenario IDs and their existing evidence-matrix locations are indexed in [SALTWATER-BP06-11-SCENARIO-DATABASE-TRACEABILITY-INDEX-V1.md](SALTWATER-BP06-11-SCENARIO-DATABASE-TRACEABILITY-INDEX-V1.md). Dedicated row-level matrices exist for BP06, BP07, BP08, BP10 and BP11. BP09's 58 RES scenarios are not yet mapped row-by-row to current assertions; its 63-object lifecycle acceptance fixture is not a substitute for that mapping.

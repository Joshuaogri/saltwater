# BP09–BP16 source-to-test traceability crosswalk

**Date:** 2026-12-29  
**Branch:** `main`  
**Owner:** BP43 — Testing and Quality Assurance  
**Purpose:** Complete the missing BP09–BP16 segment of the 44-division source-to-test inventory. This is a traceability register, not a declaration that every mapped test passed or that any division is complete.

## Governing rules

- BP09–BP16 remain eight distinct owners. This crosswalk does not transfer domain ownership to BP43.
- Stable source identifiers are preserved exactly where they exist: RES, PAT, COM and INV.
- BP12, BP13, BP14 and BP15 source specifications do not use one consistent stable AT identifier scheme. Their named acceptance sections and reconciliation tables are used as source anchors; no IDs are invented.
- A test path is a mapped test asset, not execution evidence. Passing evidence must identify the exact workflow run and commit.
- The historical document `docs/implementation/BP09-consolidated-reconciliation-2026-12-01.md` is explicitly superseded as a BP09 ownership authority and is not used as the current BP09 source. Current BP09 is Police Resources.

## Division crosswalk

| Division | Authoritative source and acceptance anchors | Mapped test assets | Traceability disposition |
|---|---|---|---|
| **BP09 — Police Resources** | `docs/blueprint/divisions/BP-09-POLICE-RESOURCES.md`; stable `RES-001`–`RES-058` source identifiers. | `tests/pkg001/test_bp09_resource_service.py`; `tests/pkg001/test_bp09_player_resource_command.py`; `tests/pkg001/test_bp09_lifecycle_chain_contract.py`; `tests/pkg001/test_bp09_fresh_schema_contract.py`; `tests/pkg001/test_bp09_stock_substitute_sql_contract.py`; `tests/pkg001/bp09_asset_reservation_acceptance.sql`; `tests/pkg001/bp09_resource_lifecycle_acceptance.sql`. | Source IDs and current-owner test assets are inventoried. Exact RES-ID-to-individual-assertion mapping and complete current-run evidence remain partial. |
| **BP10 — Patrol Operations** | `docs/blueprint/divisions/BP-10-PATROL-OPERATIONS.md`; `docs/blueprint/divisions/BP-10-PAT-TRACEABILITY.md`; stable `PAT-001`–`PAT-090` scenarios and grouped evidence map. | `tests/pkg001/test_bp10_field_activity.py`; `tests/pkg001/test_bp10_coverage_evidence_contract.py`; `tests/pkg001/test_bp10_patrol_route_execution.py`; `tests/pkg001/test_bp10_npc_patrol_scheduler.py`; `tests/pkg001/test_bp10_access_node_connector.py`; `tests/pkg001/bp10_consolidated_acceptance.sql`; `tests/pkg001/bp10_patrol_lifecycle_acceptance.sql`. | All 90 PAT scenarios have named owner/interface rows and grouped test anchors. Several cross-owner scenarios remain partial by design; a mapped scenario is not automatically passed. |
| **BP11 — Emergency Communications** | `docs/blueprint/divisions/BP-11-EMERGENCY-COMMUNICATIONS.md`; `docs/implementation/BP11-COM-001-120-TRACEABILITY-2026-12-06.md`; stable `COM-001`–`COM-120` identifiers and ten consolidated gates. | `tests/pkg001/test_bp11_com_traceability.py`; `tests/pkg001/test_bp11_contact_intake.py`; `tests/pkg001/test_bp11_dispatch_lifecycle.py`; `tests/pkg001/test_bp11_message_transport.py`; `tests/pkg001/test_bp11_recovery.py`; `tests/pkg001/bp11_contact_intake_acceptance.sql`; `tests/pkg001/bp11_dispatch_lifecycle_acceptance.sql`. | All 120 COM identifiers have explicit owner-boundary dispositions in the source register. Current passing evidence is separately scoped to the run references in that register. |
| **BP12 — Incident Management** | `docs/blueprint/divisions/BP-12-INCIDENT-MANAGEMENT.md`; named “Acceptance and completion” bullets: idempotent creation, event-backed lifecycle, NPC command assignment, acknowledged handover, provenance timeline, BP10/BP11 integration and disposable PostgreSQL acceptance. | `tests/pkg001/test_bp12_incident_service.py`; `tests/pkg001/test_bp12_incident_supervision.py`; `tests/pkg001/test_bp12_authorised_command_handover.py`; `tests/pkg001/test_bp12_authorised_location_history.py`; `tests/pkg001/test_bp12_authorised_operational_timeline.py`; `tests/pkg001/test_bp12_command_handover_postgres.py`. | Named source acceptance anchors map to focused unit and PostgreSQL integration assets. No stable BP12-AT IDs are fabricated. |
| **BP13 — Crime Architecture** | `docs/blueprint/divisions/BP-13-CRIME-ARCHITECTURE.md`; explicit “Criterion-to-test reconciliation” table and 100-case acceptance fixture. | `tests/pkg001/test_bp13_classification_service.py`; `tests/pkg001/test_bp13_player_api.py`; `tests/pkg001/test_bp13_crime_classification.py`; `tests/pkg001/test_bp13_game_crime_hierarchy.py`; `tests/pkg001/test_bp13_reference_catalogues.py`; `tests/pkg001/test_bp12_incident_created_handler.py`. | Every named BP13 reconciliation row identifies test anchors. The 100-case fixture and durable PostgreSQL claims remain limited to their cited runs. |
| **BP14 — Crime Generation** | `docs/blueprint/divisions/BP-14-CRIME-GENERATION.md`; named “Acceptance and regression” suite, hidden-truth firewall, exact bingo reveal, deterministic generation and BP36 relationship reuse. | `tests/pkg001/test_bp14_occurrence_expansion.py`; `tests/pkg001/test_bp14_crime_generation.py`; `tests/pkg001/test_bp14_realism.py`; `tests/pkg001/test_bp14_case_hidden_truth_revealer.py`; `tests/pkg001/test_hidden_truth_firewall.py`; `tests/pkg001/test_crime_occurrence.py`. | The acceptance suite is explicitly mapped. Its source records a bounded 57-test completion run; it does not claim exhaustive execution of every possible catalogue combination. |
| **BP15 — Case Management** | `docs/blueprint/divisions/BP-15-CASE-MANAGEMENT.md`; named “Acceptance coverage” and “Expanded case-administration and supervisory depth” sections. | `tests/pkg001/test_bp15_case_management.py`; `tests/pkg001/test_bp15_player_case_commands.py`; `tests/pkg001/test_bp15_case_owner_assigned_handler.py`; `tests/pkg001/test_bp16_case_bridge.py`. | Case lifecycle, idempotency, ownership, history, PostgreSQL adapter and BP08 integration anchors are mapped. Production installation is a separate state from disposable acceptance. |
| **BP16 — Investigation** | `docs/blueprint/divisions/BP-16-INVESTIGATION.md`; `docs/blueprint/divisions/BP-16-INV-AT-RECONCILIATION.md`; `docs/implementation/BP16-BP43-criterion-evidence-register-2026-12-09.md`; stable `INV-AT` source IDs. | `tests/pkg001/test_bp16_acceptance_reconciliation.py`; `tests/pkg001/test_bp16_compact_acceptance_catalogue.py`; `tests/pkg001/test_bp16_bp43_evidence_reconciliation.py`; `tests/pkg001/test_bp16_postgres_integration.py`; `tests/pkg001/test_bp16_investigation.py`; `tests/pkg001/test_bp16_durable_correction_postgres.py`. | All 120 historical INV criteria have BP43 evidence records and explicit PASS/PARTIAL/NOT APPLICABLE dispositions; 111 PASS and 9 NOT APPLICABLE are not conflated with the compact 30-suite sign-off denominator. |

## Relationship to the full 44-division inventory

This file closes the BP09–BP16 source-inventory gap. It complements, and does not replace, the existing source crosswalks for BP01–BP08 and BP17–BP44, including:

- `docs/implementation/BP02-BP01-criterion-evidence-crosswalk-2026-12-12.md`
- `docs/implementation/BP03-criterion-to-test-evidence-reconciliation-2026-12-07.md`
- `docs/implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md`
- `docs/implementation/BP05-criterion-to-test-traceability-2026-11-30.md`
- `docs/implementation/BP06-BP08-CANONICAL-TEST-TRACEABILITY-2026-12-01.md`
- `docs/implementation/BP17-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md`
- `docs/implementation/BP18-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md`
- `docs/implementation/BP19-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md`
- `docs/implementation/BP20-27-source-to-streamlined-acceptance-crosswalk-2026-12-09.md`
- `docs/implementation/BP28-35-source-to-streamlined-acceptance-crosswalk-2026-12-09.md`
- `docs/implementation/BP36-44-source-to-streamlined-acceptance-crosswalk-2026-12-09.md`

**Remaining BP43-AT-01 work:** automate criterion-level reconciliation across the grouped crosswalks, verify every mapped path and current run, and report uncovered, stale or owner-delegated criteria without promoting them to PASS.

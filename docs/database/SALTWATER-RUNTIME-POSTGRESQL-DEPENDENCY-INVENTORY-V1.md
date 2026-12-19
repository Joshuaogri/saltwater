# Saltwater Runtime PostgreSQL Dependency Inventory

**Version:** 0.1 — runtime-source inventory, 2026-12-19  
**Status:** INVENTORY COMPLETE FOR THE 27 DATABASE/STORE-NAMED RUNTIME MODULES INSPECTED — NOT A DDL SPECIFICATION  
**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Production target:** Neon project `misty-breeze-20463094`, branch `production`, database `neondb` (read-only audited; no writes).

## 1. Executive findings

- The current `main` tree contains **217 SQL files**, but the SQL files are under tests, benchmarks, and one seed directory; there are **no** `db/migrations/`, `db/domain-migrations/`, or `db/proposals/` files/directories in the current tree.
- The 27 runtime modules whose paths indicate PostgreSQL, stores, recovery, persistence or database integration reference **14 PostgreSQL schemas** (after the BP12 follow-up scan): `sw_auth`, `sw_comms`, `sw_core`, `sw_crime`, `sw_governance`, `sw_hr`, `sw_incident`, `sw_names`, `sw_people`, `sw_player`, `sw_police`, `sw_property`, `sw_runtime`, `sw_social`.
- The live Neon production database currently has only `public`, zero user tables/routines and no migration ledger. None of these runtime SQL references is currently proven present in production.
- Runtime source therefore describes intended/current application interfaces, not a live production schema. The fresh Architecture v2 must reconcile every referenced object with the active BP owner, exact DDL, migration dependency and tests before the first migration is authored.

## 2. Runtime module → SQL object inventory

Object names below are qualified references extracted from the source code of the named modules. A name may be a table, view, SQL function or procedure; classify its exact PostgreSQL object type from the SQL call/context before DDL is written.

| Runtime module | Qualified SQL dependencies |
|---|---|
| `runtime/bp04_business_lifecycle_store.py` | `sw_property.record_business_operational_event` |
| `runtime/bp10_npc_patrol_postgres.py` | `sw_police.unit_deployment`, `unit_deployment_member`, `unit_membership`, `personnel_service_current`, `career_episode`, `unit_readiness`, `unit_profile`, `unit_resource_readiness`, `roster_assignment_attendance_at_tick`, `sw_player.identity_binding`, `unit_capability_qualification_requirement`, `personnel_qualification_current`, `field_activity`, `patrol_coverage_plan`, `patrol_coverage_plan_beat`, `patrol_beat`, `start_field_activity` (all `sw_police` except player binding) |
| `runtime/bp11_recovery.py` | `sw_comms.bp11_recovery_work_item_extended` |
| `runtime/bp33_civilian_employment_postgres.py` | `sw_people.person`, `sw_property.business`, `sw_property.organisation` |
| `runtime/bp33_civilian_employment_store.py` | `sw_hr.start_civilian_employment` |
| `runtime/bp33_civilian_requisition_postgres.py` | `sw_hr.civilian_requisition`, `civilian_candidate_evidence`, `sw_runtime.state`, `sw_hr.fill_civilian_requisition` |
| `runtime/bp33_civilian_roster_postgres.py` | `sw_hr.employment`, `employment_weekly_shift`, `sw_property.business_daily_schedule`, `organisation_daily_schedule`, `sw_people.person`, `sw_property.business`, `sw_property.organisation` |
| `runtime/bp33_civilian_roster_store.py` | `sw_hr.record_civilian_weekly_shift`, `sw_hr.employment_weekly_shift`, `sw_hr.employment` |
| `runtime/bp36_postgres.py` | `sw_social.social_context_event`, `relationship_record`, `relationship_party`, `relationship_state_version`, `household_record`, `household_membership` |
| `runtime/bp38_record_store.py` | `sw_core.canonical_record`, `sw_core.canonical_record_event` |
| `runtime/chief_selection_store.py` | `sw_police.personnel`, `sw_people.population_state_at_tick`, `sw_police.personnel_service_at_tick`, `career_episode`, `career_rank_assignment`, `rank_definition`, `service_number_history`, `chief_selection_cycle`, `chief_interview_assessment` |
| `runtime/crime_occurrence_persistence.py` | `sw_crime.create_occurrence` |
| `runtime/postgres_academy_recruitment.py` | `sw_police.personnel`, `recruit_supervisor_authorisation`, `recruit_intake`, `accept_recruit_intake` |
| `runtime/postgres_bp16_specialist_owner_port.py` | `sw_police.save_investigation_specialist_owner_record`, `investigation_specialist_owner_record`, `investigation_specialist_owner_event` |
| `runtime/postgres_bp30_authority.py` | `sw_governance.decision_execution_authorises`, `delegate_authority`, `decision_authorises` |
| `runtime/postgres_case_port.py` | `sw_police.register_case_record`, `case_record`, `case_event`, `update_case_administration`, `change_case_state`, `assign_case_owner`, `sw_core.simulation_event`, `event_type`, `sw_runtime.state`, `submit_event_work` |
| `runtime/postgres_deployment_port.py` | `sw_runtime.state`, `sw_police.unit_deployment`, `unit_deployment_event`, `create_authorised_unit_deployment`, `unit_deployment_resource`, `resource_allocation`, `resource_asset`, `resource_model`, `assign_unit_deployment_vehicle`, `record_dispatch_route_assessment`, `record_dispatch_reassignment_handover`, `record_dispatch_route_correction`, `acknowledge_dispatch_route_update`, `transition_unit_deployment` |
| `runtime/postgres_investigation_port.py` | `sw_runtime.resolve_bp02_location`, `sw_police.save_investigation_snapshot`, `record_investigation_activity`, `investigation_record`, `bind_investigation_checkpoint`, `validate_investigation_checkpoint`, `investigation_event` |
| `runtime/postgres_naming.py` | `sw_names.reserve_name`, `reserve_business_name`, `reserve_text_entity_name`, `search_text_entity_name`, `search_business_name`, `record_generation_batch`, `add_alias`, `change_status`, `search_name` |
| `runtime/postgres_npc_action_evidence.py` | `sw_hr.employment_weekly_shift`, `employment` |
| `runtime/postgres_npc_action_population.py` | `sw_hr.employment`, `sw_people.person`, `population_state`, `sw_police.personnel`, `sw_player.identity_binding` |
| `runtime/postgres_npc_dispatch.py` | `sw_police.personnel`, `personnel_service_current`, `sw_people.person`, `sw_runtime.state`, `unit_membership`, `authorised_post_component_owner_at`, `unit_profile`, `career_post_appointment`, `position_definition`, `sw_player.identity_binding`, `unit_current_status`, `unit_readiness` |
| `runtime/postgres_security.py` | `sw_auth.session`, `principal`, `policy_version`, `principal_role`, `audit`, `matching_permission_grants`, `issue_delegated_authority`, `revoke_delegated_authority`, `sw_police.personnel_service_current` |
| `runtime/postgres_sessions.py` | `sw_auth.principal`, `policy_version`, `session` |
| `runtime/recovery.py` | `sw_runtime.capture_checkpoint_manifest`, `capture_domain_record_manifest`, `validate_checkpoint_manifest`, `validate_domain_record_manifest`, `begin_event_claim_recovery`, `reconcile_event_claim`, `resolve_quarantined_event_claim`, `finish_event_claim_recovery` |

The above inventory is not a complete search of every Python module in the repository; it covers the 27 modules selected by their database/store/recovery/persistence naming. Other runtime files (including `runtime/event_engine.py` and `runtime/scheduling.py`) were separately inspected and add `sw_runtime.claim_due_event_work`, `sw_runtime.create_schedule`, `claim_due_schedule`, `release_unstarted_schedule_claim` and `finish_schedule`.

## 3. Schema inventory and likely owner mapping

| Schema referenced by runtime | Main ownership area to reconcile |
|---|---|
| `sw_auth` | BP42 identity/session, role/policy, grants/delegation and audit |
| `sw_comms` | BP11 communications/recovery work |
| `sw_core` | BP35 event envelope and BP38 canonical record envelope |
| `sw_crime` | BP14 occurrence generation and restricted occurrence creation |
| `sw_governance` | BP30 authority and delegation |
| `sw_hr` | BP33 civilian employment/requisition/roster; confirm BP06/BP07 personnel and career boundaries |
| `sw_incident` | BP12 incident master, decision/assessment history, operational timeline and command handover; BP11/BP10 remain source owners for their own events |
| `sw_names` | SW-UNS canonical naming service; typed owner bindings to BP02/BP03/BP04 and other domains |
| `sw_people` | BP03 canonical person/population |
| `sw_player` | BP40 player-to-person/career binding |
| `sw_police` | BP05–BP16 police structures, personnel, units, deployments, cases, investigations and specialist snapshots |
| `sw_property` | BP04 property/business/organisation and operational event interfaces |
| `sw_runtime` | BP35 event work, BP37 schedule execution and BP39 checkpoint/recovery functions |
| `sw_social` | BP36 relationships, households and membership history |

This is a source-code ownership mapping, not an approved schema list. BP12 incident master ownership and BP11 call/CAD ownership must remain distinct even where both are in `sw_police` or `sw_comms`. BP16 specialist snapshots must not take ownership of BP17–BP27 records. BP38 canonical envelopes must not become a universal untyped substitute for domain tables or typed foreign keys.

## 4. Missing source DDL and migration authority

The current `db/` tree contains `db/migrations/0001_database_bootstrap.sql`, `0002_sw_uns_registry_storage.sql` and `0003_sw_uns_registry_routines.sql`, alongside the 9 benchmarks and one BP03 seed. The test SQL remains acceptance/fixture material, not a migration sequence. Migrations 0001–0003 are limited to the fresh foundation and SW-UNS; they do not provide the full DDL needed to provision all runtime-referenced domain schemas, tables, functions, constraints and grants.

Do not recreate the deleted historical migration system or apply test SQL as migrations. Continue the fresh sequence from 0004 using approved BP ownership and runtime contracts, and validate each exact increment in disposable PostgreSQL before considering production.

## 5. Required next extraction and reconciliation

1. Inspect the 27 runtime modules and the separately identified event/schedule modules against their exact owning BP criteria.
2. For every qualified reference, classify table/view/function/procedure, read/write behavior, expected columns and parameter/result contract, owner BP, transaction boundary, idempotency key, security principal and test coverage.
3. Search the remaining runtime modules for SQL references not covered by the filename-based inventory.
4. Reconcile all 217 SQL files by purpose: benchmark, seed, fixture, acceptance, historical-only or future migration input. Do not execute test or benchmark SQL against Neon.
5. Resolve the 13-schema runtime footprint against Architecture v1's conceptual schema list and BP ownership rules; do not create schemas just because a name appears in code.
6. Produce the complete table/column/constraint/function/grant catalogue and migration dependency graph. The 0001–0003 foundation is the only implemented exception; no further domain migration or Neon production write is authorised until the relevant owner contract is complete and separately approved.

No production SQL write, data import, Vercel build/deployment or Render operation was performed by this inventory.


### SQL file role count (current tree)

The 217 SQL files currently break down as follows:

| Location | Files | Interpretation |
|---|---:|---|
| `db/benchmarks/` | 9 | Storage/performance benchmark fixtures, not migration DDL |
| `db/seed/` | 1 | BP03 opening police identity materialisation seed, not schema migration |
| `scripts/` | 1 | Legacy baseline inspection script |
| `tests/` | 206 | Test fixtures, acceptance and validation SQL; not production migration inputs |
| **Total** | **217** | No current migration/proposal directory |

This means no production DDL should be reconstructed by bulk-applying the existing SQL files. Their purpose must be preserved and each test fixture's required schema must be traced to the new approved DDL.


## 6. BP12 follow-up correction — 2026-12-19

The initial filename-selected scan omitted BP12 modules because their paths do not contain PostgreSQL/store/database terms. A targeted follow-up of the four BP12 persistence/supervision modules found the additional `sw_incident` namespace and these references:

| Runtime module | Qualified SQL dependencies |
|---|---|
| `runtime/bp12_incident_service.py` | `sw_incident.incident_current`, `incident_location`, `transition_incident`, `record_incident_assessment`, `incident_decision`, `create_incident`, `incident`; `sw_core.simulation_event`, `event_type`; `sw_runtime.state`, `event_work`, `submit_event_work` |
| `runtime/bp12_incident_operational_events.py` | `sw_incident.record_operational_timeline_event`, `operational_timeline`, `record_command_handover`, `command_handover_history` |
| `runtime/bp12_incident_location_history.py` | `sw_incident.incident_location_history` |
| `runtime/bp12_incident_supervision.py` | `sw_incident.record_incident_assessment`, `incident_decision`, `incident`, `incident_location`; `sw_core.simulation_event`, `event_type`; `sw_runtime.state`; `sw_police.unit_command_roles_at_tick`, `personnel`, `career_episode`; `sw_player.identity_binding` |

The runtime schema count is therefore **14**, not 13. The original inventory remains a filename-selected subset rather than a complete scan of all runtime modules; BP12 demonstrates why a full-tree SQL dependency scan is still required. The BP12 acceptance mapping is in `SALTWATER-BP12-15-ACCEPTANCE-DATABASE-TRACEABILITY-V1.md`.



## 7. Fresh foundation implementation update — 2026-12-19

The three current migrations have passed a clean install, catalogue fingerprint verification, idempotent replay and forced rollback on disposable PostgreSQL 18.7. Migration 0002 establishes SW-UNS storage and the ICU/pg_trgm normalizer; 0003 adds controlled reservation/search/status routines, owner fail-closed checks and transaction-bound generation preflight. The owner-contract rows remain disconnected until BP02, BP03 and BP04 tables are installed.

The inventory above remains an audit of the selected 27 persistence modules, not a claim that every runtime query has been reconciled. The next domain migrations must be based on the complete BP01–BP44 ownership matrix and source-specific SQL contracts. No production Neon DDL or world-data import has occurred.
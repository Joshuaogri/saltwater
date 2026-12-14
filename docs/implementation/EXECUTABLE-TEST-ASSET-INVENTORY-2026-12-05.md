# Saltwater executable test asset inventory — 2026-12-05

**Branch:** `main`  
**Source:** repository tree at the inventory commit  
**Purpose:** identify existing test assets before deduplication. This is an asset inventory, not a claim that every file is a unique acceptance test or that every blueprint is complete.

## Counts

- Total Python and SQL test assets: **295**
- Python test assets: **156**
- SQL test assets: **139**

A file may be a fixture, helper, concurrency setup, assertion script, performance test or executable test module. File counts must not be represented as acceptance-scenario counts.

## Mapping status

Blueprint labels below are inferred from filenames only. **Pending semantic mapping** means the file must be inspected and linked to canonical acceptance IDs before any consolidation or deletion. `Unassigned` and `Cross-cutting` entries need manual ownership decisions.

## Full asset register

| Repository path | Type | Filename-derived area | Acceptance mapping |
|---|---|---|---|
| `tests/database/test_legacy_baseline.py` | Python | Cross-cutting | Pending semantic mapping |
| `tests/database/test_migrate.py` | Python | Cross-cutting | Pending semantic mapping |
| `tests/database/test_migrate_bp02.py` | Python | Cross-cutting | Pending semantic mapping |
| `tests/pkg001/auth_persistence_acceptance.sql` | SQL | Unassigned | Pending semantic mapping |
| `tests/pkg001/backup_restore_assert.sql` | SQL | Unassigned | Pending semantic mapping |
| `tests/pkg001/bp02_geography_archive_acceptance.sql` | SQL | BP02 | Pending semantic mapping |
| `tests/pkg001/bp03_historical_population_state_reader_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/bp03_individual_simulation_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/bp03_person_attribute_claims_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/bp03_person_knowledge_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/bp03_person_routines_movement_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/bp04_01_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_01_geography_fixture.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_02_profile_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_03_stage_b_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_03_stage_d_dossier_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_03_stage_e_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_03_stage_e_test_support.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_agreement_event_history_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_archive_only_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_business_operational_state_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_business_search_performance.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_facility_operational_state_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_joint_title_transfer_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_letting_authority_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_lifecycle_attribution_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_occupancy_dispute_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_off_map_organisation_containment_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_ownership_interest_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_property_import_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_property_schema_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_public_authority_separation_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_stock_ledger_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/bp05_architecture_controls_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_cycle_concurrency_setup.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_incumbent_review_and_npc_intention_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_interview_assessment_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_retirement_runtime_database_e2e.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_review_writers_and_npc_renewal_policy_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_runtime_database_e2e.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_selection_cycle_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_term_ledger_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_chief_term_lifecycle_writer_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_command_succession_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_command_succession_positive_path_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_coordinated_reorganisation_writer_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_function_coverage_supersession_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_paused_clock_runtime_database_e2e.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_player_chief_renewal_command_boundary_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_reorganisation_concurrency_setup.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_reorganisation_ownership_history_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_structure_change_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp05_structure_change_security_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/bp06_effective_tick_workforce_reconciliation_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp06_npc_personnel_career_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp06_npc_recruit_progression_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp06_qualification_eligibility_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp06_service_career_continuity_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp06_temporal_personnel_reporting_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/bp07_effective_unit_supervisory_readiness_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_npc_post_concurrency_setup.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_npc_post_transfer_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_npc_post_vacate_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_npc_rank_transition_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_positive_patrol_supervisory_readiness_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_retirement_contract_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp07_retirement_positive_path_acceptance.sql` | SQL | BP07 | Pending semantic mapping |
| `tests/pkg001/bp08_assignment_attendance_reconciliation_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_bp33_full_shift_work_rest_readiness_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_bp33_roster_attendance_evidence_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_bp33_roster_availability_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_capability_dispatch_readiness_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_capability_qualification_readiness_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_completed_shift_attendance_reconciliation_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_consolidated_roster_eligibility_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_controlled_npc_roster_assignment_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_director_roster_publication_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_exact_work_rest_policy_binding_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_full_shift_leave_coverage_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_npc_appointment_writer_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_protected_unit_roster_reader_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_roster_assignment_lifecycle_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_roster_coverage_shortfall_reader_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_roster_plan_lifecycle_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_roster_planning_foundation_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_roster_slot_npc_candidate_readiness_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_temporal_post_ownership_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_unit_command_role_reconciliation_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_unit_post_staffing_reconciliation_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_upcoming_shift_candidate_coverage_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_vacancy_qualification_candidates_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp08_vacancy_rank_fit_candidates_acceptance.sql` | SQL | BP08 | Pending semantic mapping |
| `tests/pkg001/bp09_occurrence_storage_acceptance.sql` | SQL | BP09 | Pending semantic mapping |
| `tests/pkg001/bp09_occurrence_writer_acceptance.sql` | SQL | BP09 | Pending semantic mapping |
| `tests/pkg001/bp10_accepted_field_activity_handover_acceptance.sql` | SQL | BP10 | Pending semantic mapping |
| `tests/pkg001/bp10_director_handover_acceptance.sql` | SQL | BP10 | Pending semantic mapping |
| `tests/pkg001/bp10_field_activity_acceptance.sql` | SQL | BP10 | Pending semantic mapping |
| `tests/pkg001/bp10_field_activity_read_acceptance.sql` | SQL | BP10 | Pending semantic mapping |
| `tests/pkg001/bp11_deployment_creation_acceptance.sql` | SQL | BP11 | Pending semantic mapping |
| `tests/pkg001/bp11_deployment_state_synchronisation_acceptance.sql` | SQL | BP11 | Pending semantic mapping |
| `tests/pkg001/bp11_deployment_vehicle_reservation_acceptance.sql` | SQL | BP11 | Pending semantic mapping |
| `tests/pkg001/bp11_dispatch_lifecycle_acceptance.sql` | SQL | BP11 | Pending semantic mapping |
| `tests/pkg001/bp11_task_capability_qualification_acceptance.sql` | SQL | BP11 | Pending semantic mapping |
| `tests/pkg001/bp12_bp10_handover_timeline_acceptance.sql` | SQL | BP12 | Pending semantic mapping |
| `tests/pkg001/bp30_governance_authority_records_acceptance.sql` | SQL | BP30 | Pending semantic mapping |
| `tests/pkg001/bp30_institutional_agreement_acceptance.sql` | SQL | BP30 | Pending semantic mapping |
| `tests/pkg001/bp31_minimum_professional_standards_acceptance.sql` | SQL | BP31 | Pending semantic mapping |
| `tests/pkg001/bp32_academy_admission_age_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp32_academy_admission_age_guard_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp32_assessment_authority_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp32_assessment_outcome_evidence_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp32_controlled_qualification_definition_award_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp32_qualification_award_authority_acceptance.sql` | SQL | BP32 | Pending semantic mapping |
| `tests/pkg001/bp33_controlled_work_rest_policy_writer_acceptance.sql` | SQL | BP33 | Pending semantic mapping |
| `tests/pkg001/bp33_minimum_hr_leave_attendance_acceptance.sql` | SQL | BP33 | Pending semantic mapping |
| `tests/pkg001/bp33_work_rest_policy_registry_acceptance.sql` | SQL | BP33 | Pending semantic mapping |
| `tests/pkg001/bp34_commitment_concurrency_setup.sql` | SQL | BP34 | Pending semantic mapping |
| `tests/pkg001/bp34_controlled_budget_approval_acceptance.sql` | SQL | BP34 | Pending semantic mapping |
| `tests/pkg001/bp34_police_post_funding_acceptance.sql` | SQL | BP34 | Pending semantic mapping |
| `tests/pkg001/bp39_recovery_acceptance.sql` | SQL | BP39 | Pending semantic mapping |
| `tests/pkg001/bp42_decision_scoped_permission_reader_acceptance.sql` | SQL | BP42 | Pending semantic mapping |
| `tests/pkg001/career_history_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/database_acceptance.sql` | SQL | Cross-cutting | Pending semantic mapping |
| `tests/pkg001/event_dispatch_acceptance.sql` | SQL | BP35 | Pending semantic mapping |
| `tests/pkg001/geography_identity_map_acceptance.sql` | SQL | BP02 | Pending semantic mapping |
| `tests/pkg001/household_membership_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/incident_management_acceptance.sql` | SQL | BP12 | Pending semantic mapping |
| `tests/pkg001/naming_acceptance.sql` | SQL | BP04 | Pending semantic mapping |
| `tests/pkg001/opening_personnel_cohort_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/person_residence_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/personnel_service_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/police_architecture_acceptance.sql` | SQL | BP05 | Pending semantic mapping |
| `tests/pkg001/population_cap_fixture.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/population_union_acceptance.sql` | SQL | BP03 | Pending semantic mapping |
| `tests/pkg001/recruit_entry_acceptance.sql` | SQL | BP06 | Pending semantic mapping |
| `tests/pkg001/resource_readiness_acceptance.sql` | SQL | BP09 | Pending semantic mapping |
| `tests/pkg001/scheduling_acceptance.sql` | SQL | BP37 | Pending semantic mapping |
| `tests/pkg001/security_boundary.sql` | SQL | Cross-cutting | Pending semantic mapping |
| `tests/pkg001/storage_benchmark.sql` | SQL | BP38 | Pending semantic mapping |
| `tests/pkg001/sw_db_001_acceptance.sql` | SQL | Unassigned | Pending semantic mapping |
| `tests/pkg001/sw_db_001_backup_restore_assert.sql` | SQL | Unassigned | Pending semantic mapping |
| `tests/pkg001/sw_db_001_world_fixture.sql` | SQL | Unassigned | Pending semantic mapping |
| `tests/pkg001/temporal_configuration_acceptance.sql` | SQL | BP37 | Pending semantic mapping |
| `tests/pkg001/temporal_runtime_reader_fixture.sql` | SQL | BP37 | Pending semantic mapping |
| `tests/pkg001/test_authorization.py` | Python | BP42 | Pending semantic mapping |
| `tests/pkg001/test_bp01_foundations.py` | Python | BP01 | Pending semantic mapping |
| `tests/pkg001/test_bp02_address_access_reconciliation.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_address_frontage_exception_resolution.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_address_review_register.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_bridge_connector_engineering_register.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_domain_migration.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_fictional_geography_release.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_geography_archive_importer.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_no_building_site_reconciliation.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_operational_geography_package.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp02_parcel_address_identity.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_bp04_01_contract.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_02_contract.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_03_stage_b_contract.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_archive_reader.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_business_registry_audit.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_concurrent_handover.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_geography_reconciliation.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_global_name_reconciliation.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_global_name_reservation.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_lookup.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_lookup_archives.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_player_commands_archives.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_police_access.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_property_stack_importer.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_source_inventory.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp04_subletting_lifecycle_concurrency.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_lifecycle_integration.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_renewal_decision.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_renewal_scheduler.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_selection_cycle.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_succession_scheduler.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_chief_term_scheduler.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp05_organisation_command_handover_handler.py` | Python | BP05 | Pending semantic mapping |
| `tests/pkg001/test_bp06_personnel_reference.py` | Python | BP06 | Pending semantic mapping |
| `tests/pkg001/test_bp07_retirement.py` | Python | BP07 | Pending semantic mapping |
| `tests/pkg001/test_bp07_retirement_scheduler.py` | Python | BP07 | Pending semantic mapping |
| `tests/pkg001/test_bp07_service_year.py` | Python | BP07 | Pending semantic mapping |
| `tests/pkg001/test_bp08_deployment_event_handler.py` | Python | BP08 | Pending semantic mapping |
| `tests/pkg001/test_bp08_roster_scheduler.py` | Python | BP08 | Pending semantic mapping |
| `tests/pkg001/test_bp09_crime_occurrence_service.py` | Python | BP09 | Pending semantic mapping |
| `tests/pkg001/test_bp09_resource_service.py` | Python | BP09 | Pending semantic mapping |
| `tests/pkg001/test_bp10_field_activity.py` | Python | BP10 | Pending semantic mapping |
| `tests/pkg001/test_bp10_field_activity_handover_handler.py` | Python | BP10 | Pending semantic mapping |
| `tests/pkg001/test_bp10_field_activity_port.py` | Python | BP10 | Pending semantic mapping |
| `tests/pkg001/test_bp10_field_activity_read.py` | Python | BP10 | Pending semantic mapping |
| `tests/pkg001/test_bp11_dispatch_assignment.py` | Python | BP11 | Pending semantic mapping |
| `tests/pkg001/test_bp11_dispatch_board.py` | Python | BP11 | Pending semantic mapping |
| `tests/pkg001/test_bp11_dispatch_creation.py` | Python | BP11 | Pending semantic mapping |
| `tests/pkg001/test_bp11_dispatch_lifecycle.py` | Python | BP11 | Pending semantic mapping |
| `tests/pkg001/test_bp11_dispatcher_console.py` | Python | BP11 | Pending semantic mapping |
| `tests/pkg001/test_bp12_authorised_command_handover.py` | Python | BP12 | Pending semantic mapping |
| `tests/pkg001/test_bp12_authorised_location_history.py` | Python | BP12 | Pending semantic mapping |
| `tests/pkg001/test_bp12_authorised_operational_timeline.py` | Python | BP12 | Pending semantic mapping |
| `tests/pkg001/test_bp12_command_handover_postgres.py` | Python | BP12 | Pending semantic mapping |
| `tests/pkg001/test_bp12_incident_service.py` | Python | BP12 | Pending semantic mapping |
| `tests/pkg001/test_building_access_candidate_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_building_access_connector_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_building_access_connector_topology_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_building_access_route_corridor_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_building_services_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_business_naming_postgres.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_business_operations_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_business_registry_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_chatgpt_tool_handler.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_chief_appointment.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_chief_selection_integration.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_chief_selection_store.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_crime_occurrence.py` | Python | BP09 | Pending semantic mapping |
| `tests/pkg001/test_crime_occurrence_persistence.py` | Python | BP09 | Pending semantic mapping |
| `tests/pkg001/test_crime_scenario_catalogue.py` | Python | BP09 | Pending semantic mapping |
| `tests/pkg001/test_event_engine.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_geography_geometry_audit.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_geography_identity_reconciliation.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_geography_readiness.py` | Python | BP02 | Pending semantic mapping |
| `tests/pkg001/test_global_estate_capacity_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_hidden_truth_firewall.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_naming.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_naming_inventory.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_naming_postgres.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_npc_deployment_progression_scheduler.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_npc_dispatch.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_npc_dispatch_assignment_scheduler.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_npc_dispatch_console.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_npc_workforce.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_officer_application.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_officer_command_composition.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_officer_command_runtime.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_officer_host_adapter.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_officer_tool_handler.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_opening_police_person_seed.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_opening_police_person_seed_postgres.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_opening_resident_dwelling_allocation.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_opening_resident_person_seed.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_opening_resident_person_seed_postgres.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_candidate_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_candidate_importer.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_coverage_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_dossier_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_dossier_geometry_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_parcel_dossier_importer.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_physical_asset_inventory_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_physical_asset_inventory_importer.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_activation.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_application.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_command_runtime.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_command_runtime_postgres.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_commands.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_host_adapter.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_interface.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_player_workspace.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_police_chief_selection.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_population_concurrency.py` | Python | BP03 | Pending semantic mapping |
| `tests/pkg001/test_postgres_deployment_port.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_naming.py` | Python | BP04 | Pending semantic mapping |
| `tests/pkg001/test_postgres_npc_dispatch.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_npc_dispatch_integration.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_officer_application_integration.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_officer_session_verifier.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_runtime_store.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_postgres_security.py` | Python | Cross-cutting | Pending semantic mapping |
| `tests/pkg001/test_property_development_control_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_facilities_operations_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_insurance_claims_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_lifecycle_transactions_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_maintenance_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_rights_boundaries_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_security_access_generator.py` | Python | Cross-cutting | Pending semantic mapping |
| `tests/pkg001/test_property_tenure_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_value_risk_tax_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_property_world_generator.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_recovery.py` | Python | BP39 | Pending semantic mapping |
| `tests/pkg001/test_recruitment.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_redaction.py` | Python | BP42 | Pending semantic mapping |
| `tests/pkg001/test_road_corridor_audit.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_road_reserve_topology.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_runtime_kernel.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_saltwater_physical_world.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_scheduling.py` | Python | BP37 | Pending semantic mapping |
| `tests/pkg001/test_simulation_director.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_sw_db_001_contract.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_temporal.py` | Python | BP37 | Pending semantic mapping |
| `tests/pkg001/test_temporal_postgres.py` | Python | BP37 | Pending semantic mapping |
| `tests/pkg001/test_terrain_obstacle_detail_register.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_terrain_obstacle_evidence_register.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_terrain_obstacle_source_model.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/test_terrain_obstacle_survey_coverage_grid.py` | Python | Unassigned | Pending semantic mapping |
| `tests/pkg001/unit_deployment_acceptance.sql` | SQL | Unassigned | Pending semantic mapping |

## Non-negotiable reconciliation rules

1. Preserve canonical blueprint acceptance IDs and requirement text.
2. Map every executable asset to one or more acceptance IDs, or classify it as fixture, helper, concurrency setup, performance/scale, migration, recovery, security, build support or obsolete candidate with evidence.
3. Mark duplicate candidates only after comparing setup, assertions, boundary conditions, failure modes, side effects and persistence outcomes.
4. Do not delete or merge any file solely because its filename looks similar.
5. A missing test is recorded as a coverage gap, not hidden by mapping an unrelated test.
6. Retain the original asset path in the replacement mapping and record the commit that implements the replacement.
7. Keep production Neon outside this inventory and all tests disposable/local unless separately authorised.

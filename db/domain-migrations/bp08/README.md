# BP08 source proposal archive

This directory contains the recovered historical BP08 SQL source proposals. These files are source artifacts, not an ordered production migration chain. They must not be applied to Neon by copying this directory or by filename order.

## Recovered source set

All 47 BP08 proposals present in the historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91` have been recovered byte-for-byte into this archive:

- `0026_bp08_unit_deployment.sql`
- `0048_bp08_effective_unit_membership.sql`
- `0070_bp08_temporal_post_ownership_readers.sql`
- `0119_bp08_unit_capability_qualification_readiness.sql`
- `0120_bp08_capability_qualification_dispatch_readiness.sql`
- `0122_bp08_bp42_protected_unit_roster_reader.sql`
- `0123_bp08_unit_command_role_reconciliation.sql`
- `0124_bp08_unit_post_staffing_reconciliation.sql`
- `0125_bp08_vacancy_rank_fit_candidates.sql`
- `0126_bp08_vacancy_qualification_candidates.sql`
- `0127_bp08_roster_planning_foundation.sql`
- `0128_bp08_roster_slot_npc_candidate_readiness.sql`
- `0129_bp08_bp33_roster_availability.sql`
- `0130_bp08_bp33_roster_attendance_evidence.sql`
- `0131_bp08_completed_shift_attendance_reconciliation.sql`
- `0133_bp08_bp33_full_shift_work_rest_readiness.sql`
- `0135_bp08_exact_work_rest_policy_binding.sql`
- `0136_bp08_full_shift_leave_coverage.sql`
- `0137_bp08_consolidated_roster_eligibility.sql`
- `0138_bp08_upcoming_shift_candidate_coverage.sql`
- `0139_bp08_controlled_npc_roster_assignment.sql`
- `0140_bp08_roster_assignment_lifecycle.sql`
- `0141_bp08_roster_plan_lifecycle.sql`
- `0142_bp08_assignment_attendance_reconciliation.sql`
- `0151_bp08_director_roster_publication.sql`
- `0153_bp08_roster_coverage_shortfall_reader.sql`
- `0154_bp08_temporary_attachment_ledger.sql`
- `0241_bp08_controlled_unit_deployment_orders.sql`
- `0242_bp08_geographic_attachment_lifecycle.sql`
- `0243_bp08_unit_status_and_dissolution_controls.sql`
- `0244_bp08_unit_profile_integrity.sql`
- `0245_bp08_bp37_attachment_duration_guard.sql`
- `0246_bp08_civilian_post_classification_gate.sql`
- `0247_bp08_position_qualification_policy_gate.sql`
- `0248_bp08_opening_personnel_allocation_ledger.sql`
- `0251_bp08_bp12_handover_accountability.sql`
- `0252_bp08_player_preference_conflict_gate.sql`
- `0253_bp08_emergency_redeployment_controls.sql`
- `0256_bp08_bp12_case_support_handover_integration.sql`
- `0257_bp08_opening_command_delegation.sql`
- `0258_bp08_opening_delegation_command_reader_integration.sql`
- `0259_bp08_opening_delegation_expiry_writer.sql`
- `0263_bp08_assigned_personnel_roster_candidates.sql`
- `0264_bp08_opening_work_rest_baseline.sql`
- `0265_bp08_director_roster_publication_scoped_authorities.sql`
- `0266_bp08_opening_roster_plan_initialiser.sql`
- `0267_bp08_opening_geographic_responsibilities.sql`

## Recovery provenance

The archive is a byte-for-byte recovery of the 47 BP08 proposal files from historical commit `777ad61ff589f2f9b25702c05934d281531dba91`, the parent of the historical commit that removed legacy proposal files. This establishes source recovery, not current-schema compatibility or approval to execute every historical draft. Superseded and overlapping proposals must be identified during reconciliation; in particular, 0242 is documented in its source as the clean replacement for the superseded 0240 draft.

The BP08 implementation reconciliation document records proposal 0245 and the corrected 370/110/20 opening allocation baseline.

## Deployment boundary

Restoring source files does not install schemas, execute migrations, create personnel classifications, allocate live memberships, appoint personnel to posts, or publish live rosters. BP08's original UNIT-001–UNIT-040 acceptance remains disposable-test evidence. Production Neon remains untouched. Before production use, the proposal set must be reconciled into an ordered, checksum-tracked BP08 owner migration chain with dependency, ACL, rollback/recovery and production preflight evidence, and explicit production authorization.


## Dependency reconciliation

See [`BP08-source-collision-and-upstream-interface-matrix-2026-12-22.md`](../../../docs/implementation/BP08-source-collision-and-upstream-interface-matrix-2026-12-22.md) for confirmed same-object proposal collisions, upstream BP32/BP33 SQL gaps, and safe sequencing constraints. This is an audit, not an installable migration chain.

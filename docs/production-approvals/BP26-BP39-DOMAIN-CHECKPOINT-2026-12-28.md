# BP26 production checkpoint — BP39 domain-manifest verification

approval_status: APPROVED
user_authorization: yes — included in the user's instruction to complete BP26 in production Neon, including BP39 checkpoint-domain integration
approval_date: 2026-12-28
approval_scope: capture one idempotent production checkpoint and validate its BP39 domain-record manifest so BP26 custody record types are represented even when both have zero records
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
branch_name: production
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
expected_global_migration_version: 20
expected_bp42_migration_version: 17
expected_bp39_migration_version: 2
expected_checkpoint_count_before: 8
expected_domain_manifest_count_before: 0
expected_bp26_custody_record_count_before: 0
expected_bp26_registered_record_types:
  - custody.episode
  - custody.handover_offer
expected_bp26_record_count_in_checkpoint: 0
checkpoint_environment: production
checkpoint_project: saltwater
checkpoint_branch: production
checkpoint_database: neondb
checkpoint_actor_ref: npc-director:bp26-production-checkpoint
checkpoint_approval_ref: BP26-BP39-DOMAIN-CHECKPOINT-2026-12-28
initial_database_bytes: 158072832
max_database_growth_bytes: 1048576
full_bp39_technical_checkpoint_validation: not_included
production_custody_record_seeding: prohibited
production_facility_or_staff_seeding: prohibited

## Exact write scope

- Create one BP39 checkpoint manifest for the stopped production runtime at its current canonical tick.
- Capture the BP39 domain-record manifest using the registered record-type catalogue.
- Verify BP26 `custody.episode` and `custody.handover_offer` are both present with record count 0 and the empty-content digest.
- Verify the domain-record manifest against the current canonical record store.
- Make the operation idempotent by reusing the checkpoint with the same source, actor and approval references on retries.

## Explicit exclusions

- Do not create detainees, custody episodes, handover offers, or other canonical records.
- Do not alter the runtime state or advance the world clock.
- Do not run full BP39 technical checkpoint validation. The current production business inventory is zero and the independent BP39 business-minimum gate has not been resolved; this operation validates only the domain-record manifest.
- Do not restore or roll back production.

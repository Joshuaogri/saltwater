# BP39 registered record-type checkpoint manifest — production Neon installation

approval_status: APPROVED
user_authorization: yes — included in the user's instruction to complete BP26 in production Neon, including BP39 checkpoint-domain integration
approval_reference: APPROVED:<preflight-plan-sha256>
approval_date: 2026-12-28
approval_scope: apply BP39 domain migration 0002 so registered canonical record types with zero records are included in checkpoint domain manifests; grant BP39 runtime owner read-only access to the canonical record-schema contract catalogue
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
branch_name: production
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
expected_bp39_migration_version: 1
expected_global_migration_version: 20
expected_bp42_migration_version: 17
expected_pending_migration: 0002_bp39_registered_record_type_manifests.sql
initial_database_bytes: 158072832
max_database_growth_bytes: 1048576
max_migration_artifact_bytes: 10000
production_checkpoint_creation_included: false
production_custody_record_seeding: prohibited
production_facility_or_staff_seeding: prohibited

## Exact production change

- Replace BP39 `capture_domain_record_manifest(uuid)` so it includes the union of registered record types and actual canonical-record types.
- A registered type with no current records is captured with count 0 and the empty-content digest.
- Replace `validate_domain_record_manifest(uuid)` so it compares the same registered type set and still detects record-count/content-digest drift.
- Grant `sw_runtime_owner` SELECT only on `sw_core.record_schema_contract`, under `sw_core_owner` authority.
- No canonical records, custody episodes, handover offers, people, property, staff, or checkpoint rows are inserted by this migration.

## Guard requirements

- Exact Neon provider-attested production project, branch, direct endpoint and database.
- Read-only preflight; expected BP39 ledger version 1 and global/BP42 versions 20/17.
- Exact migration plan SHA-256 and database byte count passed to the apply command.
- Migration artifact at or below 10,000 bytes and database growth at or below 1 MiB.
- Postflight must verify BP39 ledger version 2 and the runtime owner's read-only catalogue grant.

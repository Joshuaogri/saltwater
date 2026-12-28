# BP26 custody facility and cell profile — production Neon installation

User authorization: yes
approval_scope: apply global migration 0019 and seed one fictional BP26 custody facility with four cells using existing BP02 geography and Custody Management staffing
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
initial_database_bytes: 157827072
max_database_growth_bytes: 1048576
max_migration_artifact_bytes: 10000
expected_global_migration_version: 18
expected_bp42_migration_version: 17
expected_bp26_facility_count_before: 0
expected_bp26_cell_count_before: 0
expected_production_custody_records_before: 0
production_custody_episode_seeding: prohibited

## Approved baseline
- Facility: SW-CUSTODY-FAC-001 / Saltwater Central Custody Centre.
- Location: existing active canonical BP02 parcel SWP-000F036946B17757.
- Owner and staffing unit: existing SWPS-UNIT-CUSTODY (Custody Management).
- Staffing rule: at least one serving member of the existing Custody Management unit.
- Cells: four cells, two places each, eight places total.
- Accessibility: one accessible cell; three standard cells.
- Separation labels: STANDARD, SEPARATION-A, SEPARATION-B. These are neutral simulation routing labels, not demographic classifications.
- Occupancy: derived from latest BP38 custody episode versions; no custody episodes are seeded by this migration.
- No personnel, unit membership, arrest, custody episode, detainee, or BP25 record is created or modified.

## Validation note
- Disposable PostgreSQL fixture grants schema USAGE on BP02 geography to the BP26 police owner, matching the production privilege boundary.


- Disposable validation also exercises the production-composed NPC Director handover provider and BP38 durable rejected/redirected offer persistence.

## Guardrails
- Apply only migration 0019 after an exact read-only production preflight.
- Require the migration plan SHA-256 and exact database byte baseline to match immediately before apply.
- Verify global migration 19, BP42 migration 17, one facility, four cells, capacity total 8, one accessible cell, and serving Custody Management staffing.
- Verify zero production custody episodes after installation.
- No Render operations and no Vercel builds or deployments.

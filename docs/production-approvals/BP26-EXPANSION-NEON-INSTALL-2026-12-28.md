# BP26 structured lifecycle-control expansion — production approval

User authorization: yes
approval_scope: apply BP42 migration 0017 for BP26 structured custody-control permission only
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
initial_database_bytes: 157810688
expected_global_migration_version: 18
expected_bp42_migration_version: 16
production_record_seeding: prohibited
maximum_database_growth_bytes: 1048576

This approval is for the one BP42 grant migration required by the BP26 expansion.
The guarded workflow must first pass disposable PostgreSQL validation, then
recompute the exact production target and pending migration plan. It must stop
if the database byte baseline, ledger versions, target identity or pending
migration list differs. No global migration, custody record seeding, Render
operation or Vercel operation is authorized by this file.

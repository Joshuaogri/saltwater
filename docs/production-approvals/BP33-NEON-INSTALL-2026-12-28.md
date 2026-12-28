# BP33 production Neon installation approval

User authorization: yes
approval_reference: CHAT-AUTHORIZATION-2026-12-28-BP33-BP40
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
branch_name: production
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
through_version: 16
initial_database_bytes: 158097408
initial_database_mb: 150.773
max_database_growth_bytes: 2097152
migration_artifact_bytes: 44283
max_migration_artifact_bytes: 1048576
bp33_migrations_before: 11
bp33_migrations_after: 16
opening_employment_rows_before: 500
opening_employment_rows_after: 500
production_install_state: installed_and_read_only_verified
production_migration_applied_at: 2026-12-28T16:32:35.693Z
final_database_bytes: 158498816
final_database_mib: 151.156
observed_database_growth_bytes: 401408
read_only_verification_run_id: 52339580463
read_only_verification_result: success

## Approved scope

- Apply only BP33 owner migrations 0012–0016 through the existing scripts/migrate_bp33.py guarded owner runner.
- Register civilian assignment attributes, controlled civilian employment starts, requisitions, candidate evidence, and recurring weekly shifts.
- Preserve the existing 500-person police employment baseline.
- Do not create civilian employment episodes, requisitions, candidate evidence, or weekly shift rows during schema installation.
- Require exact database-byte revalidation and a 2 MiB maximum database-growth ceiling.
- Stop on any target, migration checksum, owner permission, ledger, storage, or baseline mismatch.
- No Render or Vercel operations.

## Production verification note

The Neon owner ledger records migrations 0012–0016 as applied. The read-only production verifier confirmed the checked-in migration checksums, all seven civilian assignment columns, all four civilian HR tables, all six writer functions, 500 unchanged opening employment rows, and zero civilian requisition, candidate-evidence or weekly-shift rows. The guarded install workflow's first attempts stopped on an outdated byte baseline before writing; no duplicate migration was applied.

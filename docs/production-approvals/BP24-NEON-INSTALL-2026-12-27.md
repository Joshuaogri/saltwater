# BP24 production Neon installation approval

User authorization: yes

The user explicitly directed: "dont stop until neon". This authorizes completion and production installation of BP24 Forensic Examination, including the narrowly scoped BP42 permission dependency.

## Exact target

project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
branch_name: production
region: aws-us-east-2
initial_database_bytes: 157761536

## Exact reviewed migration plans

global_migration: 0016_bp24_forensic_examination_record_contract.sql
global_plan_sha256: 4ad859e309ccc49cfaaf93cb4e9e17a0dd8614dfea5d519a9511174de3d88d43
bp24_migration_sha256: 37a71f7d8619437339c46853f33474aab5ba7bc69702b413c3ebc82b8cbca732
bp24_manifest_sha256: e4f7437f82ad03d04f8b0e8ab30f3238f97f6f1bf18d566f2027ea1cf4522da5
bp24_migration_artifact_bytes: 2086

bp42_migration: 0014_bp42_bp24_forensic_player_grants.sql
bp42_plan_sha256: 477a70c55bef38fc81f9da5694bf8e9fc012390ba6aad4b5a2b71275bc35c5d1
bp42_migration_sha256: 72849dd24ae2521175f630c309e2ade7175b5cf631e9f97ba0d956081556c450
bp42_migration_artifact_bytes: 6510
global_artifact_bytes: 2086
bp42_artifact_bytes: 6510

## Installation boundaries

- Apply only global migration 0016 and BP42 owner migration 0014.
- Re-run the BP42 read-only preflight after the global migration and bind its expected database byte count to the exact post-global state.
- Use the existing guarded migration runners and their append-only migration/audit ledgers.
- Do not rewrite or baseline existing migration history.
- Do not seed, reset, delete or alter existing BP23 exhibits or other production records.
- Do not create BP24 production examination records as installation fixtures.
- Verify BP38 ownership, BP39 checkpoint manifest compatibility and BP42 action/source/field permissions.
- Do not grant BP24 access to BP14 hidden truth.
- Do not use Render or deploy to Vercel.

## Pre-install production evidence

Read-only production inspection confirmed global migration version 15, BP42 migration version 13, database size 157,761,536 bytes, no BP24 record contract and no BP24 player grants.

The guarded read-only preflight passed on GitHub Actions run 52171683367. The disposable BP38/BP42 migration and real PostgreSQL persistence suite passed on run 52171815838.

# BP34/BP36 production Neon installation approval

User authorization: yes
preflight_refresh: 2026-12-28
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
branch_name: production
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
through_version: 25
global_plan_sha256: 80fcdbc66cd62fd52b5a63e7677354b2c01a7ac65f748fe499088f3bc2a19f08
initial_database_bytes: 158498816
initial_database_mb: 151.156
final_database_bytes: 158597120
final_database_mib: 151.250
observed_database_growth_bytes: 98304
max_database_growth_bytes: 1048576
migration_artifact_bytes: 4834
max_migration_artifact_bytes: 1048576

## Approved scope

- Apply only global migrations 0024 (BP34 finance record contracts) and 0025 (BP36 social-context record contracts).
- Preserve the existing BP38 canonical record store and BP39 checkpoint/recovery implementation.
- Register exactly three BP34 record types and three BP36 record types.
- Capture and validate exactly one BP39 checkpoint at schema watermark 25, including all six newly registered BP34/BP36 record types with zero records.
- Do not seed finance journals, budgets, commitments, relationships, households or memberships.
- Do not import, materialise, reset or delete any gameplay records.
- Require exact plan-hash and database-byte revalidation immediately before apply.
- Stop if either migration, target, checksum, approval, or growth guard differs from this approval.

## Installation result

- Production workflow run: 52339767866 (success).
- Global migration ledger advanced from v23 to v25; migrations 0024 and 0025 have matching checksums and successful audit rows.
- BP34 registered three restricted finance record types; BP36 registered three restricted social-context record types.
- No finance or social-context records were seeded.
- Actual database growth was 98,304 bytes, below the 1 MiB ceiling.
- BP39 checkpoint: 58e19319-a8a4-4d96-958e-fecf9afee149; schema watermark 25; 23 record-type groups; all six BP34/BP36 groups captured with zero records; validation state validated.
- The checkpoint preserves the opening 9,500 population, player absence, tick zero and event watermark 38,792.

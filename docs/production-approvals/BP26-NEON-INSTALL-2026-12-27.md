# BP26 production Neon installation approval

User authorization: yes
approval_scope: apply BP26 global migration 0018 and BP42 migration 0016 only
project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
branch_name: production
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
initial_database_bytes: 157802496
global_from_version: 17
global_through_version: 18
global_plan_sha256: 1d508b28ab842c1cdab44eea5a1b90011b025201ce9923cc43ce23b53410231c
global_approval_reference: APPROVED:1d508b28ab842c1cdab44eea5a1b90011b025201ce9923cc43ce23b53410231c
global_migration: 0018_bp26_custody_record_contracts.sql
global_migration_sha256: 812371a6122c8ee04ec5e234015eee3b4dfd6aa750c7f4a69f74f9852be98e99
global_migration_bytes: 1441
global_manifest_sha256: 10b114818894bbc6afb221df861f770be85e1d351194890bbfcaa588cf8b81a1
bp42_from_version: 15
bp42_to_version: 16
bp42_plan_sha256: 213e3dab46ad35a825121aa20c19eb05d928736e71e92c1d02722ce7efdd4dfc
bp42_approval_reference: APPROVED:213e3dab46ad35a825121aa20c19eb05d928736e71e92c1d02722ce7efdd4dfc
bp42_migration: 0016_bp42_bp26_custody_player_grants.sql
bp42_migration_sha256: fb5a04229f6f468e6549a8e63e77415e41808c04c63afdfd16f186f190bfdcde
bp42_migration_bytes: 3542
production_record_seeding: prohibited
growth_ceiling_bp42_bytes: 1048576

## Scope and safety

This approval applies only to the two BP26 migration artifacts named above on the exact production target identified above. The guarded migration runners must independently re-check the provider target, source checksums, migration plans, and database-size baselines before applying. The BP42 byte baseline is measured again after global migration 0018. No custody records may be seeded. No Render or Vercel operations are authorized.

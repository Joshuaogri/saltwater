# BP23 production Neon installation approval

User authorization: yes
Authorization date: 2026-12-27
Repository: Joshuaogri/saltwater
Branch: main

## Exact approved scope

- Apply global migration `0015_bp23_evidence_record_contract.sql` only.
- Apply BP42 migration `0013_bp42_bp23_evidence_player_grants.sql` only.
- Capture one post-install BP39 checkpoint and BP38 owner-domain manifest for BP23 acceptance.
- Run read-only postflight for BP22, BP23, BP38, BP39 and BP42.
- No civilian, police, exhibit or other game-world data import/materialisation is authorized by this approval.
- No Vercel or Render operation is authorized.

## Reviewed production target

- project_id: misty-breeze-20463094
- branch_id: br-still-cloud-bdvaw8u4
- branch: production
- database: neondb
- initial_database_bytes: 157745152

## Exact read-only preflight evidence

- global_pending_migration: 0015_bp23_evidence_record_contract.sql
- global_artifact_bytes: 2357
- global_plan_sha256: 214ca68e581c4be975ed743f52fac50dfa0b6c51c2e8581438ba5ecd9de2227b
- bp42_pending_migration: 0013_bp42_bp23_evidence_player_grants.sql
- bp42_artifact_bytes: 6759
- bp42_plan_sha256: 6529449bed2737a5578c1a461fb6ef48c60e141b4f657f50fd9706c272735855

## Guard conditions

The installation workflow must re-run read-only preflight against the provider-attested Neon target, require the exact pending migration names, hashes, artifact sizes and reviewed plan hashes, verify the initial database byte baseline, and pass those exact values to the existing guarded migration runners. Any drift or unexpected pending migration must stop the workflow before the relevant apply. Each migration remains atomic and must pass its owner-ledger and schema postflight.

Workflow execution note: the first guarded attempt stopped before preflight or writes because DATABASE_URL is a libpq connection string rather than a URL; the workflow now passes it unchanged to the existing provider target guard and migration runners. Production was read-only rechecked at global v14, BP42 v12, BP39 v1, BP23 contract absent, 157745152 bytes. User authorization remains limited to the scope above.

Workflow execution note 2: corrected GitHub Actions expression escaping so the repository DATABASE_URL secret is passed unchanged to the provider guard. Both earlier attempts stopped before the first read-only preflight and made no production writes.

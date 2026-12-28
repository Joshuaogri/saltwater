# BP27 production Neon installation approval

**Blueprint:** BP27 — Legal Processes  
User authorization: yes  
**Authorization instruction:** “i completed 27 didn't i so install in neon”  
**Approval date:** 2026-12-28

## Exact production target

project_id: misty-breeze-20463094
branch_id: br-still-cloud-bdvaw8u4
endpoint_id: ep-rough-shadow-bdexbsy3
database: neondb
- branch: production
- region: AWS US East 2 (Ohio)

## Read-only preflight approval

global_plan_sha256: 202c4b02b304873884cb240cb5b45a7c29a2093db357774a54fa7d2d2fd62080
bp42_plan_sha256: 486af731dfb3c6d102d8e9f83eb5f20fea9cb052c643901457144d885fbef6de
initial_database_bytes: 158097408
- max_database_growth_bytes: 1048576
- global_migration_artifact_bytes: 1860
- global_schema_manifest_bytes: 4330
- bp42_migration_artifact_bytes: 4362

## Exact install scope

1. Apply global migration 0023, `bp27_legal_process_record_contract`, registering the restricted BP38 `legal.legal.referral` version-1 contract.
2. Apply BP42 migration 0018, `bp42_bp27_legal_player_grants`, installing player legal workflow and canonical-record permissions.
3. Verify BP27 namespace ownership, immutable migration checksums, exact BP38 contract, 31 BP27 scoped grants, 8 canonical-record grants, and BP39 recovery manifest.
4. Create no legal referrals, charges, disclosure records, court proceedings, or synthetic player/NPC accounts in production.

## Safety boundary

- Apply only to the exact project, production branch, endpoint and database above.
- Re-run both read-only preflights immediately before applying.
- Stop if the migration plan, checksums, initial database size, branch or endpoint differ.
- Stop if total database growth exceeds 1 MiB.
- No Render or Vercel operations.
- No production legal or court records are seeded.


## Installation result — PASS

- Production workflow: [52323798896](https://github.com/Joshuaogri/saltwater/actions/runs/52323798896)
- Global migration: **0023** — `bp27_legal_process_record_contract`, ledger verified.
- BP42 migration: **0018** — `bp42_bp27_legal_player_grants`, ledger verified.
- BP27 restricted canonical record contracts: **1**.
- BP27 scoped player permissions: **31**.
- BP38 canonical-record permissions: **8**.
- BP27 player command permissions: **1**.
- Hidden-truth grants: **0**.
- Production legal-referral records seeded: **0**.
- Database size before and after installation: **158,097,408 bytes**; measured growth **0 bytes**.
- BP39 checkpoint: `d2d52e8f-4834-46ca-8239-a286df1c5c88`; domain-record manifest validation **PASS**; BP27 `legal.legal.referral` group captured at zero records.

The installation is complete. The production BP27 owner store is ready to persist actual in-game referrals and their later decisions, disclosure references and BP28 filings. No synthetic legal matter was created.

# BP05 structural-core Neon restoration — 20 December 2026

## Status

**Repository recovery and disposable validation: passed. Production Neon apply: prepared but not executed.**

BP05's historical SQL was recovered from commit
\`777ad61ff589f2f9b25702c05934d281531dba91\` after the legacy proposal/migration
files were removed from the current branch. The independent BP05 migration stream
is in \`db/domain-migrations/bp05/\`, with runner
\`scripts/migrate_bp05.py\`.

Repository commits:
- \`08d4bf1e1fab1a889c8802db94d6995e144b6722\` — initial BP05 extraction and runner.
- \`22682b6254ca1c5ee04d9da5e6698cedf0ba34cc\` — defer the BP06-dependent command-delegation trigger with its table.
- \`25ed7c3a52c183223bc6a5bb34567bb417327889\` — preserve SELECT-only runtime-state semantics and document lock mode.
- \`4b1d73a1798ddef54ff26b4c36a501dae1a49546\` — grant only the immutable runtime singleton key's column-level UPDATE needed by PostgreSQL row-locking SELECT; explicitly deny BP05 UPDATE on simulation-state fields.
- \`c084e95ce08e091b41a3a26788898ba899fa3032\` — atomic migration batch and storage-growth ceiling.
- \`10e24ac8bd2c7d143c3d1cdd09b40dcf6ba57a7a\` — set the measured 5 MiB ceiling.
- \`b87deecfcbbc1dbcac954d36771d06668e1560d3\` — add guarded production workflow (confirmation defaults false).
- \`3f762aa16636927181b3641c08ddf8b513d19ef4\` — correct GitHub Actions expression interpolation.

## Disposable evidence

[BP05 structural architecture — run #50663160785](https://github.com/Joshuaogri/saltwater/actions/runs/50663160785) completed successfully on PostgreSQL 18.

All ten BP05 migrations applied; checksums and schema fingerprints matched. Acceptance passed for:
- 48 organisational components, 9 substantive ranks and 48 position definitions;
- 524 authorised posts, all vacant;
- 47 initial organisational reporting links and 523 direct line-management links;
- 16 police-function definitions and 16 initial coverage rows;
- temporal hierarchy and functional coverage;
- controlled effective-tick structure changes, rollback and runtime guard;
- append-only reorganisation ownership history;
- function-coverage supersession;
- structure-change writer privilege boundaries;
- repeat application and read-only fingerprint verification.

The disposable migration batch measured **2,949,120 bytes** of database growth. The guarded workflow ceiling is **5,242,880 bytes (5 MiB)**. The SQL source payload itself is **159,264 bytes (0.159264 MB)**.

## Production Neon preflight — read-only

A direct read-only query confirmed:
- database \`neondb\`, PostgreSQL 18.7;
- database size **123,379,712 bytes**;
- \`sw_police\` schema and BP05 ledger absent;
- \`sw_runtime.state\` exists and is owned by \`sw_runtime_owner\`;
- migration connection role \`neondb_owner\` can assume \`sw_runtime_owner\` and create the required trusted extension;
- global migrations 11/11, BP02 3/3, BP03 1/1, BP04 37/37, BP01 1/1;
- BP03 people 9,000 and current residences 9,000;
- \`pgcrypto\` is not yet installed.

No production Neon object or data was changed by this preflight.

## Guarded production workflow

Workflow: \`.github/workflows/bp05-production-restore.yml\`

- Trigger: manual \`workflow_dispatch\` only.
- \`confirm_bp05_production_apply\` defaults to **false**.
- Read-only preflight checks exact database, database-size baseline, owner roles,
  migration ledgers, runtime singleton, and BP03 population/residence counts.
- If explicitly confirmed, the runner applies all ten migrations in one atomic
  transaction, with a 5 MiB database-growth ceiling.
- Postflight verifies all BP05 core counts, migration checksums, role boundaries,
  preserved BP03 counts and database growth.
- A failed migration or storage-limit breach rolls back the BP05 migration batch.

The production workflow has not been dispatched and no BP05 production write has
been performed.

## Scope boundary — not the entire BP05 blueprint

This stream restores the institutional structural core only. It deliberately does
not create personnel or fabricate staffing. It also defers the command-delegation
table because that table references BP06's not-yet-installed
\`sw_police.personnel\` relation.

Other BP05 integrations remain pending their authoritative owners: BP06/BP07
acting command and Chief appointment dependencies; BP30 authority; BP32
qualification policy; BP34 funded-post projection; BP35 event-work integration;
BP37 calendar dependency; and BP42 player renewal permissions. Their acceptance
tests are retained; the historical full-stack workflow is gated until those
removed owner sources are restored. This document does not claim all 49 BP05
criteria have been installed in production.

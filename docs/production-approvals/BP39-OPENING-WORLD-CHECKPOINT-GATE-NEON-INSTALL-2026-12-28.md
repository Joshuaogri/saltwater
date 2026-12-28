# BP39 — opening-world checkpoint validation gate

**Approval status:** APPROVED  
**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`  
**Approval scope:** Apply BP39 owner migration 0003 only. This migration permits a BP39 checkpoint to validate the explicitly defined opening-world state without inventing businesses or production records.

## Exact production target

- Neon project: `misty-breeze-20463094`
- Branch: `production` (`br-still-cloud-bdvaw8u4`)
- Database: `neondb`
- Repository: `Joshuaogri/saltwater`, `main`

## Why this is needed

The game opening baseline is intentionally:

- world tick 0;
- runtime state 0 (not started);
- no player present;
- population counter 9,500;
- zero business rows;
- zero custody episodes, handover offers, court proceedings and sentence-execution records.

The existing BP39 technical checkpoint gate requires 10,000 businesses even when the world has not started. This makes a correct opening-state checkpoint fail. Migration 0003 preserves that 10,000-business minimum for every running or player-present world, but explicitly permits zero businesses only when all opening-state conditions above match the captured checkpoint and live database.

No business rows, detainees, court cases or other game-world records are fabricated to satisfy a technical test.

## Exact operation

- Apply `db/domain-migrations/bp39/0003_bp39_opening_world_business_gate.sql`.
- Advance BP39 owner ledger from 2 to 3 only.
- Preserve global migration 22, BP42 migration 17, and all other owner ledgers.
- No checkpoint capture is included in this migration workflow.
- No production custody, court, sentence, business or population rows are seeded.

## Guardrails

- Read-only preflight must verify exact Neon project/branch/database, BP39 version 2, global version 22 and BP42 version 17.
- Pending migration must be exactly `0003_bp39_opening_world_business_gate.sql`.
- Maximum database growth: **1 MiB**.
- Maximum migration artifact size: **10 KiB**.
- The function remains owned by `sw_runtime_owner`; game-command and read-only roles receive no execution grant.
- No Vercel or Render operation is authorized or required.

This is a fictional game-world recovery policy. It changes only the BP39 checkpoint validation rule for the empty opening state.

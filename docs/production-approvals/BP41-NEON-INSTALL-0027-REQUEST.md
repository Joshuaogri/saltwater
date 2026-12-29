# BP41 migration 0027 — production installation approval request

**Status: COMPLETED — APPROVED PRODUCTION INSTALLATION VERIFIED**

The user explicitly approved installation of global migration 0027 and exactly one BP39 checkpoint at watermark 27, with a maximum total production database growth ceiling of 1,048,576 bytes (1 MiB). Chat authorization reference: `CHAT-AUTHORIZATION-2026-12-29-BP41-NEON-INSTALL-0027-APPROVE-1MIB`. This approval does not authorize any other migration, gameplay records, or external-provider configuration or calls.

## Exact read-only preflight evidence

- Workflow: [BP41 production Neon read-only preflight, run 52516929841](https://github.com/Joshuaogri/saltwater/actions/runs/52516929841)
- Target project: `misty-breeze-20463094`
- Target branch: `br-still-cloud-bdvaw8u4` (`production`)
- Database: `neondb`
- Connection mode: direct
- Database size at preflight: `158638080` bytes
- Global migration ledger: version `26`
- BP42 migration ledger: version `19`
- Pending global migration: `0027_bp41_notification_delivery_receipt_contract.sql` only
- Migration artifact: `2111` bytes
- SQL SHA-256: `313cc1aec1289edc59f6ba3a019c5bc8eea89f596c6403edabca1a9a59b73742`
- Schema manifest SHA-256: `4933e888495a5dac094dd7dfd194439df8a5ca9b3ff1578e76b820fbfc6fa4d2`
- Exact migration plan SHA-256: `85d7eb4310e9aa8556ab753370b7bbc63532d32f60f263e6cd2224f34d767d51`
- Runner plan-bound reference: `APPROVED:85d7eb4310e9aa8556ab753370b7bbc63532d32f60f263e6cd2224f34d767d51`

The runner reference binds to the exact migration plan only. It does **not** establish user approval.

## Existing production state verified read-only

- 25 canonical record contracts; 2 BP41 contracts.
- 0 BP41 canonical records.
- 397 active player grants; 22 player-command grants.
- One validated BP39 checkpoint at schema watermark 26:
  `3b328143-aa24-414f-be6c-309254e78560`.
- That checkpoint contains 25 domain-record groups, including 2 BP41 groups.
- Runtime state is stopped, player absent, world tick 0, population 9,500, businesses 0.
- The `bp41.notification_delivery` contract is absent, as expected before migration 0027.

## Executed exact write scope

1. Apply only global migration 0027, using the exact source and manifest hashes above.
2. Register one restricted BP38 record contract: `bp41.notification_delivery@1`.
3. Register one BP41-owned `notification` reference namespace.
4. Capture and validate exactly one BP39 checkpoint at schema watermark 27, with no runtime/player/world changes.
5. Do not seed canonical BP41 messages, reports, notifications, delivery receipts or other gameplay records.
6. Do not configure, enable, or call any external provider. Keep the application's service authorization disabled.

Actual post-install state, independently verified: global migration 27; BP42 migration 19; 26 canonical contracts; 3 BP41 contracts; 0 BP41 canonical records; exactly one new validated watermark-27 checkpoint with 26 domain groups, including 3 BP41 groups; runtime stopped, player absent, tick 0, population 9,500, businesses 0.

## Approval and completed installation receipt

- **Maximum total database growth:** 1,048,576 bytes (1 MiB), explicitly approved for this operation.
- **Explicit chat authorization reference:** `CHAT-AUTHORIZATION-2026-12-29-BP41-NEON-INSTALL-0027-APPROVE-1MIB`.
- **Production installation:** COMPLETED successfully for migration 0027 and exactly one BP39 checkpoint at watermark 27 only.

The approved baseline is the fresh preflight value `158638080` bytes. Re-run preflight immediately before writing and abort if the target, baseline, SQL checksum, manifest checksum, or plan hash differs. The migration runner must enforce the 1 MiB ceiling inside its transaction before commit; the checkpoint transaction must independently enforce the same total-growth ceiling before commit.

Before any write, rerun the read-only preflight and require the exact same target, database byte baseline, SQL checksum, manifest checksum and plan hash. Abort if any value differs. The installer must enforce the user's newly approved growth ceiling and roll back if exceeded.

## Production installation receipt — 2026-12-29

- Installer workflow: [run 52519636695](https://github.com/Joshuaogri/saltwater/actions/runs/52519636695) — completed successfully.
- Final read-only preflight: [run 52519567526](https://github.com/Joshuaogri/saltwater/actions/runs/52519567526) — passed immediately before the checkpoint write.
- Migration 0027 was already applied successfully during the first guarded execution; the later recovery run verified its exact SQL and manifest checksums and did not replay it.
- New BP39 checkpoint: `e591af2d-09e8-4219-9064-629c6ec5a55a`, schema watermark 27, validated. It contains 26 domain-record groups, 3 owned by BP41.
- Database size before: `158638080` bytes. Database size after: `158662656` bytes. Total growth: `24576` bytes (24 KiB), below the approved `1048576`-byte ceiling.
- Final state: global migration 27; BP42 migration 19; 26 canonical contracts; 3 BP41 contracts; 0 BP41 canonical records; 1 `notification_delivery` contract; 397 active player grants; 22 player-command grants; 14 total BP39 checkpoints, including exactly one validated watermark-27 checkpoint.
- No gameplay records were seeded. No external provider was enabled or called. The application's provider service authorization remains disabled.

The production installation is complete within the approved scope. The approval did not authorize external provider activation or any other migration.

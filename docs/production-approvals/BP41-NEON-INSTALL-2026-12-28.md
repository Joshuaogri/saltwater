# BP41 — explicitly authorised production Neon installation

**Approval status:** APPROVED by the user in this conversation on 28 December 2026.  
**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP41-NEON-INSTALL`  
**Approved operation:** Install the two exact pending BP41 migrations and capture exactly one validated BP39 checkpoint at schema watermark 26.

## Exact target

- Repository: `Joshuaogri/saltwater`, branch `main`
- Neon project: `misty-breeze-20463094`
- Neon branch: `production` (`br-still-cloud-bdvaw8u4`)
- Database: `neondb`
- Connection mode: direct

## Read-only preflight evidence

- GitHub Actions run: [BP41 production read-only preflight #52347638306](https://github.com/Joshuaogri/saltwater/actions/runs/52347638306)
- Initial database size: **158,597,120 bytes**
- Global schema watermark before installation: **25**
- BP42 migration version before installation: **18**
- Global plan SHA-256: `fd6db5423e5b2c0d56ad480834f7c7037c59964a8695e8b839ebd14987d35692`
- BP42 plan SHA-256: `62d5b927407bfce6d64c13256352b0a2bdc24f43c2c1609f13d629ce45b47246`
- Global migration artifact: **3,835 bytes**
- BP42 migration artifact: **8,929 bytes**
- Combined migration artifacts: **12,764 bytes**
- Maximum total database growth, including the checkpoint: **1,048,576 bytes (1 MiB)**

## Exact permitted changes

1. Apply only `db/migrations/0026_bp41_mailbox_record_contract.sql`.
2. Apply only `db/domain-migrations/bp42/0019_bp42_bp41_mailbox_player_grants.sql`.
3. Capture exactly one new BP39 checkpoint in a repeatable-read transaction at schema watermark 26.
4. Validate that checkpoint and its domain-record manifest.

## Expected postflight

- Global migration version: 26.
- BP42 migration version: 19.
- Canonical record contracts: 25 total, including exactly 2 BP41 contracts.
- BP41 canonical records: 0.
- Active BP42 player grants: 397.
- BP42 player command grants: 22.
- New checkpoint: schema watermark 26; runtime state 0; player absent; world tick 0; population counter 9,500; business count 0.
- New checkpoint domain groups: 25 total, including 2 BP41 groups; BP41 record count 0.
- Total database growth from the original 158,597,120-byte baseline: no more than 1,048,576 bytes.

Any mismatch in target, plan hashes, byte baseline, pending migration identity, expected counts, or growth budget blocks the operation. No retry is permitted until the discrepancy is reconciled.

## Explicit exclusions

- Do not seed messages, notifications, reports, player data, NPC data, businesses, properties, residents, custody records, or any other gameplay records.
- Do not apply any other migration or owner overlay.
- Do not create or reset Neon branches.
- No Vercel or Render operation is authorised or required.

The user explicitly approved this one-time production installation after reviewing the exact read-only preflight, both plan hashes, the database byte baseline, and the 1 MiB growth ceiling.
# BP09 fresh-schema recovery and reconciliation — 2026-12-25

## Executive result

The December 6 historical BP09 implementation was real and passed its disposable acceptance. Its source has been recovered verbatim into db/domain-migrations/bp09/historical-source-archive/.

The historical package cannot be replayed unchanged against the current fresh-schema baseline. This is not a reason to discard the successful historical work. It is a compatibility and ownership migration task.

## Recovery evidence

- Historical source commit: 05be3c26d0a2edfd14a63d7fc82123aca48ab023.
- Historical completion commit: 2414c0800bd0bcec2c6fbbd66c5a2b476f60c13e.
- Historical disposable run: 47589673737 — 69 steps passed, 0 failed.
- Historical fast-feedback run: 47589673755 — six jobs passed.
- Recovered archive: 49 historical source files plus its provenance README, retaining exact original Git blob objects.

## Scope reconciliation

| Historical artifact | Current treatment |
|---|---|
| BP09 resource base and proposals 0155–0174, 0179–0184, 0188–0189 | Archived as source references; port into fresh BP09 numbered migrations after owner contracts are resolved. |
| BP10/BP11 vehicle readiness proposals 0185–0187 | Kept in the archive but remain owned by BP10/BP11; do not install as BP09 migrations. |
| BP09 occurrence storage/writer proposals 0099–0100 and occurrence runtime | Historical consolidation carryover, not active BP09 resource scope. BP12 owns incident records; BP13/BP14 own crime classification/occurrence generation. |
| BP38 typed event subject migration 0098 | Cross-owner dependency. BP09 must consume the BP38 contract, not recreate BP38-owned schema under BP09. |

## Fresh-schema conflicts corrected

1. **BP08 relation collision.** BP08 owns sw_police.unit_resource_readiness as an auditable attestation table. The old BP09 runtime expected a computed view with that same name. Fresh BP09 now exposes sw_police.unit_resource_readiness_projection; the runtime service reads this projection and the unit_resource_inventory view.
2. **Fresh namespace.** BP09 remains in sw_police; no second sw_resource schema is created.
3. **No implicit world data.** Migration 0001 creates catalogue, asset, allocation and history structures but seeds no resource rows or gameplay entities.
4. **Owner runner.** scripts/migrate_bp09.py verifies migration identity/checksums, requires the sw_police_owner role and BP05/BP08/BP35 prerequisites, is read-only by default, and currently supports disposable PostgreSQL only.

## Current production interface observations

Read-only inspection of production neondb on 2026-12-25 found:
- no BP09 resource catalogue, asset, allocation or BP09 migration ledger;
- sw_core.simulation_event and sw_core.event_type exist;
- sw_core.simulation_event.subject_ref is absent;
- sw_governance.decision_authorises(text,text,text,text,text,bigint) exists, but sw_police_owner does not have EXECUTE;
- sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) exists and sw_police_owner has EXECUTE;
- sw_runtime.state exists and sw_police_owner can read world_tick.

These observations were the initial recovery preflight. After the user explicitly authorized recreation and installation, the BP30, BP37 and BP42 owner migrations were applied and their owner grants verified. BP38 was not modified because BP09 consumes the existing BP35 event contract without subject_ref.

## Current disposable evidence

- Fresh BP09 schema run 51838571990: successful. It applied migration 0001 to a dedicated disposable PostgreSQL 16 database, passed the schema/readiness/ACL acceptance, and passed the BP09 runtime/static contract tests.
- Fast feedback run 51838572145: successful.
- Historical full-chain replay run 51838221751: initiated against the pinned historical source commit and disposable PostgreSQL only; its final result must be recorded after completion.

## Remaining work and hard gates

The historical writer functions are not safe to copy unchanged into the fresh chain. The old SQL uses BP30 decisions and caller-supplied actor_ref values, but does not implement the current BP42 authenticated session/principal binding. It also expects BP38's typed non-person event subject and BP30 grants that the production sw_police_owner role does not currently have.

Before adding fresh writer migrations:
1. reconcile BP38 subject_ref and its owner grant;
2. obtain the BP30-owned EXECUTE grant and approve each action/scope requirement;
3. define the trusted BP42 officer/NPC-service actor binding and fail-closed writer boundary;
4. define BP37 stable tick snapshot and transaction semantics;
5. add per-writer idempotency, immutable event and rollback acceptance;
6. run the complete BP09 fresh-schema suite in disposable PostgreSQL.

At the time this recovery note was first drafted, no production writes had been performed. The later authorized production installation is recorded in the final section below. No production population/resource seed, Vercel operation or Render operation was performed.

## Final fresh-schema and Neon installation result — 2026-12-25

The historical source was reconciled into the current fresh-schema architecture and the complete BP09-owned lifecycle chain was recreated as 24 contiguous migrations (0001–0024). The historical archive remains provenance-only; no old proposal SQL was replayed as the new production chain.

### Acceptance evidence

- BP09 fresh-schema disposable validation run 51852245939 completed successfully.
- Saltwater fast-feedback run 51852245886 completed successfully; all 43 jobs passed, including the BP09 resource job.
- Historical full replay run 51838221751 passed against its pinned historical source commit and disposable PostgreSQL.
- The fresh-schema acceptance applies the BP30/BP37/BP42 owner contracts and all BP09 migrations to disposable PostgreSQL, then checks the lifecycle, ownership and ACL contracts.

### Authorized production installation

Following the user's explicit instruction to recreate and upload the completed package to Neon, the following owner migrations were installed first and recorded in their existing ledgers:
- BP30 0005 bp30_bp09_resource_decision_authority_grant — ledger 5.
- BP37 0021 bp37_bp09_committed_tick_lock — ledger 21.
- BP42 0009 bp42_bp09_verified_resource_writer_context — ledger 9.

The 24 BP09 migrations were then applied in order to Neon production:
- Project: misty-breeze-20463094.
- Branch: br-still-cloud-bdvaw8u4 (production).
- Database: neondb.
- BP09 ledger: versions 1–24, no gaps, no checksum mismatches.
- Source checksums: all 24 ledger SHA-256 values match the exact current main migration files.
- Object verification: all 78 expected BP09 tables/views and 62 writer functions exist.
- Access verification: all 29 relation/ACL checks extracted from the BP09 migration runner passed.
- Ownership: sw_police.resource_asset is owned by sw_police_owner.
- BP08 boundary: sw_police.unit_resource_readiness remains a table; BP09's unit_resource_readiness_projection is a separate view.
- Seed boundary: zero resource assets, models, allocations or stock items were seeded.

The production database grew from 143,384,576 bytes to 148,348,928 bytes, an increase of 4,964,352 bytes (4.964 MB / 4.734 MiB). This is below the 10 MiB installation ceiling. The three upstream owner migrations and 24 BP09 migrations total 425,160 source bytes (0.425 MB / 0.405 MiB).

### Remaining runtime boundary

BP09's schema and controlled writer layer are now installed and verified in Neon. The writers still require an active BP42 verified officer session, an applicable permission grant and an effective BP30 decision. No permissions, decisions or gameplay resource inventory were seeded by this schema installation. End-to-end game-command integration and initial gameplay resource provisioning therefore remain distinct follow-up acceptance tasks.

**Final result:** fresh-schema migrations 0001–0024 installed; disposable acceptance PASS; production ledger/checksum/object/ACL verification PASS; no BP38 schema change required; no resource data seeded.
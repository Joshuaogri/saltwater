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

These are interface observations, not approval to modify BP30/BP38/BP42 or production.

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

No production writes, migrations, imports, seeds, Vercel operations or Render operations were performed during this recovery.

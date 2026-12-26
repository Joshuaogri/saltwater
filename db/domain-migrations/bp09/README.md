# BP09 — Police Resources

## Scope and ownership

BP09 owns the Police Service resource catalogue and operational lifecycle: models, assets, allocations, custody, reservations, inspections, maintenance, calibration, fleet condition, stock, facilities used by police, recalls, digital entitlements, loans, diversion, exceptions, disposal, resource readiness and reporting.

BP09 does not own:
- crime classification or crime-occurrence generation (BP13/BP14);
- canonical incident records or incident command (BP12);
- public roads/geography or property/facility identity (BP02/BP04);
- personnel identity/service, unit membership or qualifications (BP03/BP06/BP08/BP32);
- governance authority (BP30), simulation time (BP37), persistence/recovery (BP38/BP39), or security/permissions (BP42).

Historical occurrence-storage files and the old occurrence runtime adapter remain in the archive because the earlier consolidated package grouped them with BP09. They are not part of the active BP09 Police Resources migration chain and must not be installed by BP09.

## Historical implementation recovery

The historical completed package is preserved verbatim under historical-source-archive/. Its source commit is 05be3c26d0a2edfd14a63d7fc82123aca48ab023; its completion record is 2414c0800bd0bcec2c6fbbd66c5a2b476f60c13e.

- Historical disposable run 47589673737: 69 steps passed, 0 failed.
- Historical fast-feedback run 47589673755: six jobs passed.
- The exact historical SQL, acceptance sources, runtime adapters and reconciliation note are retained for provenance and semantic recovery.

The historical SQL is not directly replayed against the current fresh-schema baseline. Historical proposal numbers are not current migration versions.

## Current fresh-schema chain

### 0001 — resource catalogue and readiness foundation

Migration 0001_bp09_resource_catalogue_and_readiness.sql creates:
- extensible resource category and model catalogue;
- unit resource requirements;
- serialized asset register and immutable asset-event history;
- unit resource allocations and immutable allocation-event history;
- unit_resource_inventory and unit_resource_readiness_projection views.

It creates no category/model/asset/allocation records and no people, property or facility data.

**BP08 ownership boundary:** BP08 owns sw_police.unit_resource_readiness as a controlled unit-level attestation table. BP09 does not replace or repurpose that table. BP09 computes inventory readiness in sw_police.unit_resource_readiness_projection.

### 0002 — authorized lifecycle writer foundation

Migration 0002_authorized_resource_lifecycle_writers.sql adds controlled entry points for category/model registration, unit requirements, asset registration and state changes, allocation and release. Each public mutation requires:
- a live BP42 verified officer session bound to the expected principal and active person;
- an effective BP42 permission grant for bp09.resources.manage;
- an exact BP30 decision for the action scope;
- a BP37 transaction lock confirming the expected committed world tick;
- a BP35 simulation event with source, actor, attributes and idempotency key.

Direct game-role DML remains revoked. Asset and allocation state updates are protected by owner-controlled writer guards. The contiguous fresh-schema chain now extends through migration 0027 and implements custody, movement, inspection/defects, repair/work orders, calibration, vehicle fleet operations, stock/receipts/requests/stocktake, reservations, recalls, loans/escalation, diversion, facilities, digital entitlements, exceptions, sanitisation and substitute approval. No BP09 resource assets, models, allocations, stock items, permissions or governance decisions are seeded by these migrations.

**BP38 boundary decision:** current BP35 simulation_event provides subject_kind, source_ref, attributes and a unique idempotency key. BP09 can identify text asset IDs through subject_kind='police_resource', source_ref and event attributes without requiring BP38's absent subject_ref column. No BP38-owned schema change is required for this BP09 contract; this avoids a redundant event-schema migration.

### Runner and disposable verification

scripts/migrate_bp09.py is checksum-verified and read-only by default. Disposable apply requires the explicit disposable guard and approval reference. Neon production apply is restricted to the provider-attested Saltwater production project/branch/direct endpoint, the exact neondb database, an approval reference and a database-growth ceiling; the target guard fails closed on any mismatch.

The isolated disposable workflow is .github/workflows/bp09-fresh-schema-disposable.yml. The full fresh-schema acceptance covers the BP08 attestation boundary, inventory/readiness calculations, asset lifecycle and custody, inspections/defects/repairs/calibration, vehicle operations, stock/receipts/requests/stocktake, recalls, reservations, external loans/escalation, diversion, substitute approval, append-only event history, authorization and least-privilege access.

- Expanded BP09 disposable acceptance run **51852245939**: success.
- Saltwater fast-feedback run **51852245886**: success, all 43 jobs passed.
- Pinned historical full-chain replay run **51838221751**: success.
- The BP09 source-contract/runtime test group passed in fast feedback.

## Production owner dependencies and Neon installation

The BP09 fresh writer contract uses the existing BP35 event fields (subject_kind, source_ref, attributes and idempotency key); BP38's subject_ref column remains absent and is not required. The following owner migrations were installed before BP09, without changing their ownership boundaries:
- BP30 0005 — grants sw_police_owner EXECUTE on the existing BP30 decision-authority reader.
- BP37 0021 — supplies the committed-world-tick row lock.
- BP42 0009 — supplies verified officer-session context and permission-reader execution for sw_police_owner.

On 2026-12-25, the Neon production BP09 ledger was installed through version 26 in project misty-breeze-20463094, branch br-still-cloud-bdvaw8u4 (production), database neondb. Read-only verification on 2026-12-26 confirmed 26 contiguous ledger rows (versions 1–26). The new migration 0027 described below is not yet installed in production. Production already has SELECT on resource_asset_reservation for sw_game_command and sw_game_readonly, with no game-command INSERT/UPDATE privilege. Post-install read-only verification confirmed:
- BP09 ledger versions 1–25, contiguous, with all 25 SHA-256 checksums matching the current main source;
- BP30 ledger through version 5, BP37 through 21, and BP42 through 9;
- all 82 expected BP09 tables/views and all 62 expected BP09 writer functions exist;
- all 29 migration-runner relation/ACL checks pass, including append-only and least-privilege boundaries;
- BP08 sw_police.unit_resource_readiness remains a table; BP09 unit_resource_readiness_projection is a separate view;
- resource_asset is owned by sw_police_owner;
- no resource assets, models, allocations or stock items were seeded.

The database grew from 143,384,576 bytes to 148,348,928 bytes: 4,964,352 bytes (4.964 MB / 4.734 MiB), below the 10 MiB installation ceiling. The three upstream owner migrations and the BP09 migrations total 425,160 source bytes (0.425 MB / 0.405 MiB).

**Operational boundary:** the database schema and controlled writer layer are installed and verified. The writers remain fail-closed: gameplay actions require an active BP42 verified officer session, the relevant permission grant and an effective BP30 decision. This installation did not seed those policy records or any gameplay resource inventory. End-to-end game-command integration and live gameplay resource provisioning remain separate acceptance work.

**Status:** historical implementation COMPLETE and replay-validated; fresh-schema lifecycle migrations 0001–0024 IMPLEMENTED; disposable acceptance PASS; Neon schema/ledger/ACL verification PASS; runtime command integration and policy provisioning NOT YET VERIFIED.


### BP11 communications consumer configuration — migration 0025

Migration 0025 adds BP09-owned console, channel, recipient and fallback-console registries. It creates configuration structure only; no console, channel, recipient, entitlement or asset records are seeded. `sw_comms_owner` receives SELECT-only access for BP11 readiness checks. The BP09 runner verifies the four table owners, the communications consumer grants and the absence of direct game-role DML.


## 0026 BP08 deployment vehicle reservation guard

Migration 0026 adds a BP09-owned trigger at the BP08 deployment-resource reservation boundary. It requires the canonical `sw_police.resource_vehicle_readiness.vehicle_resource_ready` projection to be true before a vehicle asset can be attached to a deployment. BP08 owns the deployment reservation; BP09 remains authoritative for vehicle serviceability and readiness. No vehicle, deployment, or allocation records are seeded. Apply only after BP08 migration 0017.


## 0027 BP16 read-only asset reservation verification

Migration 0027 grants the game-command and game-readonly roles SELECT-only access to the BP09-owned `resource_asset_reservation` ledger and explicitly revokes runtime DML. Because PostgreSQL row-locking SELECT requires UPDATE privilege, BP09 exposes `bp09_read_asset_reservations(text[])` as a SECURITY DEFINER read boundary. The function takes the reservation row locks as the BP09 owner and returns only reservation identity, asset, unit, beneficiary, state and tick-window fields. Only `sw_game_command` may execute it; `sw_game_readonly` cannot. BP16 uses this function to verify the exact asset, unit, assigned personnel, reservation state, purpose binding and active tick window before an NPC task starts or completes. All reservation creation and completion remain exclusively behind the BP09 SECURITY DEFINER writers `bp09_reserve_asset` and `bp09_complete_asset_reservation`.

The disposable BP09 workflow now includes a cross-blueprint BP16 lifecycle test: it creates a BP09 asset, assigns it through BP16, starts the investigation task against the persisted reservation, completes it through BP09, and proves a failed BP16 snapshot save rolls back the BP09 completion in the same transaction.

**Production status:** migration 0027 is source-defined but not yet recorded in the production BP09 ledger. The required read-only ACLs already exist in production and were verified; no production migration was applied as part of this BP16 implementation work.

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

Direct game-role DML remains revoked. Asset and allocation state updates are protected by an owner-controlled writer guard. The BP09 writer package is still incomplete: custody, movement, inspection/defect/maintenance/calibration, vehicle fleet, stock/receipts, reservations, recall, loan/diversion, entitlement and disposal families still need to be ported with behavioural acceptance. No permissions, governance decisions, catalogue records or assets are seeded by the migration.

**BP38 boundary decision:** current BP35 simulation_event provides subject_kind, source_ref, attributes and a unique idempotency key. BP09 can identify text asset IDs through subject_kind='police_resource', source_ref and event attributes without requiring BP38's absent subject_ref column. No BP38-owned schema change is required for this BP09 contract; this avoids a redundant event-schema migration.

### Runner and disposable verification

scripts/migrate_bp09.py is checksum-verified and read-only by default. Its current apply capability remains explicitly limited to disposable PostgreSQL databases; production installation will be a separately controlled Neon migration after full acceptance and a measured growth report.

The isolated disposable workflow is .github/workflows/bp09-fresh-schema-disposable.yml. It verifies:
- BP08 attestation table preservation;
- resource inventory and readiness calculations;
- readiness degradation when an allocated asset becomes unserviceable;
- least-privilege projection access;
- absence of gameplay data seeding.

Earlier foundation acceptance passed in run 51839540175 and fast feedback passed in run 51839540124. The pinned historical full-chain replay passed in run 51838221751. The expanded 0002 lifecycle chain is undergoing a new disposable acceptance run; earlier attempts exposed and are correcting fixture/verification issues. Do not treat the older foundation pass as proof that 0002 is accepted.

## Current production and integration blockers

Read-only production inspection on 2026-12-25 found no BP09 resource tables or BP09 migration ledger. No production migration or resource seed has been performed. New owner-contract migrations are present in source on main, but have not yet been installed in Neon:
- BP30 0005 grants sw_police_owner execution on the existing decision-authority reader.
- BP37 0021 provides a committed-world-tick row lock.
- BP42 0009 provides verified officer-session context and permission-reader execution for sw_police_owner.

The BP38 subject_ref field remains absent in production, but BP09's current event contract uses the existing BP35 subject_kind/source_ref/attributes/idempotency fields. No BP38 change is required for the current resource lifecycle writer design. Before production installation, confirm the BP30/BP42 policy grants and approvals for bp09.resources.manage and the resource_catalogue, resource_asset, resource_allocation and unit_resource_requirement scopes. These are policy records and are intentionally not seeded by schema migrations.

## Remaining fresh-schema implementation

Continue porting the historical resource behaviour into contiguous numbered BP09 migrations, with separate behavioural acceptance for:
- asset movement, issue, return and custody;
- inspection, defects, repair, calibration and return-to-service;
- vehicle operations and BP10/BP11 readiness interfaces;
- stock movement, staged receipts, stock requests, substitutes and stocktake;
- facility use, exceptions, loss, recovery, write-off, disposal and sanitisation;
- recalls, model policy, reservations, external loans, diversion and digital entitlements.

The historical 49-function list is a source-derived traceability inventory, not proof that those writers exist in the current fresh-schema chain.

**Status:** historical implementation COMPLETE and replay-validated; current fresh-schema foundation IMPLEMENTED; initial authorized writer foundation IMPLEMENTED IN SOURCE; expanded disposable acceptance PENDING; remaining lifecycle families INCOMPLETE; Neon production installation NOT PERFORMED.

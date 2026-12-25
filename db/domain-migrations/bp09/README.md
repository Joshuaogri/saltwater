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

### Runner and disposable verification

scripts/migrate_bp09.py is checksum-verified and read-only by default. Its current apply capability is limited to explicitly guarded disposable PostgreSQL databases; there is no production-apply option.

The isolated disposable workflow is .github/workflows/bp09-fresh-schema-disposable.yml. It verifies:
- BP08 attestation table preservation;
- resource inventory and readiness calculations;
- readiness degradation when an allocated asset becomes unserviceable;
- least-privilege projection access;
- absence of gameplay data seeding.

Latest fresh-schema acceptance passed: https://github.com/Joshuaogri/saltwater/actions/runs/51839540175 (all 13 job steps successful, including immutable UPDATE/DELETE/TRUNCATE rejection). Fast feedback passed: https://github.com/Joshuaogri/saltwater/actions/runs/51839540124; the fast-police-resources job succeeded. The pinned historical full-chain replay also passed: https://github.com/Joshuaogri/saltwater/actions/runs/51838221751 (70 steps succeeded, zero failed; one unrelated BP04 acceptance step was skipped).

## Current production and integration blockers

Read-only production inspection on 2026-12-25 found no BP09 resource tables or BP09 migration ledger. No production migration or resource seed has been performed.

The fresh writer chain must not be installed until these owner interfaces are reconciled:
1. BP38 typed non-person event subjects: sw_core.simulation_event.subject_ref is absent in current production.
2. BP30 authority: sw_governance.decision_authorises(text,text,text,text,text,bigint) exists, but sw_police_owner currently lacks EXECUTE permission.
3. BP42: the permission reader exists and is callable by sw_police_owner, but the trusted session/principal-to-domain-actor binding for resource mutations is not yet implemented.
4. BP37: the runtime state and current tick are readable; the approved stable tick/transaction locking contract for writers still needs to be established.
5. BP30/BP42: approve the exact per-writer action IDs, purposes and resource scopes before creating grants.

The historical writer SQL uses BP30 authority and caller-supplied actor references but does not implement the current BP42 principal/session binding. It is therefore reference material, not a safe fresh-schema writer chain to replay unchanged.

## Remaining fresh-schema implementation

After the owner-interface gates are reconciled, port the historical resource behaviour into contiguous numbered BP09 migrations, with separate behavioural acceptance for:
- asset movement, issue, return and custody;
- inspection, defects, repair, calibration and return-to-service;
- vehicle operations and BP10/BP11 readiness interfaces;
- stock movement, staged receipts, stock requests, substitutes and stocktake;
- facility use, exceptions, loss, recovery, write-off, disposal and sanitisation;
- recalls, model policy, reservations, external loans, diversion and digital entitlements.

The historical 49-function list is a source-derived traceability inventory, not proof that those writers exist in the current fresh-schema chain.

**Status:** historical implementation COMPLETE and disposable-validated; current fresh-schema foundation IMPLEMENTED and disposable-validated; full fresh-schema lifecycle implementation INCOMPLETE; production installation NOT PERFORMED.

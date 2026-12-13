# BP02 Runtime Identity Bridge Reconciliation — 2026-12-12

**Repository:** `Joshuaogri/saltwater`, `main` only  
**Scope:** Read-only Neon inspection and source-level correction of the existing migration 0056.  
**Status:** Canonical identity collision corrected in source; production bridge remains blocked and unapplied.

## 1. Live BP02 source inventory

The accepted Neon release remains `SW-BP02-OPERATIONAL-GEOGRAPHY-V1`, with gameplay acceptance and production seed approval true. The accepted package SHA-256 remains `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`.

| BP02 source table | Rows |
|---|---:|
| Districts | 8 |
| Neighbourhoods | 24 |
| Parcels | 420 |
| Roads | 42 |
| Road nodes | 367 |
| Road segments | 685 |
| Addresses | 420 |
| Access points | 2,948 |
| **Rows in the existing 0056 bridge scope** | **4,914** |

Live parent-reference checks returned zero unresolved references for neighbourhood-to-district, parcel-to-neighbourhood, segment-to-road, segment-to-node (both ends), and address-to-parcel.

## 2. Canonical identity collision found and corrected

The existing `saltwater-geography-v1-identity-map.json` contains 100 stable source identities. Seventy-four are the same district, neighbourhood and road identities already present in the operational BP02 tables:

- 8 districts;
- 24 neighbourhoods;
- 42 roads.

All 74 source IDs, entity codes, entity kinds, display names and parent entity codes match exactly. The established kinds are district = 3, neighbourhood = 4 and road = 7. The map deliberately leaves database-generated `spatial_id` values null; it defines portable identity, not database-specific sequence values.

The previous migration 0056 source instead generated namespaced entity codes for those 74 rows and assigned neighbourhood kind 5. That would have created duplicate spatial identities for already-canonical geography and contradicted the established neighbourhood kind.

The source correction now:

1. Uses the existing stable source ID as `entity_code` for districts, neighbourhoods and roads.
2. Uses the established entity kinds 3, 4 and 7 respectively.
3. Uses the existing `SW-GEO-V1:<type>:<source_id>` provenance references for those shared identities.
4. Retains namespaced codes for the other BP02 bridge types, whose identities are not in the 100-entry shared map.
5. Makes version insertion conflict-safe and explicitly rejects a pre-existing version whose name, parent, active state, effective tick or source provenance differs.

This preserves one canonical identity per shared district, neighbourhood or road. It does not alter BP02 source rows or its independent migration ledger.

## 3. Repository changes

- Updated `db/migrations/0056_bp02_runtime_geography_and_person_name_provenance.sql`.
- Added two regression checks to `tests/pkg001/test_bp02_domain_migration.py`:
  - all 74 shared identities must retain their canonical source IDs and entity kinds;
  - existing version rows may be reused only when their canonical attributes match.
- In-memory source/identity contract check: **PASS**.
- Added the `tests.pkg001.test_bp02_domain_migration` group to `.github/workflows/saltwater-fast-feedback.yml` so the new regression checks run in fast feedback.
- The push-triggered fast-feedback run `48964791725` was cancelled before job evidence was returned; the regression tests have **not yet been executed by CI**. No passing CI result is claimed.
- Current migration source size: **21,403 bytes / 0.021403 MB**. This is source-file size, not projected database growth.

## 4. Production activation remains blocked

Read-only inspection of the live runtime branch found:

- `sw_geo.entity` contains only the two approved root identities (`saltwater-state`, `saltwater-city`); `sw_geo.version` contains their two root versions.
- `sw_runtime.bp02_identity_map` does not exist.
- The `sw_names` schema required by migration 0056 does not exist.
- Runtime state is 2 (running), world tick 0. Migration 0056 requires a stopped runtime singleton at tick zero.
- The prerequisite migration chain 0048–0055 is not installed as a complete, compatible foundation. Earlier read-only preflights found populated people records, absent BP04 property prerequisites, and other migration-order conflicts.

Therefore migration 0056 must not be applied as-is, and migrations 0048–0055 must not be replayed unchanged. A separate compatibility plan is required for the already-populated live foundation before any bridge activation. The current BP02 operational geography and its 37/37 acceptance status are preserved.

## 5. Change and data boundary

No production Neon writes, migrations, imports, permissions changes, or data deletions were made. No production upload occurred (**0 MB**). Actual database growth for a future identity bridge remains unmeasured and must be measured on a disposable PostgreSQL 18 environment before any production approval request.

**Next safe step:** design the smallest additive compatibility path for the existing populated foundation, reusing the corrected 0056 identity mapping and validating it in disposable PostgreSQL. Do not replay the blocked migration chain or create a second geography/identity system.


## Subsequent runtime-branch update — 2026-12-12

The baseline observations above were recorded before the selective player-travel integration. The runtime branch now has the SW-UNS registry and BP03 person-residence, individual-simulation, routine and movement foundations applied through migrations 0048, 0049, 0050, 0052, 0053 and 0057. These changes are recorded in [BP02–BP03 Player Road Travel Runtime Integration](BP02-BP03-player-road-travel-runtime-integration-2026-12-12.md). Migration 0051 remains deferred pending BP04 property/unit relations.

This selective integration does **not** apply migration 0056 and does not establish that the BP02 operational source tables and `sw_geo.entity/version` are fully reconciled through the identity map. The BP02-to-runtime identity bridge remains a separate outstanding task. The default `saltwater` branch remains untouched by the runtime-branch migrations.


## Independent runtime identity bridge validation — 2026-12-13

The separate BP02 domain-migration path in `db/domain-migrations/bp02/0003_runtime_identity_bridge.sql` has now been validated against the accepted operational geography and the exact existing global foundation migrations in disposable PostgreSQL 18.7. This is not migration 0056 and does not remove the separate compatibility constraints documented above for 0056.

- GitHub Actions run [49108189242](https://github.com/Joshuaogri/saltwater/actions/runs/49108189242), commit `ea9ecc1000e1cd0d5c9d039e72af44a36ce9699c`: **PASS**.
- Disposable sequence: BP02 domain migrations through version 2 and accepted geography/archive import; then global migrations `0001_foundation.sql`, `0040_game_execution_roles.sql`, `0041_runtime_population_foundation.sql`; then BP02 domain migration `0003_runtime_identity_bridge.sql`.
- Identity map: **4,914 rows**; resolver check passed; 100 sampled geography resolutions returned 100 resolved and zero unresolved.
- Measured disposable database growth: exact global foundation `0041` step **0.950 MB**; BP02 runtime identity bridge **2.916 MB**. BP02 schema through version 2 measured **0.598 MB**. These are disposable PostgreSQL measurements, not a production Neon import estimate.
- Reapplying the BP02 migration and accepted geography/archive import produced **0 bytes** additional database growth.
- The runtime Neon branch already has the independent `sw_runtime.bp02_identity_map` and resolver, with 4,914 rows and a successful district lookup, verified by read-only inspection.
- The production/default Neon branch still lacks the `sw_runtime` bridge schema and resolver. No production migration, import, permission change or other write was performed (**0 MB uploaded to production**).

**Current boundary:** the independent bridge implementation and migration sequence are verified in disposable PostgreSQL, and the runtime Neon branch is bridged. The production/default branch is not bridged. BP02 must not be described as fully integrated across both Neon branches. Any production operation remains separately gated by explicit user approval after a measured MB estimate for the exact proposed production change.

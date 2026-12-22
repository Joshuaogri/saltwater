# Saltwater production Neon inventory — read-only

**Inspection date:** 2026-12-01  
**Project:** `misty-breeze-20463094`  
**Database:** `neondb`  
**Default branch:** `production` (`br-still-cloud-bdvaw8u4`)  
**Method:** Read-only Neon branch metadata and PostgreSQL catalog/count queries.  
**Write status:** No writes, migrations, seeds, imports, branch creation or permission changes were performed.

## 1. Branch inventory

| Branch | Branch ID | Default | State | Logical size reported by Neon |
|---|---|---:|---|---:|
| production | `br-still-cloud-bdvaw8u4` | Yes | ready | 41,115,648 bytes |
| BP02 pre-release recovery 2026-11-27 | `br-gentle-moon-bdtc0y32` | No | ready | 34,127,872 bytes |

The production branch remains the default. The recovery branch is preserved and was not changed.

## 2. Database and schema inventory

- Database size: **16,752,640 bytes** (reported as 16 MB by PostgreSQL).
- Total user-table relation size: **7,012,352 bytes** (6,848 kB).
- Base tables: **21**.
- Non-system schemas: `public`, `sw_core`, `sw_geo`, `sw_ops`.
- Base-table distribution: `public` 0, `sw_core` 3, `sw_geo` 16, `sw_ops` 2.

This is the live production inventory, not a claim that all repository source data has been imported.

## 3. Exact table row counts

### `sw_core` — simulation foundation

| Table | Rows |
|---|---:|
| event_type | 0 |
| simulation_event | 0 |
| world_config | 1 |

### `sw_geo` — BP02 operational geography

| Table | Rows |
|---|---:|
| bp02_access_point | 2,948 |
| bp02_address | 420 |
| bp02_bridge_connector | 4 |
| bp02_district | 8 |
| bp02_feature | 54 |
| bp02_neighbourhood | 24 |
| bp02_node | 367 |
| bp02_parcel | 420 |
| bp02_release | 1 |
| bp02_road | 42 |
| bp02_route | 5 |
| bp02_route_node | 116 |
| bp02_route_segment | 111 |
| bp02_schema_migration | 2 |
| bp02_segment | 685 |
| source_archive | 1 |

### `sw_ops` — operational migration/storage ledger

| Table | Rows |
|---|---:|
| schema_migration | 2 |
| storage_operation | 2 |

## 4. Applied migration inventory

| Schema | Version | Migration | Applied at (UTC) |
|---|---:|---|---|
| sw_geo | 1 | 0001_source_archive | 2026-11-27 00:39:33.482 |
| sw_geo | 2 | 0002_operational_geography | 2026-11-27 14:22:07.457 |
| sw_ops | 1 | foundation | 2026-11-22 17:11:30.667 |
| sw_ops | 2 | migration_integrity | 2026-11-24 17:05:26.209 |

No BP03 population, BP04 relational property/business, police personnel, career, unit, dispatch, crime, investigation, evidence, custody, court or corrections domain schemas were present in this live production table inventory at inspection time. This does not negate source files, generated datasets or disposable PostgreSQL acceptance; it records only the live production database state.

## 5. Storage-operation ledger

Two historical operations are recorded in `sw_ops.storage_operation`:

| Operation | Kind | Status | Database bytes before | Database bytes after | Net bytes |
|---:|---|---|---:|---:|---:|
| 1 | migration | succeeded | 7,790,592 | 8,134,656 | 344,064 |
| 2 | other | succeeded | 9,281,536 | 9,666,560 | 385,024 |

These are historical measurements stored by the database, not new writes made during this inspection.

## 6. Implications for BP01–BP44

1. The blueprint restoration is a GitHub specification, README, register, dashboard and website-navigation change. It has not changed Neon.
2. Production currently contains the simulation foundation and BP02 operational geography. It does not contain the full 44-division domain implementation.
3. Repository and disposable-test evidence for BP03/BP04/BP06–BP44 must not be represented as production database activation.
4. The original BP01–BP44 scope is active regardless of how much of it has been deployed to Neon.
5. Any future Neon migration, seed, import, branch operation or data write requires explicit user approval, a measured pre-change baseline and a post-change storage reconciliation.

**Result:** read-only inventory completed; production Neon unchanged.

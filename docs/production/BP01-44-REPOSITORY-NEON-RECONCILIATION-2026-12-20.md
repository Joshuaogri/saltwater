# BP01–BP44 repository-to-production-Neon reconciliation — 2026-12-20 update

**Audit date:** 2026-12-20  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Audited HEAD:** `e2d2f7022f90953749ca41fdd05b732d56816fb4`  
**Neon project:** `misty-breeze-20463094`  
**Production branch:** `br-still-cloud-bdvaw8u4`  
**Database:** `neondb`  
**Method:** GitHub tree and ownership-document inspection plus read-only PostgreSQL catalogue, relation-owner, migration-ledger and identity-contract queries.

## 1. Executive result

The 2026-12-19 reconciliation is superseded for live-state claims about BP03 and BP04. Since that audit:

- BP03 production materialisation is present: 9,000 canonical people and 9,000 residence records.
- BP04 production restoration is present: 115 BP04 domain tables plus its migration ledger, four views, 36 BP04 migrations and 14 archived source datasets.
- BP02 remains present in `sw_geo`.
- No BP05–BP44 domain schema beyond the current shared/runtime structures was found in this catalogue inspection.

This update is a read-only audit. It does not authorise or perform a production schema, data, grant, permission or migration change.

## 2. Current production inventory

Database size: **123,265,024 bytes = 123.265 decimal MB (about 117.5 MiB; PostgreSQL reports 118 MB).**

| Schema | Owner role | Base tables | Views | Sequences | Current ownership interpretation |
|---|---|---:|---:|---:|---|
| `sw_core` | `sw_core_owner` | 9 | 3 | 3 | Shared BP01/BP38 foundation and cross-domain contracts |
| `sw_geo` | `sw_geo_owner` | 34 | 0 | 2 | BP02 geography |
| `sw_names` | `sw_names_owner` | 6 | 1 | 3 | Shared SW-UNS identity/name registry |
| `sw_people` | `sw_people_owner` | 7 | 3 | 2 | BP03 population/person/residence |
| `sw_property` | `sw_property_owner` | 116 | 4 | 0 | BP04 built-world; 115 domain tables plus the BP04 migration ledger |
| `sw_runtime` | `sw_runtime_owner` | 1 | 0 | 0 | Shared runtime state |
| **Total** |  | **173** | **11** | **10** |  |

All listed relations are owned by the corresponding domain owner role. This is an inventory, not a claim that every criterion for those blueprints is complete.

## 3. Live migration and data evidence

| Owner | Live ledger | Rows | Result |
|---|---|---:|---|
| Global foundation | `sw_core.schema_migration` | 11 | Present |
| BP02 | `sw_geo.bp02_schema_migration` | 2 | Present |
| BP04 | `sw_property.bp04_schema_migration` | 36 | Present |

Additional read-only counts:

- BP03 `sw_people.person`: **9,000** rows.
- BP03 `sw_people.person_residence_record`: **9,000** rows.
- BP04 `sw_property.import_dataset`: **14** rows.
- BP04 `sw_property.source_dataset_archive`: **14** rows.

The BP04 production restore was independently verified by GitHub Actions run [50658575760](https://github.com/Joshuaogri/saltwater/actions/runs/50658575760). Its read-only verification reported 36/36 BP04 migrations, 115 domain tables, four views, 14 archive datasets, 1,978,514 catalogued source records, zero loaded typed rows, 9,000 BP03 people and 9,000 BP03 residence records. No repeat import or migration is required by this audit.

## 4. SW-UNS owner-contract reconciliation finding

The live `sw_names.entity_type_contract` currently reports:

| Entity type | Declared owner relation | Live relation and key | Connected |
|---|---|---|---|
| GEOGRAPHY | `sw_geo.entity(spatial_id)` | Present; `spatial_id` | Yes |
| PERSON | `sw_people.person(person_id)` | Present; `person_id` | Yes |
| BUILDING | `sw_property.building(building_id)` | Present; primary key `building_id` | No |
| BUSINESS | `sw_property.business(business_id)` | Present; primary key `business_id` | No |
| ORGANISATION | `sw_property.organisation(organisation_id)` | Present; primary key `organisation_id` | No |
| PREMISES | `sw_property.premises(premises_id)` | Present; primary key `premises_id` | No |
| PROPERTY | `sw_property.property(property_id)` | No relation named `property`; `sw_property.property_site(property_id)` exists with primary key `property_id` | No |

For the first four BP04 entity types, the declared owner relations and non-null primary-key columns now exist, but their SW-UNS contracts remain marked disconnected with stale “awaiting owner schema” reasons. PROPERTY has an additional relation-name mismatch: the live canonical relation is `property_site`, not `property`.

**This is the next concrete integration gap.** Do not simply flip the four flags or guess at the PROPERTY mapping. Reconcile the SW-UNS contract schema, BP04 owner relation names, migration ownership and all relevant adapter/constraint tests. Then prepare one versioned, disposable-PostgreSQL-validated migration to correct the contract metadata and enable only those mappings whose owner keys and integrity checks pass. Production application remains a separate operation requiring an exact measured artifact size and explicit approval.

## 5. BP05–BP44 status boundary

The current production catalogue contains no `sw_police`, `sw_comms`, `sw_crime`, `sw_justice`, `sw_institution`, `sw_sim`, `sw_records`, `sw_player`, `sw_security`, `sw_quality` or `sw_change` schema. The shared `sw_core` and `sw_runtime` schemas do not count as proof that the later owner domains are persisted.

The original BP01–BP44 specifications and the active ownership matrix remain authoritative. Existing runtime modules, SQL acceptance fixtures, proposals and passing disposable tests are not production persistence. Do not create one schema per BP automatically, and do not create empty schemas merely to make the catalogue appear complete. Before any BP05+ DDL, reconcile the exact owning specification, approved physical schema design, dependencies, existing code and acceptance evidence.

## 6. Safety and change record

- All Neon operations for this update were read-only.
- No production migration, import, seed, table, role, grant, permission or contract flag was changed.
- No Neon branch was created or used other than the authorised production branch.
- No Vercel or Render operation was performed.
- The 2026-12-19 report remains historical evidence; this update supersedes its BP03/BP04 live-state conclusions.

## 7. Next action

Complete the **BP04 ↔ SW-UNS identity-contract integration** as a versioned, tested change. First confirm the correct migration owner and exact contract update semantics in repository source. Validate against disposable PostgreSQL. Only after reporting the migration artifact's exact size and projected production database size should production application be considered.

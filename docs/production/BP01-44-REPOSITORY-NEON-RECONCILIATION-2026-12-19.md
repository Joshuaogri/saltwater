# BP01–BP44 repository-to-production-Neon reconciliation

> **Population policy supersession — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Any 10,000-person benchmark or boundary described here is a historical workload/test scenario, not an admission cap. Current migrations 0028 and 0029 retire legacy database ceilings; no production Neon write is implied.


**Audit date:** 2026-12-19  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Audited HEAD:** `a1ae2d8fbc78e4f1fbcd6387915f1bfb2563ebb7`  
**Neon project:** `misty-breeze-20463094`  
**Neon production branch:** `br-still-cloud-bdvaw8u4`  
**Database:** `neondb`  
**Method:** GitHub tree/specification/source/SQL inventory plus read-only live PostgreSQL catalogue and migration-ledger inspection.

## 1. Executive result

The active framework is the original BP01–BP44 structure under SW-CANON-003. The historical BP01–BP15 consolidation is not the active ownership authority.

The repository contains four numbered global migrations:
- `0001_database_bootstrap.sql`
- `0002_sw_uns_registry_storage.sql`
- `0003_sw_uns_registry_routines.sql`
- `0004_bp02_geography.sql`

The four migration files and four matching schema manifests exist on current `main`. Their Git blob IDs are identical to the versions in the Git tree at commit `cf89a01fc8190080c86d94e788fad32dca3fbd36`, which is the commit recorded in the live migration ledger. No later commit changed those eight migration/manifest artifacts.

The live production ledger has exactly four rows, versions 1–4, matching those repository migrations. It is not the old 117-migration/legacy-ledger sequence mentioned in historical records.

Live production has:
- Schemas: `sw_core`, `sw_geo`, `sw_names`.
- Base tables: 29 (2 in `sw_core`, 21 in `sw_geo`, 6 in `sw_names`).
- Views: 1.
- Sequences: 6.
- No `sw_people`, `sw_property`, `sw_police`, `sw_crime`, or other later-domain schema.
- PostgreSQL 18.7.
- Database size at audit: 12,713,984 bytes / 12.714 decimal MB.

The `sw_names.entity_type_contract` makes two important missing-owner facts explicit:
- BP03 PERSON is disconnected because the `sw_people.person` owner schema is not installed.
- BP04 BUILDING, BUSINESS, ORGANISATION, PREMISES and PROPERTY are disconnected because the `sw_property` owner schema is not installed.
- BP02 GEOGRAPHY is connected to `sw_geo.entity`.

**Conclusion:** BP01/38 foundation and SW-UNS support are present; BP02 geography schema is present; BP03 and BP04 owner schemas are genuinely missing; BP05–BP44 domain-owned persistent tables are not represented in the current production catalogue. Runtime code, SQL acceptance files, design proposals and in-memory game features do not count as production tables.

## 2. Live migration verification

| Version | Repository migration | Live ledger name | Live artifact bytes | Result |
|---:|---|---|---:|---|
| 1 | `0001_database_bootstrap.sql` | `database_bootstrap` | 6,916 | Present and aligned |
| 2 | `0002_sw_uns_registry_storage.sql` | `sw_uns_registry_storage` | 14,743 | Present and aligned |
| 3 | `0003_sw_uns_registry_routines.sql` | `sw_uns_registry_routines` | 36,029 | Present and aligned |
| 4 | `0004_bp02_geography.sql` | `bp02_geography` | 28,700 | Present and aligned |

The live ledger records all four migration checksums, manifest checksums, Git commit identity and schema fingerprints. The four migration/manifest Git blob IDs at the recorded commit match current `main`. No migration was applied during this audit.

## 3. Blueprint-by-blueprint comparison

The table below uses the active BP ownership matrix and original division specifications. “SQL files” and “runtime modules” are repository path-inventory counts, not proof that every criterion is implemented or that the files execute successfully. “Production persistence” refers only to structures actually found in the live Neon catalogue.

| BP | Active owner | SQL acceptance files | BP-named runtime modules | Production Neon comparison |
|---:|---|---:|---:|---|
| 01 | Game Identity, Foundations and Governing Rules | 5 | 1 | Shared `sw_core` foundation exists; no separate BP01 canon/rule data tables. BP01 does not own later domain schemas. |
| 02 | Sovereign City-State and Geographical Architecture | 3 | 14 | `sw_geo` exists with 21 tables. Geography is the only domain-specific owner schema currently installed. |
| 03 | Population and Individual Simulation | 8 | 3 | `sw_people` and canonical person/population/residence tables are absent. PERSON naming adapter is explicitly disconnected. |
| 04 | Built World, Property, Businesses and Organisations | 22 | 10 | `sw_property` and property/business/building/premises/organisation tables are absent. All five BP04 name-owner contracts are disconnected. |
| 05 | Police Architecture | 18 | 7 | No police-architecture owner tables/schema in production. Existing source/test material is not a migration. |
| 06 | Police Personnel | 11 | 0 | No durable personnel dossier/service tables in production. Must reference BP03 person identity rather than create duplicate people. |
| 07 | Career System | 16 | 5 | No durable career/appointment/rank-history tables in production. |
| 08 | Units and Deployment | 39 | 2 | No durable unit, post, membership, roster or deployment tables in production. |
| 09 | Police Resources | 6 | 2 | No resource/asset/stock/custody tables in production. The fresh writer specification is explicitly a design draft, not migration-ready DDL. |
| 10 | Patrol Operations | 12 | 13 | No durable patrol/field-activity tables in production. |
| 11 | Emergency Communications | 22 | 21 | No durable call/CAD/dispatch/message tables in production. |
| 12 | Incident Management | 1 | 5 | No incident-master or incident-event tables in production. Current spec records Neon unchanged. |
| 13 | Crime Architecture | 0 | 4 | No offence catalogue/classification tables in production; current selectable catalogue is repository data/runtime content. |
| 14 | Crime Generation | 0 | 4 | No occurrence/hidden-truth/reveal-event tables or routines in production. The hidden-truth owner function is absent. |
| 15 | Case Management | 1 | 2 | No case master, case-event or occurrence-link tables in production. Existing case port references missing SQL objects. |
| 16 | Investigation | 1 | 12 | No durable investigation/workstream/lead/task tables in production. Existing PostgreSQL adapters do not establish that the owner schema is installed. |
| 17 | Victims and Witnesses | 0 | 1 | No durable case-participant, contact or safeguarding tables in production. |
| 18 | Suspects and Offenders | 0 | 1 | No durable case-scoped suspect/offender-role tables in production. |
| 19 | Interviews and Interrogations | 0 | 1 | Current implementation reuses the BP38 record-store contract; no BP19-specific production schema/table is present. |
| 20 | Surveillance | 0 | 1 | Current compact implementation has no production surveillance tables. |
| 21 | Intelligence | 0 | 1 | Current implementation is in-session; no production intelligence tables. |
| 22 | Crime Scenes | 0 | 1 | Current compact implementation has no production scene/search/access tables. |
| 23 | Evidence Management | 0 | 1 | Current compact implementation has no production exhibit/custody/transfer tables. |
| 24 | Forensics | 0 | 1 | Current compact implementation has no production examination/finding/report tables. |
| 25 | Arrests and Warrants | 0 | 1 | Current compact implementation has no production arrest/warrant/search tables. |
| 26 | Custody Management | 0 | 1 | No production custody episode, placement, welfare or transfer tables. |
| 27 | Legal Processes | 0 | 1 | Current compact implementation has no production legal-referral/filing tables. |
| 28 | Courts and Outcomes | 0 | 2 | Current compact implementation has no production court/hearing/verdict/order tables. |
| 29 | Corrections | 0 | 2 | Current compact implementation has no production sentence-execution/supervision tables. |
| 30 | Department Governance | 3 | 3 | No governance authority/decision tables in production; referenced proposals are not applied migrations. |
| 31 | Professional Standards | 1 | 1 | No production standards-matter/allegation/finding/outcome tables. |
| 32 | Training and Development | 6 | 6 | Current Academy/training records remain in-session; no production course/enrolment/qualification tables. |
| 33 | Human Resources | 13 | 17 | Current civilian employment/roster/attendance records are in-session; no production HR tables. |
| 34 | Finance and Procurement | 3 | 1 | Current finance records are in-session; no production ledger/budget/commitment/procurement tables. |
| 35 | Simulation Engine | 0 | 0 | No production event-intake/dispatch/checkpoint tables. Runtime/event code alone is not persistence. |
| 36 | Relationships and Social Context | 0 | 3 | BP36 has a PostgreSQL writer and disposable acceptance source, but no live owner schema/tables in production. |
| 37 | Time and Scheduling | 2 | 0 | No production canonical clock/schedule tables. The specification explicitly withholds Neon write authority. |
| 38 | Records and Databases | 0 | 1 | `sw_core.schema_migration` and `database_operation` exist. The complete canonical record store/owner registry is not represented by the current live table catalogue. |
| 39 | Persistence and Recovery | 2 | 0 | No production backup/checkpoint/restore-manifest tables. Provider history/branch retention is not evidence of a tested backup/restore system. |
| 40 | Interface | 0 | 0 | No durable player-binding/preferences/session checkpoint tables in production. |
| 41 | Notifications and Reporting | 0 | 2 | Runtime mailbox/report code exists, but no BP41-owned durable notification/report tables in production. |
| 42 | Security and Permissions | 2 | 1 | No `sw_auth` schema, player-session/grant/policy/audit tables or reveal grant in production. Prior security DDL is proposal/test evidence only. |
| 43 | Testing and Quality Assurance | 0 | 1 | No production test-run/criterion/evidence registry tables. GitHub Actions remains the execution evidence source. |
| 44 | Configuration and Change Control | 0 | 1 | No production configuration snapshot/change-approval/release tables. BP44 remains the approval authority, not a domain-data owner. |

## 4. Cross-blueprint dependencies and correct creation order

The physical schema order must respect the active domain ownership matrix and foreign-key dependencies. Do not create duplicate person, geography, property, case, event, time or security authorities.

1. **BP01:** no separate domain schema is justified by its specification; it establishes global rules and explicitly does not own detailed domain schemas.
2. **BP02:** geography schema is already present as `sw_geo`; do not rebuild or duplicate it.
3. **BP03:** first missing canonical identity domain. Build `sw_people` from the BP03 specification, current BP03 acceptance SQL and runtime call signatures. Include the canonical one-person identity and uncapped distinct-person ledger authority, plus the specifically required residence/simulation records. Do not import the 9,000 residents as part of a schema migration.
4. **BP04:** build the property/built-world owner schema only from BP04's approved source/property requirements; then connect the existing disabled SW-UNS owner contracts.
5. **BP05–BP08:** build police architecture, personnel, career and unit/deployment records in dependency order, using BP03 person IDs and BP05 structural identities; do not seed fictional personnel in schema migrations.
6. **BP09–BP15:** build resources, patrol, communications, incident, crime taxonomy, crime occurrence/hidden truth and case ledger under their actual owners. In particular BP14 owns hidden occurrence truth; BP15 owns case records; BP42 controls the exact `bingo` reveal permission. Do not store hidden truth in ordinary case/report/person projections.
7. **BP16–BP34:** add investigation and specialist domains, governance, training, HR and finance only where their own active specifications and acceptance contracts require durable persistence. Existing compact in-session implementations must be connected to the canonical BP38 store or owner tables, not duplicated.
8. **BP35–BP44:** complete the shared event/time, records/recovery, player interface, notification, security, QA and configuration/change infrastructure. BP35/BP37 are the shared event/time authorities; BP38 owns schema and record standards; BP39 owns recovery; BP42 owns access policy; BP43 owns evidence; BP44 governs exact change approval.

## 5. Migration and source inconsistencies found

- `docs/production/migration-reconciliation-inventory-2026-12-17.json` describes a different historical branch and explicitly says it is sampled evidence. It is not the production ledger authority.
- The older part of `PRODUCTION_MIGRATION_RECONCILIATION_2026-12-19.md` refers to an earlier legacy 117-migration system. Its final “superseding” section then incorrectly claims that the current repository lacks `db/migrations/` and that production has no `sw_*` schemas. Direct current GitHub and Neon checks contradict that claim. This new audit records the current state.
- The BP01–BP44 database ownership matrix is labelled a design working document, not approved migration DDL. It maps logical record families, not exact physical columns, keys, constraints or migration order.
- Multiple active specifications explicitly say their compact implementation is in-session only, no Neon write was made, or no owner-specific schema is yet defined. These are genuine persistence gaps, not missing code imports.
- BP03/BP04 disabled SW-UNS contracts are authoritative direct indicators of missing owner schemas. Do not mark those entity types connected until their owner tables and identity constraints exist.

- `docs/implementation/BP03-production-migration-baseline-reconciliation-2026-12-17.md` and older BP03 deployment-readiness records describe the separate historical `saltwater-game-runtime` branch and a 0040–0056 migration chain. They are not the current production branch or current `main` migration sequence. The current production branch is `br-still-cloud-bdvaw8u4`; its verified ledger is 0001–0004 only. Do not replay or copy the old 0040–0056 sequence into this fresh baseline.
- The current tree has no `db/proposals/` directory. BP03 SQL acceptance files and importer code call `sw_people.*` routines, but the actual owner DDL/routines are absent from the current migration tree. Historical proposal references and old disposable-run results are useful requirements/evidence only; they are not current production schema.

## 6. Safety, change and production rules

This audit was read-only. No production data, schema, roles, grants, migration ledger, import or seed was changed. No Neon branch was created. No Vercel build/deployment or Render operation was performed.

Schema migrations must create structure only. Population, geography, business, police-personnel, asset and other gameplay data imports remain separate measured operations. Before each production migration, follow BP38/BP44: exact reviewed artifact/version/hash, preflight, storage estimate in bytes and MB/MiB, projected database size, explicit operation-specific approval, post-write measurement and live verification. A broad blueprint request does not substitute for approval of an exact production artifact.

## 7. Next implementation item

Start at the first genuinely missing owner after the already-present BP02 foundation: **BP03 `sw_people`**. Reconcile every BP03 SQL acceptance call and runtime adapter to the BP03 specification; author the smallest complete owner migration and matching schema manifest; connect PERSON in SW-UNS only when the canonical person table and identity contract are valid. Do not import population data in that migration. After BP03 is verified, proceed to BP04 and then the remaining owners in dependency order.

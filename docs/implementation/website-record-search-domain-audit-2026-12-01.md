# Website record-search domain audit — 2026-12-01

**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main` only  
**Purpose:** Reconcile the existing Saltwater source estate and implementation against the live production Neon database before expanding the private website search API.

## Executive finding

The seven domains previously described as outstanding are **not all missing from the project**. The repository contains substantial source datasets, migrations, runtime modules and disposable acceptance evidence for several of them. The immediate blocker is that these domain schemas and authoritative datasets are not yet deployed/materialised in the production Neon database, so the website's production reader cannot safely search them.

Do not rebuild existing source work. Reconcile it, complete its deployment preconditions, then expose approved read models through the server-side API.

## 1. Live production database baseline

Read-only inspection of Neon project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb` on 2026-12-01 found:

- Only three application schemas: `sw_core`, `sw_geo`, `sw_ops`.
- General migration ledger: versions 1 and 2 only (`foundation`, `migration_integrity`).
- Independent BP02 geography migration ledger: versions 1 and 2 only.
- 21 base tables total: 3 in `sw_core`, 16 in `sw_geo`, 2 in `sw_ops`.
- One world configuration row; no canonical people, population, property, business, police operations, investigation, evidence, custody, court, runtime or player tables are installed.
- `sw_core.event_type` and `sw_core.simulation_event` are empty.
- The one source archive row is `SW-GEO-V1`, with exactly two BP02 geography source files. No BP03/BP04/business/property/police source release has been archived in this database.

The 13 tables currently exposed to website search are the approved BP02 geography tables. Their current row total is **5,204**. The other three `sw_core`/metadata and migration/archive relations are deliberately not exposed.

The production database does not contain the schemas referenced by later source migrations, including `sw_people`, `sw_names`, `sw_property`, `sw_business`, `sw_police`, `sw_incident`, `sw_crime`, or the runtime/session domains.

## 2. Domain-by-domain source and production reconciliation

| Search domain | Existing source / implementation on main | Production Neon status | Search-readiness decision |
|---|---|---|---|
| People and households (BP03) | Civilian seed for 9,000 people; police-person seed for 500; 9,000 dwelling-allocation candidates; BP03 migrations 0049–0055; residence, household, routines, knowledge and attribute-claim tests. | No BP03 people, residence, household or naming schema; migrations 0040–0055 are not in the production ledger. | Source exists; import is not ready. BP04 typed residential units/address crosswalk and SW-UNS actor-provenance fixes are prerequisites. Dwelling candidates are not household membership. |
| Property, premises and lifecycle (BP04) | 14 compressed property/business datasets; 109 source collections and 1,978,514 source rows in the typed-import acceptance; 113-table typed schema tested on disposable PostgreSQL 16/18. Canonical estate summary: 420 sites, 1,474 buildings, 27,730 premises, 180,733 units, 110,920 rooms and 2,984 access points/routes. | No BP04 property/business tables or typed rows in production. The BP04 source archive is not present; only BP02 archive exists. | Substantial source and tested importer exist. Production import still requires its measured release preflight, ordered migrations and explicit user approval. |
| Businesses and organisations (BP04) | Business registry and weekly operations source datasets exist; 10,000 generated business candidates and business/facility operational-state tests are documented. Business naming reservation integration and full canon import still have gaps. | No business, establishment, organisation, facility or operating-state tables in production. | Reuse source estate; resolve SW-UNS text-ID business reservation gap and complete import validation before search exposure. |
| Police personnel and careers (BP06) | Opening cohort source and disposable acceptance for 500 police-person dossiers/service engagements (418 sworn, 82 civilian in the accepted cohort); personnel lifecycle, qualifications and temporal reader code/tests exist. | No canonical BP03 people or BP06 personnel tables; no production personnel cohort. | Implementation and disposable evidence exist, not live production records. Import only after BP03 and BP06 release dependencies are reconciled. |
| Police units, deployment and resources (BP07) | Unit readiness, personnel eligibility, career/post and deployment lifecycle code; 3/3 minimum consolidated BP07 tests pass. Wider shift/duty assignment remains partial. | No police unit, deployment or resource schemas in production. | Reuse existing code and tests; do not advertise live rosters/deployments until their schemas and approved records are deployed. |
| Patrol, communications and incident response (BP08) | Incident intake/service, operational timeline, dispatch board and dispatch lifecycle integrations exist in source; 3/3 minimum consolidated BP08 tests pass. | No incident, call, dispatch, unit or event records/tables in production. | Existing implementation is not a production register yet. Install only after migration dependency and player/officer read boundaries are validated. |
| Crime, casework and investigations (BP09–BP10) | BP09 has a 1,600-archetype catalogue, deterministic occurrence generator, hidden-truth separation, canonical adapters and proposals 0099–0100 for restricted occurrence/fact/knowledge storage. BP10 field-activity/read-model source and proposals 0073–0080 exist. | No `sw_crime`, case, investigation, field-activity or investigative schemas in production. BP09 acceptance remains 0/3; broader BP10 acceptance is not reconciled. | Source foundations exist, but not a live case register. Preserve hidden truth and NPC knowledge boundaries; player search must use explicit safe projections, never raw occurrence/truth tables. |
| Evidence and forensics (BP11) | Historical blueprint specifications and some terrain-obstacle evidence tooling exist; no general case-exhibit/forensic runtime and production schema were identified in the current source inventory. | No evidence, exhibit, chain-of-custody or forensic schema in production. | Genuine implementation gap beyond source specification. Build only the gameplay-required evidence records and immutable provenance, owned by active BP11. |
| Arrests, warrants and custody (BP12) | Historical blueprint specifications exist; no complete arrest/warrant/custody runtime or production schema was identified in the current source inventory. | No arrest, warrant, booking or custody schema in production. | Genuine implementation gap. Reconcile a minimal player-facing custody lifecycle under active BP12; do not build a prison-management system. |
| Justice and court outcomes (BP13) | Historical courts/outcomes blueprint material exists; no complete prosecution/court/sentencing runtime or production schema was identified in the current source inventory. | No justice/court schema or records in production. | Genuine implementation gap. Build concise referral, hearing, verdict and sentence outcomes only. |
| Simulation runtime and NPC behaviour (BP14) | Migrations 0040–0047, runtime/event/scheduling/recovery modules and population/NPC logic exist on main; 0048–0074 extend naming, population, temporal and authority readers. Recovery and identity/geography integration gaps are documented. | Only foundation schemas installed; migrations 0040–0074 are not in the live ledger; no runtime schemas or events. | Significant source exists but production runtime is not installed or operational. No website should imply live ticking or NPC activity. |
| Player identity, interface and continuity (BP15) | Player activation/session/command runtime and integration contract exist; migrations 0042–0044 and 0047 provide parts of the intended identity/checkpoint path. Website interface exists but command execution is disconnected. | No player/session/command/checkpoint tables; event tables empty; only world configuration exists. | Not a live player record service. Requires trusted authenticated server-side player/session integration and tested recovery before activation. |

## 3. Confirmed source facts and deployment boundaries

### BP03

The source package contains 9,000 civilian resident candidates and 500 police-person candidates. A separate 9,000-row dwelling-allocation dataset contains candidate matches only; its manifest explicitly says it has not materialised canonical person residence or household rows. Production import is not authorised by the source manifest. BP03 deployment-readiness documentation identifies unresolved migration-runner scope, BP02 identity mapping, SW-UNS actor provenance, BP04 unit/address prerequisites, and recovery/NPC knowledge controls.

### BP04

The property-world summary reports 420 properties, 1,474 buildings, 27,730 premises, 180,733 units and 110,920 rooms. It explicitly records `population_created=0`, `resident_allocation_status=NOT_ASSIGNED` and `production_seed_authorized=false`. The canonical typed importer and 113-table schema have disposable PostgreSQL acceptance evidence; that is not evidence of a production Neon import.

### Police and incident foundations

BP06, BP07 and BP08 have passed their three consolidated minimum acceptance tests in documented disposable workflows. This does not create production data. BP07's wider shift/duty implementation remains partial. BP09 has source/runtime foundations but its three integrated acceptance tests remain not run. BP10 field activity is not the same thing as a complete investigation/case system.

### Protected information

Do not grant the website reader direct access to raw hidden-truth, NPC-knowledge, credentials, session secrets, internal event-claim, audit, source-archive or migration tables. Expose approved views/functions or carefully bounded projections only. The website must never reveal the perpetrator/solution before the exact `bingo` action, and must not expose NPC knowledge they did not acquire.

## 4. Correct implementation order

1. **Keep the current BP02 search service stable.** Preserve its 13-table least-privilege grants and tests.
2. **BP04 canonical property/business release.** Complete exact package/hash/count preflight and confirm the 113-table disposable-tested importer/migration sequence is aligned with current main and current Neon. Measure the expected database growth. No production writes until the user separately approves the exact production release.
3. **BP03 population and identity release.** Resolve BP04-to-BP02 address identity, SW-UNS actor provenance and migration dependency issues. Keep residence, dwelling candidate and household membership distinct. Prepare and validate the 9,500-person source package; no import until explicitly approved.
4. **BP05/BP06/BP07/BP08 operational records.** Reconcile the production migration sequence and exact personnel/unit/deployment/incident read models. Do not seed live NPC personnel or rosters merely because disposable fixtures exist.
5. **BP09/BP10 investigations.** Complete the restricted occurrence/case integration and acceptance. Expose only player-safe case and fact projections.
6. **BP11 evidence, BP12 custody, BP13 justice.** Implement the remaining active gameplay registers with immutable event/provenance links and bounded player projections.
7. **BP14/BP15 runtime and continuity.** Complete safe event/schedule recovery, one authoritative clock, player/session authentication, command gateway, save/resume and continuity checks.
8. Add each domain to the website API only after its production schema, records, read contract, least-privilege grant and automated search/access tests are all verified.

## 5. Production write boundary

This audit used read-only Neon queries and read-only GitHub source inspection. It did not apply migrations, import or seed data, change game records, create domain schemas, or widen the website reader's grants. The existing `saltwater_website_reader` remains limited to the 13 BP02 geography tables.

**Conclusion:** the website search is narrow because the live production database is still at foundation + BP02 geography. The project source estate is materially further ahead. The next major domain release should reuse the tested BP04 canonical property/business package, after its exact production preflight and separate explicit write approval; BP03 population depends on that property foundation.


## 6. BP04 archive-only production release nuance

A further inspection of the production release workflow and importer on 2026-12-01 establishes an important boundary:

- `.github/workflows/neon-production-migrations.yml` is a manual-only workflow, requires the exact `APPLY_BP04_TO_NEON` confirmation and a supplied pre-release restore-point reference, and applies general migrations only through version 0039.
- Its importer step explicitly uses `--archive-only`. It stores the 14 compressed BP04 datasets and source manifests; it does **not** materialise the 1.9-million-plus source rows into the 113-table typed relational model.
- `runtime/bp04_property_stack_importer.py` defaults to archive-only mode and explicitly rejects `--typed-relational` when the expected database is production `neondb`. The typed 113-table import is accepted only in disposable PostgreSQL benchmarks.
- `runtime/bp04_archive_reader.py` already provides checksum-verified decompression and collection loading from the compressed Neon archives. `runtime/bp04_lookup.py` already builds a process-local, read-only lookup projection for properties, addresses, buildings, premises, units, access points, businesses, establishments and selected operational collections. Its search method currently supports address, business and property, with a bounded in-memory bigram index.

Therefore the next website search implementation should reuse the existing archive-reader/lookup contracts or build a separately benchmarked, explicitly safe search projection from the archive. It must not assume that the typed 113-table schema is installed in production, and must not change the existing importer to bypass its production guard. Any future production archive release still requires its own exact preflight and explicit approval; a search-index import or migration would be a separate production write requiring separate approval.

## 7. Immediate next engineering slice

1. Build and test a Vercel-compatible BP04 read adapter using the same checksum, source identity, allowlist and relationship-validation rules as `runtime/bp04_archive_reader.py` and `runtime/bp04_lookup.py`.
2. Define record-type coverage and player-safe field projections for every BP04 collection; classify security, access, financial, claim, title and dispute details rather than exposing arbitrary raw JSON.
3. Benchmark cold-start memory, decompression, index construction, search latency and result pagination against the full 14-dataset package. If process-local indexing is too large/slow, build a separate indexed projection and test its storage cost on disposable PostgreSQL.
4. Add BP04 search endpoints and in-website record detail/relationship navigation only after the required BP04 archive release is present and the reader permissions are explicitly granted.
5. Repeat the source-to-database audit for BP03, then prepare its separate deployment package. Do not combine the BP03 population seed with BP04 archive storage or infer household membership from dwelling candidates.


## 8. BP04 website adapter implementation progress — 2026-12-01

A first server-side BP04 archive-backed search adapter is now on `main` at `website/api/bp04-search.js`.

- Reads only the two core archives `SW-PROPERTY-WORLD-V1` and `SW-BUSINESS-REGISTRY-V1` through parameterised SELECTs.
- Verifies each compressed archive's SHA-256, dataset identity and columnar format before indexing.
- Provides bounded search types for property, address, building, premises, unit, access point, business and establishment.
- Builds a process-local bigram index and retains only explicit allowlisted fields in returned record details; arbitrary source columns are not exposed.
- Validates query length, record type and pagination; uses private no-store responses.
- **Fail-closed feature gate:** returns 503 unless `SALTWATER_BP04_SEARCH_ENABLED=true`. This variable is not configured, the endpoint is not linked into player navigation, and the production reader has not been granted access to BP04 archive tables.
- Six Node unit tests pass in GitHub Actions run 46708000771 (checksum/identity validation, malformed rows, safe field allowlists, bigram partial search and duplicate identity rejection).

This is an implemented and unit-tested adapter, not live BP04 search. The tests use synthetic fixtures. The live BP04 archives are absent from production Neon, so cold-start memory, full-package indexing latency, archive integration, full record coverage and relationship-navigation behaviour remain unverified. Do not enable the feature flag or grant archive access until the BP04 source release and those checks are complete.

The production database remains unchanged. The website reader still has SELECT on exactly 13 `sw_geo` tables; `sw_property` does not exist in production. Vercel SSO remains enabled.

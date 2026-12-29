# Saltwater Production Database Architecture v1

**Status:** REVIEWED — LIMITED FOUNDATION 0001–0003 IMPLEMENTED AND DISPOSABLY VERIFIED; DOMAIN DDL NOT YET APPROVED  
**Authority:** Saltwater BP-01–BP-44, current approved canon and user decisions  
**Repository:** `Joshuaogri/saltwater`, branch `main` only  
**Database:** Existing Saltwater Neon project, `production` branch and `neondb` database only  
**Design rule:** This is a new architecture. Historical SQL migrations, historical proposals and the removed migration sequence are not restored or used as the new baseline.

## 1. Purpose and design boundary

This document defines a clean, integrated PostgreSQL architecture for the already-approved Saltwater simulation. It maps the fixed BP-01–BP-44 scope into a single coherent relational database. It does not add gameplay features, replace domain specifications, recreate historical migration files, or authorise a production write.

The database is a persistence layer, not a second simulation engine. Domain services retain ownership of business rules; the shared Simulation Director and canonical clock remain the only runtime execution authorities.

### Binding canon

- One fictional sovereign city-state, one playable city, one jurisdiction.
- One human player; all other people are NPCs.
- No population admission ceiling of any kind. Opening target: 9,000 civilian residents + 500 police = 9,500 distinct living people; this is not a maximum.
- At least 10,000 distinct businesses.
- One canonical person identity; one canonical identity for every other named entity.
- BP-02 owns geography; BP-03 owns people and population count; BP-04 owns built-world entities; each other BP owns its domain facts.
- Simulation time and NPC activity stop while the player is absent or paused.
- Hidden offender/accomplice truth is never exposed by ordinary reads, search, reports, logs, exports, caches or AI context. Only the exact standalone player command `bingo`, after selecting a case, may request the case-specific reveal through the central BP-42 authorization boundary.
- Neon production is the only Neon target. No other Neon branch is to be used for Saltwater.
- No population, geography or gameplay seed is part of schema deployment. Data import is a separate measured operation.

## 2. Architecture principles

1. **One database, explicit ownership.** Domain schemas separate ownership without creating separate databases or duplicate identity registries.
2. **Owner-specific stable identities.** Each domain retains its proven canonical key and portable/source identifiers. UUIDs may be used only where the owning BP contract and every adapter/import/replay path support them; there is no universal UUID conversion.
3. **Foreign keys are real.** Cross-domain references use typed foreign keys wherever the owning record is in this database. External/off-map references are explicitly typed and cannot masquerade as local entities.
4. **Temporal facts are effective-dated.** Residence, employment, ownership, tenancy, assignment, membership, status, permissions and schedules retain history.
5. **Append-only history for consequential facts.** Corrections are additive, attributable and linked to the superseded fact; no silent rewriting of history.
6. **Transactions enforce invariants.** Population identity/membership accounting, identity/name reservation, case disclosure, financial posting, evidence custody and simulation tick commits are atomic; property/service capacity is advisory and never a citywide admission ceiling.
7. **No duplicate clocks or event engines.** One canonical clock, one Simulation Director and one transactional event/outbox mechanism.
8. **Least privilege.** Application roles receive only required schema/table/function privileges. Player-facing views never expose protected columns.
9. **Measured storage.** Record database size before and after every migration, seed or import. Store measured bytes and operation metadata, not speculative size claims.
10. **Source-controlled schema.** New migration files on GitHub `main` are the sole schema source. Live production schema and migration ledger must match their checksums.
11. **No speculative overengineering.** No vector database, queue service, cache, second scheduler, read replica, extra Neon project, or optional extension unless an approved BP requirement proves it is needed.

## 3. PostgreSQL schema map and BP ownership

The `public` schema remains empty. Application objects live only in the following owned schemas.

| Schema | Owning scope | Blueprint ownership |
|---|---|---|
| `sw_core` | universal IDs, global names, entity references, canon/config registry, migration ledger, database operation measurements | BP-01, shared contracts from BP-02–44 |
| `sw_geo` | sovereign boundary, districts, neighbourhoods, zones, parcels, addresses, roads, nodes, segments, connectors, landmarks and spatial versions | BP-02 |
| `sw_world` | property, buildings, premises, rooms, access points, ownership, tenancy, businesses, organisations, facilities, assets and operating schedules | BP-04 |
| `sw_people` | person identity, life status, population membership, residence, household, demographics, personal routines and individual simulation profile | BP-03 |
| `sw_police` | police organisation, rank, position, divisions, personnel links, careers, units, qualifications, rosters, resources and deployments | BP-05–10 |
| `sw_comms` | calls, call-takers, dispatch, radio/message traffic, incidents, command decisions and incident chronology | BP-11–12 |
| `sw_crime` | crime types, generated occurrences, concealed truth, cases, victims, witnesses, suspects, interviews, surveillance, intelligence, scenes, evidence, forensic work, arrests and warrants | BP-13–25 |
| `sw_justice` | custody, detention, charging referrals, legal proceedings, court events, outcomes, sentencing and corrections | BP-26–29 |
| `sw_institution` | governance, professional standards, training, HR, finance and procurement records | BP-30–34 |
| `sw_sim` | canonical simulation state, tick ledger, durable event log, NPC activity claims, schedule execution and checkpoints | BP-35–37 |
| `sw_records` | canonical record envelopes, provenance, immutable versions, correction lineage, exports, backup manifests and restore validation records | BP-38–39 |
| `sw_player` | player profile/persona link, career slot, inbox, notifications, reports and player-visible saved state | BP-40–41 |
| `sw_security` | principals, sessions, service identities, policy versions, grants, classifications, access decisions, disclosure grants and security audit | BP-42 |
| `sw_quality` | acceptance run metadata, criterion/evidence links and database integrity results | BP-43 |
| `sw_change` | approved canon/configuration versions, decisions, change requests, impact assessments, migration release manifests and exceptions | BP-44 |

A schema is not permission to duplicate another division's authoritative data. For example, police personnel records reference `sw_people.person`; they do not create another person table. A business staff roster references canonical people and HR employment records.

## 4. Core relational model

### 4.1 Shared identity and naming — `sw_core`

- No generic entity table is presumed. Domain-owned primary keys remain authoritative; shared naming/reference services use typed owner bindings and enforceable owner-specific references.
- `entity_external_ref`: typed external/off-map identifier and source provenance.
- `name_registry`: globally unique normalized canonical name, entity UUID, name type, reservation state and effective dates.
- `name_history`: immutable previous names, normalization, reason, actor and change reference.
- `canon_version`, `configuration_version`, `configuration_value`: approved versions and typed values.
- `schema_migration`: version, name, SHA-256 checksum, applied timestamp, Git commit SHA and schema fingerprint.
- `database_operation`: operation ID, kind, target, measured before/after bytes, delta bytes, artifact fingerprint, approval reference and outcome.

The one approved Saltwater territory/city shared-name exception is an explicit constrained exception with two distinct entity IDs. No other duplicate canonical name is allowed.

### 4.2 Geography — `sw_geo`

Canonical records: `territory`, `city`, `district`, `neighbourhood`, `zone`, `parcel`, `address`, `road`, `road_node`, `road_segment`, `road_connector`, `landmark`, `geography_version`, `geography_source`.

Geometry is versioned, source-attributed and constrained to the single Saltwater boundary. Road connectivity is represented as a graph, not a grid. BP-04 premises and BP-10 deployments reference geography IDs; they do not create parallel address or road identities. A map is a read model over these records, not a source of truth.

### 4.3 People and population — `sw_people`

Canonical records: `person`, `person_life_event`, `population_membership`, `population_snapshot`, `residence_history`, `household`, `household_membership`, `person_attribute`, `person_routine`, `person_skill`, `person_source`.

A database-enforced transactional population service locks the singleton population-control row and atomically applies admissions/deaths/exits while maintaining the distinct living-person count. It enforces identity, lifecycle and nonnegative-counter integrity only; no fixed, configurable or dynamic citywide population ceiling applies. A database constraint/trigger is not treated as a substitute for a serialised transaction. Police and every other countable role contribute to the same distinct-person ledger exactly once.

### 4.4 Built world — `sw_world`

Canonical records: `property`, `building`, `premises`, `interior_space`, `access_point`, `property_interest`, `tenancy`, `occupancy`, `business`, `organisation`, `facility`, `physical_asset`, `business_schedule`, `business_event`, `supplier_relationship`, `service_dependency`.

Business, organisation, building and premises IDs are separate. Business count is a distinct-business count, not a count of premises or trading names. The 10,000 minimum is checked by an explicit release/readiness assertion; schema installation does not fabricate business records.

### 4.5 Police — `sw_police`

Canonical records: `department`, `command_structure`, `rank`, `position`, `division`, `unit`, `personnel_record`, `service_episode`, `career_episode`, `qualification`, `person_qualification`, `unit_post`, `unit_membership`, `duty_roster`, `deployment`, `resource`, `resource_assignment`, `asset_reservation`.

Every personnel record references one canonical `sw_people.person`. Staffing, rank, position, unit membership, qualifications and deployments have explicit effective dates and lifecycle constraints. Vacancies, reserves and filled posts remain distinguishable.

### 4.6 Communications and incidents — `sw_comms`

Canonical records: `emergency_call`, `call_event`, `dispatch_event`, `radio_transmission`, `incident`, `incident_party`, `incident_location`, `incident_assignment`, `incident_decision`, `incident_timeline`.

Calls and incidents are distinct. A call can produce or update an incident through an explicit link; dispatch and incident command histories are retained. All person/location/unit references use canonical IDs.

### 4.7 Crime, cases and investigation — `sw_crime`

Canonical records: `offence_definition`, `crime_occurrence`, `occurrence_truth`, `case_file`, `case_occurrence`, `case_party`, `victim_record`, `witness_record`, `suspect_record`, `interview`, `interview_event`, `surveillance_operation`, `intelligence_record`, `crime_scene`, `scene_access_event`, `evidence_item`, `evidence_custody_event`, `forensic_request`, `forensic_result`, `warrant`, `arrest_record`.

The concealed perpetrator/accomplice truth is stored separately from player-readable case summaries and party projections. No general-purpose case query, report, search index, event payload or AI prompt has a join path to `occurrence_truth`. A single security-checked reveal service accepts the authenticated player principal and selected case ID, validates the exact standalone `bingo` command, resolves only truth linked to that case, and writes a metadata-only audit record. The secret value itself is never copied to the audit log.

### 4.8 Justice — `sw_justice`

Canonical records: `custody_episode`, `detention_event`, `charge_referral`, `legal_case`, `court_hearing`, `court_order`, `case_outcome`, `sentence`, `correction_episode`, `correction_event`.

Custody, legal process, court outcomes and corrections retain independent but linked lifecycles. Domain transitions are enforced by owner services and transactional constraints.

### 4.9 Institutions — `sw_institution`

Canonical records: `governance_body`, `policy_record`, `professional_standard`, `conduct_case`, `training_provider`, `course`, `enrolment`, `training_progress`, `employment_contract`, `attendance_record`, `leave_record`, `payroll_period`, `ledger_account`, `financial_transaction`, `procurement_request`, `purchase_order`, `supplier_invoice`.

Police-specific service/personnel truth stays in `sw_police`; general HR and finance remain here. All staff/person references resolve to canonical people.

### 4.10 Simulation, time and scheduling — `sw_sim`

Canonical records: `simulation_state` (one authoritative row), `simulation_tick`, `simulation_event`, `event_claim`, `event_outbox`, `npc_activity_state`, `schedule_definition`, `schedule_occurrence`, `simulation_checkpoint`.

Only the shared Simulation Director advances time. Tick commits, event claims, domain writes and outbox publication are idempotent and transactionally coordinated. The player-absence/pause gate is checked before a tick can commit. No background job or database trigger advances game time.

### 4.11 Records, player, security, quality and change

- `sw_records`: immutable record envelope/version, provenance source, correction link, retention class, export manifest, backup/checkpoint manifest, restore validation and integrity finding.
- `sw_player`: player account-to-principal binding, player persona, career slot/history, inbox item, notification delivery, report reference and player UI state. Exactly one active human player principal is permitted by canon.
- `sw_security`: principal, session, service identity, role/grant, permission policy/version, resource classification, access decision, disclosure grant and security audit. All authorization occurs at service/data boundaries; interface visibility is never security.
- `sw_quality`: test run, criterion, evidence reference and verification result. It stores references and summaries, not secret case truth or duplicate domain data.
- `sw_change`: decision, change request, impact assessment, approval, exception, configuration release and migration release manifest.

## 5. Cross-domain identity and foreign-key rules

- Every authoritative record uses the primary-key type selected by its owning BP contract. No universal registry row is required for every domain record.
- Shared person links always target the BP03-owned `sw_people.person` key using its proven physical type.
- Spatial links target BP02-owned canonical geography keys; portable SWP-/SWA- source IDs remain distinct from any database surrogate key and are crosswalked explicitly.
- Business/property links target BP04-owned records using their stable text IDs where the current adapters require them; do not replace those IDs with generated numeric/UUID values.
- Police employee links target both the relevant police personnel record and its one canonical person.
- Crime/case/justice records link through stable case, occurrence and person IDs; no domain copies the full source record.
- All effective-dated links prevent overlapping active intervals where the relationship is exclusive.
- Deletion of authoritative game entities is restricted. Retirement/closure is represented by lifecycle state and timestamp; historical references remain valid.
- Polymorphic references are avoided for critical integrity relationships. Where a typed cross-domain registry is necessary, it is supplemented by owner-specific foreign keys and validation.

## 6. Security and access model

- Application roles are separated into migration owner, runtime service, player read/write, NPC director, investigator service, evidence service, reporting service, backup/restore operator and read-only diagnostics.
- The runtime role cannot create/alter schemas, disable constraints or change migration history.
- The player role receives safe views and approved functions, not unrestricted table access.
- Concealed truth tables have no direct player/reporting/NPC grants. Reveal is mediated by a narrowly scoped security-definer function/service with fixed search path, explicit principal/case checks and metadata-only audit.
- NPC knowledge is represented as acquired, sourced knowledge records and only those records enter NPC decision/dialogue contexts. Raw case truth is not a general NPC input.
- Credentials, connection strings, tokens and secrets are never stored in ordinary game records, logs, source files or reports.
- All sensitive reads, exports, permission changes and privileged writes have attributable security audit events.

## 7. Indexing, constraints and storage

- Primary-key types are selected per owner after the identity catalogue and adapter compatibility review. Portable source IDs, stable business IDs, legacy physical surrogates and person keys are recorded separately; no global UUID mandate.
- Foreign-key columns are indexed where used for joins, deletes/restrictions or common lookups.
- Partial indexes cover current/effective records (for example active memberships and open cases).
- B-tree indexes are default. GIN/JSONB, trigram, PostGIS or vector extensions are not enabled without a demonstrated approved requirement and measured cost.
- JSONB is reserved for versioned extensible attributes and provenance payloads, not core relationships, states or join keys.
- High-volume append-only event tables are partitioned only after measured size/write-rate evidence justifies it; no premature partitioning.
- Search uses bounded indexed queries and pagination; no unbounded player-facing scans.
- Every table has owner, purpose, sensitivity classification, retention policy, expected write pattern and acceptance test.
- Database size, relation size, index size, dead tuples and query patterns are measured before performance changes.

## 8. New migration system (fresh start)

The new system begins at version `0001`. It does not reuse historical version numbers, old checksums, old migration tables or old SQL.

Proposed clean sequence:

| New version | Migration purpose | Dependency |
|---|---|---|
| 0001 | Database foundation, schemas, extensions-free baseline, migration ledger, entity/name registry, audit and operation measurements | none |
| 0002 | Canonical geography tables and constraints | 0001 |
| 0003 | People, population ledger and uncapped admission accounting | 0001–0002 |
| 0004 | Built world, property, business and organisation records | 0001–0003 |
| 0005 | Police organisation, personnel, career, units, resources and deployment | 0001–0004 |
| 0006 | Communications, dispatch and incident records | 0001–0005 |
| 0007 | Crime occurrence, case and concealed-truth boundary | 0001–0006 |
| 0008 | Investigation, parties, interviews, intelligence, scenes, evidence and forensics | 0001–0007 |
| 0009 | Warrants, arrests, custody, legal, courts and corrections | 0001–0008 |
| 0010 | Governance, standards, training, HR, finance and procurement | 0001–0009 |
| 0011 | Simulation state, tick/event/outbox, NPC activity and schedules | 0001–0010 |
| 0012 | Canonical records, provenance, recovery/checkpoint manifests and restore validation | 0001–0011 |
| 0013 | Player profile/career slots, inbox, notifications and reports | 0001–0012 |
| 0014 | Security principals, sessions, permissions, classification and audit integration | 0001–0013 |
| 0015 | Quality evidence and change/configuration governance | 0001–0014 |
| 0016 | Cross-domain constraints, indexes, grants, safe views, integrity checks and release assertions | 0001–0015 |

Migrations are small, ordered, transactional where possible, immutable after application and checksum-verified. A failed migration rolls back fully. The runner acquires an advisory lock, checks exact Neon project/branch/database identity, refuses unknown or out-of-order ledger state, records Git commit SHA and schema fingerprint, and verifies the final schema. It uses a direct, non-pooled connection. No migration is allowed to insert population, business, geography or other gameplay data.

## 9. Production-only deployment and GitHub automation

- The only permitted target is the existing Saltwater Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`.
- The workflow must verify all three identity values from the live connection before any write and stop on mismatch.
- GitHub `main` contains the authoritative migrations. Every push to `main` runs a lightweight migration-parity check; if pending migrations are present, the controlled apply job runs only under the explicit production approval gate defined by the project operating rules.
- The workflow must never discover, select, connect to or write to another Neon branch.
- Schema changes are applied in version order and verified against the live ledger and schema fingerprint. Application-only commits perform a no-op parity check.
- GitHub Actions concurrency prevents simultaneous production migrations. Retries are not automatic after a failure; the cause is inspected first.
- Vercel and Render are not part of database migration or validation.
- Disposable PostgreSQL can be used in GitHub Actions for tests without creating or using another Neon branch.

## 10. Backup, recovery and operations

- Use Neon-supported point-in-time history as a provider capability, not a substitute for an independently tested backup/restore plan.
- Record actual retention and restore-window capabilities from the current Neon plan; never claim a backup or snapshot exists unless verified.
- Before each schema release, capture the current database size, live schema fingerprint and migration ledger.
- After each release, capture the same measurements and compare the delta.
- Restore validation must run against an isolated recovery target only if one is explicitly authorised; it must never overwrite production during a test.
- Keep a compact recovery manifest with schema version, commit SHA, checksums, database identity, timestamp and validation result.
- Do not add a second application-level checkpoint/event engine. Reuse BP-35/BP-37 and existing BP-39 recovery contracts.

## 11. Acceptance and release gates

A database baseline is not production-ready until all gates pass:

1. Every one of the 15 schemas exists and `public` contains no application objects.
2. Migration ledger is complete, contiguous, checksum-correct and tied to the Git commit.
3. Every table/column/index/constraint has a documented BP owner and sensitivity class.
4. Cross-domain foreign keys and uniqueness constraints are valid.
5. Population transaction tests prove valid admissions above 10,000, no double-counting, no partial side effects, nonnegative counter integrity and correct opening cohort arithmetic.
6. Business readiness assertion counts distinct businesses and requires at least 10,000 after the separate data import.
7. One canonical person ID is used across civilian, police, crime, justice, HR and relationship domains.
8. The player-absence and pause gates prevent all tick/NPC progression.
9. Case-specific `bingo` reveal returns only the selected case's truth; no other route, role, report, search, NPC context, audit or export can read it.
10. Evidence custody, financial posting, dispatch, case lifecycle and justice transitions are atomic and auditable.
11. Permissions are deny-by-default and tested for player, NPC, service and operator principals.
12. All required indexes and query plans are tested against representative volumes; no speculative extension is installed.
13. Migration failure/rollback, rerun/idempotency, checksum drift, out-of-order migration and wrong-branch rejection tests pass.
14. Pre/post database bytes, relation bytes and index bytes are recorded.
15. The exact production target is verified and no other Neon branch has been used.

## 12. Current status and next build sequence

This remains the logical architecture for the fresh database build, but it is not an approved physical schema for all 44 blueprints. The limited foundation migrations 0001–0003 now exist on GitHub main and have passed clean-install, catalogue-fingerprint, idempotent-replay and forced-rollback acceptance on disposable PostgreSQL 18.7. They create the bootstrap/ledger/security roles and a disabled SW-UNS storage/routine layer; they do not create BP02–BP44 domain tables or import gameplay data.

Build sequence:
1. Reconcile each remaining domain schema against its original BP-01–BP-44 specification and exact runtime SQL contracts; resolve only demonstrated ownership conflicts.
2. Continue the fresh migration sequence from 0004 with small, owner-specific migrations. Do not restore the removed SQL or proposal files.
3. Validate each exact migration increment against disposable PostgreSQL and run the relevant schema/security/invariant tests.
4. Measure the exact migration artifact size and current production database size before any proposed production write.
5. Obtain the explicit production-write approval required by SW-OPERATING-001 for that specific operation.
6. Apply only the approved migration to the one permitted Neon production target and verify every object, checksum and ledger record.
7. Only after schema verification, plan separate BP02/BP03/BP04 data imports, each with its own measured size and approval.

**No production write, seed, import, branch creation, plan upgrade, Vercel operation or Render operation is authorised by this design document.**


## 12. Review disposition — 2026-12-19

Architecture V1 remains a useful logical starting document, but its 15-schema namespace map is **not approved for direct DDL generation**. The current runtime source references a different set of namespaces and placements, including `sw_property` instead of `sw_world`, `sw_hr`/`sw_governance` instead of `sw_institution`, `sw_runtime` instead of `sw_sim`, `sw_core` rather than `sw_records` for the canonical record envelope, `sw_auth` instead of `sw_security`, and additional `sw_names`/`sw_social` namespaces. BP15/BP16 case and investigation interfaces currently use `sw_police`; BP12 incident master ownership must remain distinct from BP11 communications.

The full comparison is in [SALTWATER-SCHEMA-NAMESPACE-RECONCILIATION-V1.md](SALTWATER-SCHEMA-NAMESPACE-RECONCILIATION-V1.md), and the underlying runtime references are in [SALTWATER-RUNTIME-POSTGRESQL-DEPENDENCY-INVENTORY-V1.md](SALTWATER-RUNTIME-POSTGRESQL-DEPENDENCY-INVENTORY-V1.md).

The live production Neon database still contains only `public` and no application tables/routines. The current `main` tree contains 220 SQL files, including the fresh `db/migrations/0001–0003` foundation. The old V1 migration count/purpose list remains withdrawn as a domain sequence and must not be implemented as written until the complete BP criteria, runtime contracts and physical object catalogue are reconciled.

**No production migration, schema write, seed or import is authorised by this review.** The fresh foundation has been validated only on disposable PostgreSQL. Continue from 0004 only after the exact domain owner contracts and dependencies are reconciled, and retain the separate measured-size and explicit production-approval gate.


## 13. Mandatory implementation hold — 2026-12-19

This document remains a logical architecture for the full database, not an approved physical schema or DDL catalogue for BP02–BP44. **Sections 3, 4, 6, 8 and 12 are not an approved domain migration sequence or implementation instruction. Do not generate migrations 0004 onward from their schema names, UUID assumptions, table lists or provisional order.**

The source-led reconciliation has identified material conflicts with current runtime contracts: owner-specific numeric and text identities; physical namespaces including sw_names, sw_property, sw_runtime, sw_auth, sw_hr, sw_governance, sw_social and sw_incident; BP38's existing canonical record tables in sw_core; BP42's durable schema in sw_auth; BP35/BP37 shared event and tick contracts; and BP02/BP03/BP04 name-owner dependencies. The existing migration runner and fingerprint also rely on a legacy global ledger plus an independent BP02 ledger and omit BP02 geography from fingerprint coverage. The legacy production migration workflow has been disabled.

The controlling implementation record is [SALTWATER-0001-FOUNDATION-CONTRACT-RECONCILIATION-V1.md](SALTWATER-0001-FOUNDATION-CONTRACT-RECONCILIATION-V1.md), together with [SALTWATER-SCHEMA-NAMESPACE-RECONCILIATION-V1.md](SALTWATER-SCHEMA-NAMESPACE-RECONCILIATION-V1.md), the runtime PostgreSQL dependency inventory and the BP01–BP44 ownership/persistence matrix. Migrations 0001–0003 are a narrowly scoped fresh foundation; the remaining domain reconciliation is still open.

The old 16-step migration purpose table is withdrawn as a sequencing authority. Versions 0001–0003 are already assigned to bootstrap and SW-UNS. The actual domain migration dependency graph from 0004 onward must be derived from exact owner DDL and runtime contracts, not from a desired tidy grouping of blueprints.

No production Neon write is authorised. The existing approval gate remains mandatory: before any specific production migration, report its exact artifact size in MB and the measured current production database size, then obtain explicit approval for that specific write. GitHub push checks may only become read-only parity detection; no automatic Neon application is permitted.



## 3A. Physical namespace compatibility baseline — supersedes the provisional names in §3

The namespace names in the initial §3 table are not approved physical schema names. The current runtime source and surviving acceptance contracts establish the following compatibility baseline. Preserve these names unless a complete adapter/test migration proves that a rename is necessary.

| Physical namespace | Current owner / contract to preserve | Compatibility evidence and limits |
|---|---|---|
| `sw_core` | BP35 shared event envelope; BP38 canonical record envelope; BP38/BP39 migration and integrity contracts | Runtime BP38 writes `canonical_record` and `canonical_record_event` here. Do not create a second `sw_records` record store. |
| `sw_geo` | BP02 canonical geography identity, geometry, address and road graph | Required by surviving BP02/naming acceptance contracts. Portable SWP-/SWA- source IDs remain distinct from physical spatial surrogates. |
| `sw_people` | BP03 canonical person and population | Person key type must remain compatible with the existing create-person/import boundary unless a versioned adapter change is proven. |
| `sw_property` | BP04 property, business, organisation and built-world records | Current BP04/BP33 adapters use this namespace and stable text entity IDs. Do not rename to `sw_world` or regenerate those IDs. |
| `sw_police` | BP05–BP10 police structure/personnel/units/resources/field operations; current BP15 case and BP16 investigation persistence interfaces | BP15/BP16 logical ownership remains theirs even where physical interfaces currently reside here. No schema rename without compatibility work. |
| `sw_comms` | BP11 calls, CAD, dispatch, communications and recovery work | BP11 does not own the BP12 incident master. |
| `sw_incident` | BP12 incident master, command, assessment, location and operational chronology | Targeted BP12 adapter inspection found this distinct namespace; preserve call/incident separation. |
| `sw_crime` | BP13 offence/classification and BP14 occurrence/hidden-truth creation boundary | Hidden truth remains BP14-owned and BP42-protected. |
| `sw_justice` | Candidate physical namespace for BP25–BP29 owner records | No direct qualified runtime references were found in the selected adapter inventory. Do not author its DDL until exact owner contracts are specified. |
| `sw_governance` | BP30 governance and delegated-authority interfaces | Current runtime calls these names; do not merge into an unproven generic institution store. |
| `sw_hr` | BP33 employment, requisition and roster interfaces; confirm BP06/BP07 boundaries object by object | Current runtime calls these names; BP03 remains canonical person owner and BP04 remains business/organisation owner. |
| `sw_social` | BP36 relationship assertions, household and membership history | Person references target BP03; relationship/household assertion lifecycle remains BP36-owned. |
| `sw_names` | BP38 shared SW-UNS naming registry and controlled functions | One global registry only; owner-specific typed identity links; no generic duplicate identity master. |
| `sw_runtime` | BP35 event work; BP37 clock/schedule; BP39 checkpoint/recovery execution | One shared runtime state, one clock, one event engine and one schedule authority. Do not rename to `sw_sim`. |
| `sw_auth` | BP42 principal, session, policy, grants, delegated authority and security audit | Current session/security adapters use this namespace; do not create a parallel `sw_security`. |
| `sw_player` | BP40 player identity binding and player-visible state | Player/person/career links remain typed references to owner records. |

This list is an evidence-based working baseline, not a claim that the final schema count is 16 or that every listed schema should be created in migration 0001. The 14-schema runtime inventory was selected from 27 database/store-named modules; BP12 follow-up added `sw_incident`; BP02 acceptance independently establishes `sw_geo`. A complete all-runtime-file SQL dependency scan and BP25–BP29/BP41/BP43/BP44 physical contract review remain required. Candidate namespaces are not DDL permission.

The logical owner matrix remains BP01–BP44. Physical namespace placement never transfers domain ownership. In particular, keep BP12 incident master separate from BP11 calls, BP36 relationship assertions separate from BP03 person identity, BP38 record envelopes in one location, BP42 security in one location, and BP35/BP37/BP39 execution contracts in one `sw_runtime` authority.



## 8A. Fresh migration bootstrap scope correction — supersedes the provisional 16-step list in §8

The 16-row sequence in §8 is a domain grouping sketch, not an approved migration order or permission to put every foundation object into 0001. The fresh baseline is now constrained as follows:

### Migration 0001 — minimum database bootstrap only

Migration 0001 may create only:
- the single source-controlled migration ledger in the agreed BP38-owned global namespace;
- the minimum database-operation measurement record required to record before/after size and migration outcome;
- the minimum NOLOGIN owner/group roles and schema ownership needed to protect the ledger and continue later migrations;
- narrowly scoped grants required for the migration verifier to read the ledger and for runtime roles to be denied all ledger mutation.

Migration 0001 must **not** create the universal entity registry, SW-UNS naming registry, BP02 geography, BP03 person/population tables, BP35 event envelope, BP37 clock, BP38 canonical record envelope, BP42 principal/session/grant catalogue, or placeholder domain schemas. Each of those objects belongs after its owning contract and dependency order have been reconciled. In particular, SW-UNS naming is installed only after BP02/BP03/BP04 owner identities, BP35/BP37 provenance, and BP42 authorization dependencies exist.

### Subsequent migration sequence

Migrations 0001–0003 are now the implemented fresh foundation: 0001 bootstrap/ledger/roles; 0002 SW-UNS storage and normalizer; 0003 controlled SW-UNS routines and transaction-bound preflight. SW-UNS owner contracts remain disabled until BP02, BP03 and BP04 owner tables and grants exist. Each domain migration from 0004 must be small and single-purpose, with an owner BP, exact object inventory, typed key/FK contract, dependencies, security grants, transaction/lock rules, preconditions, postconditions, checksum and disposable PostgreSQL acceptance. BP02 uses the same global ledger; there is no independent BP02 migration stream. Gameplay data remains separate from all schema migrations.

### Bootstrap readiness rule

Migrations 0001–0003 passed clean-install, exact-target-independent disposable validation, deterministic catalogue fingerprints, idempotent replay and forced rollback on PostgreSQL 18.7. They are not production-ready merely because disposable tests passed. Before production application, measure the exact SQL artifact size and live production database size, verify the exact project/branch/database identity, and obtain explicit approval for that specific write. A GitHub commit, read-only production probe or green unit test is not production-write approval.


## 14. Fresh foundation implementation status — 2026-12-19

The source-controlled fresh baseline currently consists of:

| Migration | Implemented scope | Current proof |
|---|---|---|
| 0001 | Core migration ledger, database-operation evidence and minimum owner/runtime/verifier roles | Disposable PostgreSQL 18.7 clean install, fingerprint, replay and rollback passed |
| 0002 | `sw_names` storage, ICU normalizer, `pg_trgm`, typed but disconnected owner contracts, namespace slots and verifier registry view | Disposable PostgreSQL 18.7 clean install and normalizer/trigram/ACL/append-only acceptance passed |
| 0003 | Controlled SW-UNS reservation/search/status routines, owner fail-closed validation, append-only name events and same-transaction generation preflight | Disposable PostgreSQL 18.7 routine acceptance, replay and forced 0004 rollback passed |

This is a deliberate staged exception to the earlier instruction that SW-UNS must wait for owner tables: its storage and routines are installed but **all owner contracts remain disconnected**, so no geography/person/business reservation can succeed until the owning BP tables and least-privilege row-lock grants are installed. It is not a universal entity registry and it does not import names or world entities.

The current fresh sequence is not a production schema yet. No production Neon migration, seed or import has been applied.
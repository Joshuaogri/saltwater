# Saltwater production database architecture — repository review

**Date:** 2026-12-19  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Status:** REVIEW IN PROGRESS — NOT APPROVED FOR MIGRATION  
**Authority:** SW-OPERATING-001; active BP-01–BP-44 master blueprint; BP-38 schema ownership; BP-39 persistence/recovery; BP-42 security; BP-43 verification; BP-44 change control.  
**Target:** Existing Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb` only.

## 1. Purpose and non-goals

This review evaluates the fresh-start design in `docs/database/SALTWATER-PRODUCTION-DATABASE-ARCHITECTURE-V1.md` against the repository's active specifications and current operating rules.

This is a new design baseline. It does not restore, replay, rename or reuse the removed historical SQL migrations or proposal files. Historical material may be consulted only to understand existing domain contracts and avoid losing approved behaviour.

This review does not authorise a Neon write, schema creation, migration, seed, import, branch creation, plan upgrade, Vercel operation or Render operation.

## 2. Repository authority confirmed

The repository confirms:

- The active blueprint is exactly BP-01–BP-44. The historical BP01–BP15 consolidation is not the active ownership model.
- The original 52-division source and 52→44 crosswalk remain preserved; structural mapping is not proof of semantic completeness.
- BP-38 owns physical schema and data-integrity architecture, while each domain BP owns its domain meaning and lifecycle.
- BP-39 owns persistence and recovery execution; BP-42 owns security policy; BP-43 owns test/evidence governance; BP-44 owns controlled change and activation.
- Saltwater is single-player. NPCs are coordinated by the one existing Simulation Director and the canonical BP37 clock. No second clock, scheduler, NPC engine, event queue or competing record store may be introduced.
- The 10,000 living-person cap includes police; the opening cohort is 9,000 civilians plus 500 police. At least 10,000 distinct businesses are required, but schema creation must not invent or import those records.
- BP02 geography is the spatial identity authority. BP03 owns people/population identity. BP04 owns built-world identity. Other domains reference these identities rather than creating copies.
- Production Neon writes require explicit approval for the specific operation after a measured artifact/import size in MB and a measured current database baseline.
- Only the existing Neon production branch is permitted. Validation uses disposable PostgreSQL, not another Neon branch.
- Vercel and Render are prohibited under the active operating rules.

## 3. Corrections required in Architecture v1

### R1 — BP12 incident ownership is placed in the wrong domain

Architecture v1 lists the incident master record under `sw_comms`. This conflicts with BP12, which owns the authoritative incident record, classification, command and lifecycle. BP11 owns calls, CAD, dispatch and communications and links to the BP12 incident; it must not own or duplicate that incident.

**Required correction:** Keep call intake, call events, CAD, dispatch and radio/communications records in `sw_comms`. Place the incident master, command, party/location/assignment references and incident timeline under a distinct BP12-owned incident namespace (proposed `sw_incident`) or an explicitly BP12-owned table group whose ownership is unambiguous. The design must specify the exact FK/link contract between a call and an incident, including duplicate reports and one-call-to-many/one-incident-to-many cardinality.

### R2 — BP36 social records are not explicitly enumerated

BP36 is an active division. It owns sourced relationship assertions, verification/dispute decisions, household records and household membership history, while BP03 owns person identity and BP38 owns physical schema. Architecture v1 mentions person/household records but does not explicitly enumerate the BP36 relationship assertion and append-only transition records in its canonical table inventory.

**Required correction:** Add the BP36-owned relationship assertion, successor/version or event history, verification/dispute decision, household and household-membership history tables to the schema catalogue. They must reference the one BP03 person identity, retain source/actor/tick provenance, and never infer guilt, shared knowledge, family status or population membership from a relationship.

### R3 — Generic entity registry must not create a second identity authority

Architecture v1 proposes registering every entity row in `sw_core.entity`. A generic registry can be useful for shared naming and references, but it must not become a second identity master or a polymorphic foreign-key substitute that PostgreSQL cannot enforce.

**Required correction:** Domain-owned primary keys and owner-specific foreign keys remain authoritative. The universal naming registry is a separately constrained name/alias reservation service required by SW-UNS-001; it must point to typed owner records through enforceable references or owner-controlled registration functions. Do not require a duplicate generic entity row for every record unless a specific cross-domain requirement proves it necessary and its referential-integrity behaviour is fully specified.

### R4 — Migration package sequence is too coarse for safe evolution

The 16 proposed migrations group too many unrelated entities and lifecycle contracts into large domain packages. This makes dependency review, partial-failure diagnosis, forward repair and criterion-level traceability unnecessarily difficult.

**Required correction:** Keep one fresh, contiguous migration sequence beginning at `0001`, but split it into small, logically bounded migrations. Each migration must have one clear purpose, declared dependencies, preconditions, postconditions, owner-BP mapping, checksum, transaction/locking behaviour and a disposable-PostgreSQL test. Do not choose the final version count until the table and dependency catalogue is complete.

### R5 — BP02 must use the same migration authority

Architecture v1's clean-start direction is correct, but its migration plan must explicitly replace the old independent BP02 migration stream. A second ledger or runner would create two schema authorities.

**Required correction:** All new schema changes, including BP02 tables and the BP02 identity bridge, use the single new global migration ledger and runner. BP02 geography source/package data is a separate, explicitly approved data-import operation—not SQL migration content. Import ordering and referential checks must be specified without a second schema ledger.

### R6 — Hidden-truth security requires an enforceable principal boundary

A separate concealed-truth table and a security-definer function are not sufficient by themselves. A database function cannot safely trust a caller-supplied player ID or a freely settable session variable. BP14 owns crime generation and concealed truth; BP15 owns case management; BP42 owns access policy; the exact standalone `bingo` command is the only player reveal trigger.

**Required correction:** Define the trusted application-to-database identity binding, authenticated session verification, case-selection binding, case-to-occurrence association, and the narrow reveal operation. The player/reporting/NPC roles must have no direct table access. The reveal operation must validate the authenticated player principal, exact command context and selected case, return only truth linked to that case, and write a metadata-only audit event in the same transaction. The secret value must not appear in logs, audit payloads, errors, reports, outbox events or NPC knowledge. The service must fail closed when identity or authorization cannot be verified.

### R7 — Single-player and NPC security roles must be minimal

Architecture v1 lists several database roles but does not yet define their exact grants, ownership, credential boundaries or role assumption rules.

**Required correction:** Produce a complete role/grant matrix. Distinguish migration owner, runtime service, player-facing service, NPC Director service, narrowly scoped reveal service and read-only diagnostics only where each is required by an existing implementation contract. No browser/player connection receives unrestricted SQL or table access. No NPC receives a human login/session. Runtime roles cannot own schemas, alter migrations, disable constraints or grant themselves privileges.

### R8 — BP35/BP37 must not be duplicated by persistence tables

BP35 already supplies the single Simulation Director and event engine. BP37 owns canonical simulation time and schedule semantics. BP38/BP39 persist and recover those records but must not introduce competing queues, clocks or schedulers.

**Required correction:** Identify which existing BP35/BP37 records are durable, which are derived projections, and how checkpoints/replay restore their state. Persist tick/event/schedule identifiers with idempotency and causal links; do not create a second scheduler, event engine or time authority. No database trigger, cron or background worker may advance game time while the player is absent or paused.

### R9 — BP39 recovery design needs measurable and tested procedures

Architecture v1 names manifests and Neon history but does not yet bind them to explicit recovery objectives, verified plan capabilities and restore acceptance evidence.

**Required correction:** Document the actual Neon plan's retention and restore capabilities as verified facts, not assumptions. Define recovery point/time objectives as decisions requiring user approval where not already specified. Include backup/export scope, encryption and access, integrity checks, schema/migration compatibility, restore sequence, restore validation and a no-overwrite-production test procedure. Do not claim an independent backup exists unless it is actually created and verified.

### R10 — BP41, BP43 and BP44 need explicit storage and lifecycle contracts

Inbox/notifications/reports, test evidence and configuration/change approvals have different owners and retention/security needs. Architecture v1 lists their tables but needs precise ownership and lifecycle boundaries.

**Required correction:** BP41 owns notification/report semantics and delivery lifecycle; BP43 owns test plans/runs/results/evidence references; BP44 owns decisions/change requests/approvals/configuration releases. BP38 supplies shared record integrity/provenance patterns, not duplicate domain records. Define immutable history, correction, retention, access, idempotency and links to source records.

### R11 — Data imports must remain separate from schema migrations

The schema must support BP02 geography, BP03 people, BP04 businesses/properties and police/institutional records without silently materialising them.

**Required correction:** Every import is a separately versioned data package with source fingerprint, row counts, referential preflight, deterministic idempotency/replay, tamper rejection, rollback/compensation plan, exact target identity, measured compressed/uncompressed artifact size and projected database growth. Schema migrations must never seed population, geography, business or police records.

### R12 — Indexes, extensions and partitioning must be evidence-led

The design correctly avoids speculative extensions and partitioning, but the final catalogue must justify each index and optional PostgreSQL extension against actual query patterns and representative volumes.

**Required correction:** Use native PostgreSQL types and constraints by default. Add extensions only for an approved requirement with provider availability and measured impact. Do not partition until measured volume/write rates justify it. Each index must map to a named query or integrity constraint and be tested against representative fixtures.

## 4. Domain ownership map — baseline to validate

| Blueprint | Database responsibility to preserve |
|---|---|
| BP01 | World identity, canon/configuration references and global invariants; no duplicate domain truth |
| BP02 | Canonical geography, address, parcel, road and topology identities |
| BP03 | Canonical person identity, population membership, residence, life and individual state |
| BP04 | Property, buildings, premises, businesses, organisations, facilities and built-world relationships |
| BP05 | Police institution, structure, rank/position catalogues and command architecture |
| BP06 | Personnel dossiers and service history, linked to BP03 people |
| BP07 | Career episodes and progression, linked to BP06 personnel |
| BP08 | Units, rosters, posts, attachments and deployments |
| BP09 | Police resources, inventory, custody, readiness and reservations |
| BP10 | Patrol observations, field activity and operational action records |
| BP11 | Calls, CAD, dispatch and communications; links to BP12 incidents |
| BP12 | Authoritative incident master, command and incident lifecycle |
| BP13 | Offence definitions and crime architecture |
| BP14 | Crime occurrence generation and concealed world truth |
| BP15 | Case master and case lifecycle |
| BP16–BP24 | Investigation, victims/witnesses, suspects/offenders, interviews, surveillance, intelligence, scenes, evidence and forensics |
| BP25–BP29 | Arrest/warrant, custody, legal process, courts/outcomes and corrections |
| BP30–BP34 | Governance, professional standards, training, HR and finance/procurement |
| BP35 | Existing shared simulation execution engine and event coordination |
| BP36 | Relationship assertions, verification/dispute history, households and memberships |
| BP37 | Canonical simulation clock and schedule semantics |
| BP38 | Physical schema standards, constraints, record integrity and migration authority |
| BP39 | Persistence, backup, checkpoint, restore and recovery execution |
| BP40 | Player interface state and text-first access references |
| BP41 | Inbox, notifications, reports and delivery lifecycle |
| BP42 | Principals, sessions, authorization, classification and security audit |
| BP43 | Test plans, executions, quality evidence and acceptance references |
| BP44 | Decisions, configuration, change approvals and release governance |

This is an ownership crosswalk, not yet a complete table inventory. Every table must be assigned one accountable owner and one authoritative lifecycle.

## 5. Non-negotiable architecture invariants

1. One Neon project, one production branch, one database target; no other Neon branches for Saltwater.
2. One fresh migration ledger and runner, beginning at `0001`; no old migration restoration or independent BP02 ledger.
3. GitHub `main` is the source authority; production writes remain gated by explicit operation approval and measured size.
4. One canonical person identity and one population ledger; 10,000 hard cap includes police and all roles.
5. One canonical BP02 spatial identity; no duplicate address/road/parcel systems.
6. One BP04 built-world identity per entity; business count is distinct business identity.
7. One BP35 Simulation Director and one BP37 clock; no offline progression.
8. No concealed truth access except the case-specific, exact-command, BP42-authorised player reveal.
9. Append-preserving corrections and source provenance for consequential records.
10. All cross-domain critical links use typed foreign keys; no unvalidated polymorphic references.
11. Schema migration and gameplay/data import are separate operations.
12. No secrets in source control, database narrative records, ordinary logs, player output or evidence exports.
13. Disposable PostgreSQL is the only schema-validation target before an explicitly approved production operation.
14. No Vercel or Render operation.

## 6. Required artefacts before Architecture v2 can be approved

- Complete BP01–BP44 requirement-to-table ownership matrix, using the original specifications and current division register/dashboard.
- Complete entity/table catalogue: table name, owner BP, purpose, primary key, columns, PostgreSQL types, nullability, defaults, unique/check/exclusion constraints, foreign keys, indexes, sensitivity, retention, write pattern and acceptance tests.
- Entity relationship diagram and cardinality catalogue, including temporal/effective-dated relationships.
- Full state-transition and transaction-boundary catalogue for all authoritative lifecycles.
- Complete database role/grant matrix and hidden-truth threat model.
- Migration dependency graph and migration-by-migration specification.
- Data-import manifest format and preflight/replay/rollback contract.
- Backup/recovery plan with verified Neon capabilities and measurable recovery tests.
- Query catalogue and evidence-based index plan.
- Disposable PostgreSQL acceptance plan mapped to BP43 criteria.
- GitHub Actions design: read-only parity detection on pushes; production application only behind an explicit approval gate; exact production identity guard; no Neon branch creation; no Vercel/Render use.

## 7. Review coverage and remaining work

The first review pass inspected selected original specifications; the second pass is now recorded in Sections 9–10. BP13–BP34 and S01–S52 plus cross-cutting/canon/governance mappings have been inspected, but the full 44-BP requirement-to-table matrix, crosswalk semantic closure and production schema disposition remain outstanding.

Therefore:
- Architecture v1 is **not approved**.
- The confirmed design issues are not yet an exhaustive table/column defect list.
- No final table count, schema count, migration count or production readiness claim is made.
- The next work is the read-only production reconciliation and the complete requirement-to-owner/table/interface/persistence matrix.

## 8. Production and change status

This review is documentation-only. No Neon SQL was executed for this review and no database state was changed. No production migration, seed, import, branch operation, plan upgrade, Vercel build/deployment or Render operation was performed.


---

## 9. Second review pass — BP13–BP34 and original 52-division crosswalk

**Review date:** 2026-12-19  
**Reviewed against:** current `main` versions of BP13–BP34 specifications, BP17–BP44 streamlined acceptance catalogue, BP15/BP16/BP17 detailed specifications, the 52-division source JSON, and the complete 52→44 crosswalk.

### 9.1 Review coverage and interpretation

The original BP13–BP34 specifications have now been inspected, including the detailed BP15, BP16 and BP17 specifications and the compact implementation specifications for BP18–BP34. The original 52-division crosswalk has also been inspected across S01–S52, together with X01–X10, C01–C09, P01–P10 and M01–M09.

The crosswalk records 168 source requirement IDs and 60 source test IDs (228 total) mapped to one or more BP destinations. That is **mapping coverage**, not proof that every requirement has been incorporated into the target specifications, assigned a single accountable owner, implemented, or verified. The crosswalk's own audit checklist still leaves several semantic controls unchecked, including incorporation into target specifications, primary ownership/interface resolution, and conflict review. Its top-level statement that all target specifications have been semantically reviewed at draft level must not be treated as closure of those unchecked controls.

The source JSON still identifies itself as `DRAFT_FOR_USER_REVIEW`. Its original wording remains the preserved source; the active 44-BP structure and its approval authority come from the master blueprint and SW-CANON-003. Do not silently promote the source JSON's draft metadata to approval.

### 9.2 Domain requirements that Architecture v1 does not model adequately

Architecture v1 is a useful high-level schema map, but its table list is not a complete lossless entity catalogue. The following are concrete omissions or underspecified contracts found by comparing it with the active specifications:

| BP | Required durable domain concepts to resolve in Architecture v2 | V1 issue |
|---|---|---|
| BP13 | Versioned native offence taxonomy, 29 crime categories, 8 non-crime categories, 196 selectable families, classification decisions and append-only reclassification lineage | V1 lists only `offence_definition`; it does not distinguish catalogue versioning and classification decision history. |
| BP14 | Occurrence identity, archetype/source version, fixed concealed truth, contextual/time-gated facts, alternative explanations and strict player/NPC knowledge projections | V1 names occurrence/truth but does not catalogue the time-gated contextual and source-bounded knowledge records or their transaction/security boundary. |
| BP15 | Case master/lifecycle, occurrence links, parties, case events, assignment and administrative snapshots, reviews, referrals, handovers and closure controls | V1 lists a thin case set; it omits multiple already-implemented administrative and owner-handoff records. |
| BP16 | Investigations, workstreams, leads, hypotheses/alternatives, tasks, requests, dispatch/progression, decisions, review, handover and typed BP17–BP27 owner-record references | V1 has no BP16 table group and does not describe the existing typed specialist owner-record persistence contracts. |
| BP17 | Case participants, role episodes, restricted contact points/preferences, availability, needs, risk/safeguarding, referrals/support episodes, liaison and correction history | V1 reduces this to victim/witness records; this is insufficient for the explicit 12-criterion catalogue and detailed specification. |
| BP18 | Case-specific POI/suspect/offender roles, involvement and allegation links, identity associations, role decisions, alternative/disputed assertions and source-version links | V1 reduces this to suspect records and does not preserve the specified independent role and confidence dimensions. |
| BP19 | Interview sessions, participants/roles, ordered turns, notices, derivative/translation records, disputes and source-turn lineage | V1 lists interview/event only; the specification requires transcript/derivative lineage and append-only corrections. |
| BP20 | Operation lifecycle, fictional authority/scope, registered source and availability, observation records with effective periods/limitations, links and summaries | V1 lists only surveillance operation. |
| BP21 | Intelligence reports, separate source-reliability and information-credibility evaluations, source links, analytical products/alternatives, dissemination and supersession/withdrawal history | V1 lists only intelligence record. |
| BP22 | Scene lifecycle, access events, search areas/progress, notes, recovery requests and source references | V1 lists scene/access only; search coverage and recovery handoff are not explicit. |
| BP23 | Exhibit registration/intake, custodian and location, transfer dispatch/accept/reject, condition, packaging/seal, forensic submission/return and quarantine history | V1 lists exhibit/custody event only; the acknowledged-transfer state machine and other custody facts are not explicit. |
| BP24 | Examination request, assignment, method, findings by type, limitations, quality review, report and addenda | V1 lists request/result but omits the distinct finding/review/report/addendum lifecycle. |
| BP25 | Separate arrest consideration/decision/execution, warrant draft/issue/refusal/variation/expiry, search authority/execution and BP23 seizure references | V1 lists warrant/arrest only; independent actions and outcomes are not enumerated. |
| BP26 | Custody episode/intake, receiving acknowledgement, facility/cell reference, welfare/contact events, transfer pending/accept/reject and release authority | V1 lists episode/event only; transfer acknowledgement and facility placement contracts are absent. |
| BP27 | Legal referral, NPC review outcome, charge reference, disclosure links to exact source versions, court filing and filing acknowledgement | V1 lists referral only and omits the distinct charge/disclosure/filing states. |
| BP28 | Proceeding, hearing, source-material treatment, verdict, court orders and sentence references | V1 lists hearing/order/outcome but not the material-treatment lifecycle and exact filing handoff. |
| BP29 | Sentence receipt, custodial admission acknowledgement, community supervision, completion and court-order-linked release execution | V1 lists correction episode/event but not the separate execution states. |
| BP30 | Governance decisions, independent execution grants, review/stay/remedy and downstream owner acknowledgements | V1 lists governance body/policy only; decision and review history are not fully represented. |
| BP31 | Standards matter, allegations, source links, screening/investigation/review, allegation-level findings and separate outcomes | V1 lists conduct case but not the separate allegation/finding/outcome lifecycles. |
| BP32 | Versioned course catalogue, enrolment, session attendance, completion, assessment, qualification award/expiry and honours referrals/decisions | V1 lists course/enrolment/progress but does not enumerate the full expanded Academy award and honours workflow. |
| BP33 | Employment and contract, civilian occupation/skills/specialisation, requisition/vacancy/hiring, individual roster, leave and verified attendance/payroll handoff | V1 lists employment/attendance/leave but omits the existing civilian employment/requisition/roster implementation contracts. |
| BP34 | Approved budgets, commitments/reservations, settlement/cancellation, balanced journal lines, payroll, procurement and supplier invoice lifecycle | V1 lists generic transaction and procurement request but does not enumerate the balanced journal and budget-commitment model. |

These are design requirements, not instructions to create one table for every bullet. Architecture v2 must normalize the concepts into a compact model while preserving each owner lifecycle and every required relationship. In-session-only modules must be explicitly classified as either (a) intentionally transient gameplay state, (b) a domain record that must be persisted for the approved long-term game, or (c) a deferred integration with a named BP38/BP39 persistence contract. Do not silently convert a compact module into a new independent persistence engine.

### 9.3 Ownership and physical-schema corrections

1. **BP12 incident ownership remains a blocking V1 defect.** V1 places `incident` and incident master tables in `sw_comms`. BP11 owns call intake/CAD/dispatch/communications; BP12 owns the incident master and command lifecycle. The physical namespace/table ownership must be corrected and the call-to-incident cardinality/association history defined.
2. **BP36 must be explicit.** It owns relationship assertions, verification/dispute history, households and membership history. It must not be omitted or hidden inside a generic people JSON payload. BP03 remains the person authority.
3. **BP35/BP37 physical co-location is not ownership transfer.** BP35 owns execution/causality; BP37 owns clock/calendar/schedule semantics. If tables are physically grouped, their table-level owner and writer contract must remain explicit.
4. **BP38/BP39 are not a universal JSON dump.** Domain-owned relational records remain authoritative. Shared record envelopes, provenance, correction, recovery and integrity metadata must not replace typed domain relationships.
5. **BP42 must protect every path.** The case-truth gate, participant contact data, interview/intelligence sources, evidence and report outputs require explicit field/resource-level policies and tests; UI hiding is not access control.
6. **BP41/BP43/BP44 must remain separate domains.** Notification delivery, acceptance evidence and configuration/change approval are not interchangeable generic audit records.

### 9.4 Critical repository and production-state contradictions

A read-only source audit found operational contradictions that must be resolved before any migration design can be called executable:

- `SW-OPERATING-001 §5C` and Architecture v1 specify a fresh, single global migration authority beginning at `0001`, with no independent BP02 ledger.
- The repository tree on current `main` does **not** contain `db/migrations/` or `db/domain-migrations/bp02/`; the GitHub Contents API returned 404 for both paths. However, `scripts/migrate.py`, `scripts/migrate_bp02.py` and several workflows still reference those paths.
- `docs/production/GITHUB_TO_NEON_SCHEMA_SYNCHRONISATION.md` still documents two automatic push-triggered production migration streams and explicitly says BP02 uses an independent ledger. This conflicts with §5C's single-ledger rule and the production approval gate.
- `.github/workflows/neon-bp02-schema-sync.yml` has a `push` trigger and directly invokes the BP02 runner with `--apply`; this is not an explicit per-operation production approval gate. Its source also assumes the missing `db/domain-migrations/bp02/` directory.
- `.github/workflows/neon-production-migrations.yml` is manual-only but is a BP04-specific historical release workflow; it invokes the global runner and refers to a separate legacy release sequence. It must not be mistaken for the approved fresh-start global workflow.
- `docs/production/PRODUCTION_MIGRATION_RECONCILIATION_2026-12-19.md` claims 117 global migration files (0001–0117), while the current GitHub tree and Contents API do not expose `db/migrations/`. The same report describes a production global ledger containing only versions 1 and 2, a separate BP02 ledger through version 3, and a live schema with 115 `sw_property` tables plus runtime objects. These facts require a fresh, read-only repository-to-production reconciliation; they cannot be reconciled by relying on the document text alone.
- The production synchronization document reports the global schema fingerprint is already drifted. Therefore no pending migration may be inferred safe from a migration number or object-name check.
- Architecture v1's claim that `public` remains empty and all application objects reside in its proposed 15-schema layout is not yet proven against the documented current production inventory.

**Required response:** freeze migration execution; do not repair the mismatch by recreating old files, fabricating ledger rows, running either existing runner, applying a migration, or using another Neon branch. First establish the exact current `main` tree and the exact read-only production catalogue/ledger, then produce a reviewed disposition for every existing object and every missing/untracked migration. The fresh architecture must explicitly say whether it is a clean target design to be introduced by a separately approved migration plan or a migration of the actual existing production schema. It cannot claim both.

### 9.5 BP13–BP34 review conclusions

- BP13/BP14/BP15 separation is mandatory: classification is not occurrence truth; occurrence truth is not case administration; the case-specific exact-command reveal remains isolated.
- BP16 is a substantial investigative-work domain and must not disappear into generic case JSON or be merged into BP15.
- BP17/BP18 participant roles are independent, case-scoped and historised; neither creates people or establishes guilt.
- BP19–BP24 retain their distinct source and lifecycle records. Intelligence is not evidence; surveillance observation is not exhibit custody; scene recovery is not exhibit registration; forensic interpretation is not raw result.
- BP25–BP29 are separate arrest/search, custody, legal, court and sentence-execution authorities. Their handoffs require explicit acknowledgements and typed source references.
- BP30/BP31/BP32/BP33/BP34 are separate governance, standards, training, employment and finance owners. Approval, finding, qualification, employment/attendance and accounting are not interchangeable states.
- The compact/in-session implementation status in several BP specifications is not itself a decision to discard the domain from the long-term database. Architecture v2 must document persistence scope and recovery expectations per criterion and owner.

### 9.6 Updated review status

| Review area | Result |
|---|---|
| BP13–BP34 specification inspection | Completed for this review pass |
| Detailed BP15/BP16/BP17 ownership review | Inspected |
| 52 source division mappings S01–S52 | Inspected |
| Cross-cutting rules X01–X10 | Inspected |
| Canon/principles/governance fields C/P/M | Inspected |
| Crosswalk semantic incorporation and ownership audit | Complete at specification-draft level per whole-blueprint semantic audit §17; crosswalk checklist reconciled on 2026-12-19 |
| BP01–BP44 requirement-to-table matrix | Not yet produced |
| Full table/column/type/constraint/index catalogue | Not yet produced |
| Current production schema-to-repository reconciliation | Blocked by conflicting source documentation and missing migration paths |
| Architecture v2 approval | Not approved |
| New migrations / production writes | Not started; not authorised |

## 10. Next required design work

1. Reconcile the live production catalogue and migration ledger read-only against the exact current GitHub tree, using only the existing production branch and no writes.
2. Build criterion-to-code-to-test-to-evidence traceability from the active BP01–BP44 catalogues; the 52→44 source semantic audit is complete at specification-draft level and must not be repeated without new contradictory evidence.
3. Define the durable/transient/deferred persistence decision for every criterion, particularly BP19–BP34 compact modules and BP35/BP37 shared runtime state.
4. Produce the complete relational entity and column catalogue, including typed FK/cardinality, state transitions, transaction boundaries, sensitivity, retention, index/query justification and tests.
5. Replace the coarse 16-migration proposal only after the complete catalogue and actual production disposition are settled. Do not create or apply migrations during this review.


## 11. Live production reconciliation — read-only result

**Checked:** 2026-12-19, against the exact production target only.  
**Project/branch identity:** verified by Neon project and branch metadata, then independently verified inside PostgreSQL using `current_database()`, `current_setting('neon.project_id')` and `current_setting('neon.branch_id')`.

| Field | Live result |
|---|---|
| Project | `Saltwater` / `misty-breeze-20463094` |
| Branch | `production` / `br-still-cloud-bdvaw8u4` |
| Database | `neondb` |
| PostgreSQL | 18.7 |
| `pg_database_size(current_database())` | 10,903,552 bytes = 10.904 decimal MB |
| User schemas | `public` only |
| User tables/partitioned tables | 0 |
| User views/materialized views | 0 |
| User sequences | 0 |
| User routines | 0 |
| `sw_ops.schema_migration` | absent |
| `sw_geo.bp02_schema_migration` | absent |
| `sw_property.import_dataset` | absent |
| `sw_runtime.bp02_identity_map` | absent |

Neon's branch metadata separately reported `logical_size=49,307,648` bytes. This is a different provider metric from PostgreSQL's measured `pg_database_size`; do not substitute one for the other or describe the difference as unexplained database growth. The project metadata reports a 21,600-second (six-hour) history-retention setting. This is a provider setting, not evidence of an independently created backup or a completed restore test.

The read-only `describe_branch` response also showed only the `public` schema. The direct catalogue queries independently returned only `public` and zero user relations/routines. The direct SQL identity query returned the exact expected project, branch and database identifiers.

### 11.1 Reconciliation against conflicting repository documents

The live production result does **not** match the current text in:
- `docs/production/GITHUB_TO_NEON_SCHEMA_SYNCHRONISATION.md`, which describes applied global and BP02 migration ledgers and an existing runtime identity map.
- `docs/production/PRODUCTION_MIGRATION_RECONCILIATION_2026-12-19.md`, which describes global ledger versions 1–2, BP02 versions 1–3, 115 `sw_property` tables, runtime objects and 4,914 BP02 identity mappings.
- The migration workflows and scripts that expect those ledgers and migration directories.

The current `main` tree also lacks both `db/migrations/` and `db/domain-migrations/bp02/` (GitHub Contents API returned 404 for each). Thus the live database and current repository source do not substantiate the prior reconciliation document's claimed applied objects. Those documents are historical/inconsistent records until corrected through an evidence-backed reconciliation; do not use their stated ledger versions or table counts as current production facts.

### 11.2 Safe conclusion

The current production database is an empty application-schema baseline: it contains only PostgreSQL's `public` schema with no user relations or routines, and no global or BP02 migration ledger. The measured PostgreSQL database size is 10.904 MB. No production write was performed in this audit.

This supports designing a fresh schema baseline, but it does **not** approve one. Before any future write, the repository must first remove or disable conflicting automatic migration paths, establish one migration source/ledger/runner beginning at 0001, complete the full table/column and ownership catalogue, validate it against disposable PostgreSQL, measure the exact migration artifact size, and obtain the user's explicit approval for that specific production operation. The BP02 source geography package remains a separate data-import operation requiring its own size report and approval.

## 12. Updated next steps

1. Correct the stale production synchronization and migration-reconciliation documents using the live evidence above; preserve their previous claims as dated historical notes rather than silently deleting audit history.
2. Reconcile/disable the obsolete push-triggered production migration workflows and broken legacy runner paths. Do not trigger them and do not apply anything to Neon.
3. Finish the complete BP01–BP44 requirement-to-owner/table/interface/persistence matrix and resolve the unchecked 52→44 semantic audit controls.
4. Produce Architecture v2's full relational table/column/constraint/FK/state/permission/retention/query/test catalogue and a dependency-ordered fresh migration specification.
5. Validate the design and migration set only in disposable PostgreSQL. Production remains unchanged until a separate, explicitly approved write operation.


## 13. Audit-status correction — whole-blueprint semantic audit closeout

A further read of the complete current `SALTWATER-WHOLE-BLUEPRINT-SEMANTIC-AUDIT.md` established that its §17 final integrated disposition is **SPECIFICATION AUDIT COMPLETE**. It confirms all 52 source divisions, 168 source requirements, 60 source tests, 228 source IDs, 44 target divisions and 44 target specification files were reviewed; findings A18–A22 were corrected/verified; and no further semantic omission, invalid target reference, obsolete canon statement or competing authoritative owner remained in the integrated scan.

Accordingly, this architecture review's earlier wording that the crosswalk semantic incorporation/ownership audit remained open was too broad and is corrected here. The crosswalk checklist was reconciled to the final audit on 2026-12-19. The correct remaining gap is **criterion-to-code-to-test-to-evidence reconciliation**, plus the database-specific physical catalogue and runtime compatibility work. Specification-draft semantic completion does not approve each BP design, establish implementation, pass acceptance, or prove production persistence.

The BP01–BP44 database ownership/persistence matrix is now committed as `docs/database/SALTWATER-BP01-44-DATABASE-OWNERSHIP-PERSISTENCE-MATRIX-V1.md`. It is a first-pass logical matrix, not an approved physical schema. The next task is criterion-level mapping followed by application SQL/runtime compatibility inspection.


## 14. Criterion traceability and runtime persistence review — BP17–BP44

The first-pass BP17–BP44 criterion-to-database traceability register is committed at `docs/database/SALTWATER-BP17-44-CRITERION-DATABASE-TRACEABILITY-V1.md`. It preserves all 299 formal criterion IDs and titles from the canonical catalogue and provides first-pass owner/logical-record/persistence mapping. Candidate test assertion locators and runtime persistence findings have been added for BP17–BP44. The register explicitly distinguishes source inspection from executed tests; no criteria were marked passed.

The review found important differences between logical persistence requirements and current runtime implementations:

- BP17 has typed encode/decode round-trip coverage but no inspected BP17 PostgreSQL persistence adapter.
- BP21–BP24 owning runtime modules/tests do not demonstrate durable BP38 save/restore.
- BP25–BP28 have no persistence adapters in the inspected runtime modules.
- BP29–BP32 have no BP38-backed recovery adapters in the inspected runtime modules; BP33 has partial PostgreSQL support for civilian employment/rosters, BP34 has no persistence adapter.
- BP35 has a PostgreSQL event-work store expecting `sw_runtime.claim_due_event_work()`.
- BP36 has substantive PostgreSQL relationship/household/membership writers under `sw_social` and BP39 restore validation.
- BP37 has a PostgreSQL schedule store expecting `sw_runtime` functions; BP38 has `sw_core.canonical_record` and `canonical_record_event` dependencies; BP39 has checkpoint/domain-manifest/recovery function dependencies; BP40 reads `sw_player.identity_binding` and `sw_police.career_episode`.
- BP41 is in-memory for notification/report service and mailbox production durability is disabled; BP42 has a PostgreSQL audit sink but not proven durable policy/grant storage; BP43 is an evidence contract; BP44 is in-memory.

These findings are scoped to the exact owning modules/tests inspected, not a complete repository-wide caller/writer proof. Cross-domain callers and all SQL acceptance scripts still require reconciliation. They are not grounds to declare those BPs failed or complete. They identify required persistence interfaces and unverified criteria.

**Immediate Architecture v2 implication:** the table/function catalogue must be derived from actual runtime SQL dependencies and the active criteria, not merely the conceptual domain names. It must include the exact dependencies expected by BP35–BP40 and the BP36/BP33 adapters where retained, or document an approved compatibility/refactoring path. It must also resolve durable persistence for the specialist domains BP17–BP34 and BP41/BP44 without creating parallel stores. Live production currently has none of these application schemas/functions.

No test suites were executed as part of this static review. No Neon writes, Vercel builds/deployments or Render operations were performed.


## 15. Expanded source denominator and runtime SQL inventory

Additional criterion/source inventories are now committed:

- `docs/database/SALTWATER-BP01-05-CRITERION-DATABASE-TRACEABILITY-V1.md`: all **232** formal BP01–BP05 criteria extracted and verified (47 + 37 + 51 + 48 + 49).
- `docs/database/SALTWATER-BP06-16-ACCEPTANCE-SOURCE-INVENTORY-V1.md`: preserves the actual source types for BP06–BP16. BP06–BP11 contain 382 numbered scenarios (30 + 44 + 40 + 58 + 90 + 120), which are not formal criterion denominators. BP12 and BP15 do not expose separate formal criterion denominators in their current specs; BP13 has a 10-row criterion-to-test reconciliation; BP14's 48-test suite and 1,600/1,960 scenario catalogues are not criteria; BP16 has 120 formal INV-AT criteria.
- `docs/database/SALTWATER-BP16-CRITERION-DATABASE-TRACEABILITY-V1.md`: all **120** INV-AT criteria mapped to logical record families. BP16's current specification contains conflicting disposition snapshots (91 PASS/20 PARTIAL/9 N-A versus 65 PASS/31 PARTIAL/24 BLOCKED); the BP43 register must resolve this before status claims.
- `docs/database/SALTWATER-RUNTIME-POSTGRESQL-DEPENDENCY-INVENTORY-V1.md`: runtime SQL dependencies extracted from 27 PostgreSQL/store/recovery/persistence-named runtime modules, plus the separately inspected event/scheduling modules. The references span **13 schema namespaces**.

Across the explicit formal catalogues currently normalized here, 651 IDs are present: 232 (BP01–BP05) + 120 (BP16) + 299 (BP17–BP44). This is not a complete project criterion denominator because BP06–BP15 still require their original source-specific normalization and must not be inferred from the 382 scenario IDs.

### 15.1 DDL source gap confirmed

A fresh current-tree inventory found 217 `.sql` files, but the `db/` tree contains only `db/benchmarks/` and `db/seed/`; there are no `db/migrations/`, `db/domain-migrations/` or `db/proposals/` files/directories. The test SQL files are fixtures/acceptance scripts, not a production migration stream. The runtime dependency inventory records the exact qualified SQL object references and owner mapping.

This confirms that Architecture v2 cannot simply select and apply a current migration directory. It must create a new complete DDL specification and new migration sequence from the active BP ownership/criteria plus verified runtime contracts. Historical proposal/migration files must not be restored as the new baseline. Test/benchmark SQL must not be treated as migration DDL.

### 15.2 Architecture v2 readiness

The design work now has:
- a first-pass BP01–BP44 logical ownership/persistence matrix;
- full BP01–BP05 formal criterion rows;
- full BP16 formal criterion rows;
- full BP17–BP44 formal criterion rows and candidate assertion locators;
- BP06–BP16 scenario/denominator source inventory;
- a 13-schema runtime SQL dependency inventory;
- live production Neon baseline evidence.

Still outstanding before Architecture v2 can be approved:
1. Normalize BP06–BP15 original acceptance sources without converting scenario counts into criteria.
2. Reconcile BP16's conflicting BP43 dispositions.
3. Finish exact assertion mapping and execution evidence for the 651 normalized formal criteria, including all remaining candidate locators marked unverified.
4. Search the remaining runtime modules for SQL dependencies not covered by the 27 database/store-named modules.
5. Classify all 217 SQL files by role and reconcile each relevant test/fixture with its actual DDL dependencies.
6. Specify every table/column/type/nullability/PK/FK/unique/check/exclusion/index, function signature, grant and transaction/idempotency boundary.
7. Validate the complete fresh migration set in disposable PostgreSQL, then report its measured artifact size and current production database baseline before seeking approval for any production write.

No production Neon write, Vercel build/deployment or Render operation was performed.


## 16. Architecture V1 namespace mismatch confirmed

A direct comparison of the 15-schema map in Architecture V1 against the 27-module runtime SQL dependency inventory found material naming/placement conflicts. V1 proposes `sw_world`, `sw_institution`, `sw_sim`, `sw_records`, `sw_security`; current runtime adapters instead call `sw_property`, `sw_hr`/`sw_governance`, `sw_runtime`, `sw_core`, `sw_auth`. Current runtime also uses `sw_social` and `sw_names`, which V1 folds into other namespaces. Case/investigation APIs currently live in `sw_police` despite BP15/BP16 being distinct domain owners. BP12 incident master ownership also needs explicit separation from BP11 communications records.

The evidence-backed comparison and required resolutions are recorded in `docs/database/SALTWATER-SCHEMA-NAMESPACE-RECONCILIATION-V1.md`. Conclusion: **Architecture V1 must not be translated directly into DDL.** Preserve current runtime contracts by default; only rename/move an object when a concrete acceptance/ownership reason and an explicit compatibility plan justify it. There must be exactly one canonical record store, one event engine, one schedule/clock authority, one security authority and one naming service.

This is a design finding, not a production defect: live Neon has no application schemas/tables, so no live objects were renamed or migrated. Architecture v2 remains not approved.


## 17. Priority PostgreSQL contract details extracted

The following priority object contracts have now been extracted from runtime SQL statements and documented in `docs/database/SALTWATER-RUNTIME-POSTGRESQL-CONTRACT-DETAILS-V1.md`:

- BP38 canonical record envelope and append-only event columns in `sw_core`.
- BP35 event-work submission/claim/finish function arguments and event row shape in `sw_runtime`.
- BP37 schedule create/claim/release/finish function arguments and schedule row shape.
- BP39 checkpoint/domain-manifest and event-claim recovery function contracts.
- BP42 principal, policy-version, session and security-audit persistence columns in `sw_auth`.
- BP15 case record/event fields and atomic case lifecycle writer functions in `sw_police`.
- BP16 investigation snapshot/activity writer contracts and BP02 location resolution.
- BP36 relationship/household/membership insert/version/event columns in `sw_social`.

This is a source-derived contract inventory, not DDL. Exact PostgreSQL types, return signatures, constraints, foreign keys, grants, indexes and function bodies still require full reconciliation with acceptance SQL and owner specifications. The priority contract document does not claim these objects exist in production.


## 18. BP12–BP15 acceptance normalisation and runtime inventory correction

The original BP12–BP15 sources have now been normalised in `docs/database/SALTWATER-BP12-15-ACCEPTANCE-DATABASE-TRACEABILITY-V1.md` without fabricating a unified criterion denominator:
- BP12 has six completion outcomes and focused integration acceptance, but no separately numbered formal criterion list.
- BP13 has ten criterion-to-test outcome rows.
- BP14 is suite/catalogue based; the 1,600/1,960 archetype counts are data sizes, not criteria.
- BP15 is narrative and focused-test based; no separately numbered formal criterion list.

The selected BP12 tests inspected include 73 functions across seven files; two additional BP12 test files remain uncounted. BP13 has 14 functions in the two primary inspected files, BP14 has 41 across its expansion/base/realism files, and BP15 has 33 across its case domain/player command/PostgreSQL port files. These are selected-file inventories, not total blueprint acceptance denominators.

The BP12 runtime follow-up found `sw_incident`, which was omitted from the original filename-selected runtime scan. Known runtime namespace count is now **14**, not 13. The dependency inventory, namespace reconciliation and BP06–BP16 source inventory have been updated. The full runtime tree SQL scan remains open; 14 is not claimed as the final count.

No production Neon operation or migration was performed.


## 19. BP06–BP11 scenario database traceability audit

The 382 native scenario IDs across BP06–BP11 have been indexed in `docs/database/SALTWATER-BP06-11-SCENARIO-DATABASE-TRACEABILITY-INDEX-V1.md`. Existing row-level traceability matrices were located for BP06, BP07, BP08, BP10 and BP11. The active BP09 Police Resources specification has 58 RES scenarios but no dedicated row-by-row evidence matrix in the current tree. Its current resource lifecycle acceptance SQL references 63 unique `sw_police` objects, and focused test files cover the resource reader, lifecycle-chain dependencies and substitute approvals. This is substantial evidence, but it does not prove all 58 RES scenarios individually.

BP09 is therefore the next bounded traceability gap: build the RES-001–058 row-level matrix from the original scenario wording and exact assertions, without treating broad SQL fixture presence as a blanket pass. The historical `BP09-consolidated-reconciliation-2026-12-01.md` concerns the former crime-generation BP09 and is explicitly superseded; it is not valid evidence for current Police Resources BP09.

No test was re-run and no production database operation was performed in this audit.


## 20. BP16 historical disposition conflict resolved

Directly counted the 120 BP43 evidence-register rows and verified the independent BP16 reconciliation/test contract. The canonical historical disposition is **93 PASS, 18 PARTIAL, 9 NOT APPLICABLE, 0 BLOCKED**. The stale 91/20/9 and 65/31/24 summary snapshots have been corrected in the BP16 specification, BP43 evidence register and BP06–BP16 source inventory. The active compact release gate remains **21/30 PASS, 9/30 PARTIAL**; historical 120-ID dispositions do not replace it. No PARTIAL or NOT APPLICABLE item was promoted to PASS.


## 21. BP09 RES assertion evidence audit

The candidate RES-001–058 mapping now has a source-level assertion assessment. Current integrated disposable run 48163029238 has successful steps for BP09 resource inventory/readiness, BP08 readiness degradation from unserviceable BP09 assets, and the BP09 consolidated schema-object gate. The consolidated gate verifies required object/function presence and selected structural controls; it does not exercise all lifecycle functions or all 58 scenarios.

The resource-readiness SQL checks the opening 527-asset/500-allocation baseline and seven unit readiness projections. The BP08/BP09 degradation SQL directly proves readiness falls when a required allocated resource becomes unserviceable. Reservation SQL contains detailed behavioural assertions (idempotency, overlap rejection, reservation lock, rollback, fulfilment, expiry and append-only history), but this audit did not independently locate a completed run ID for its dedicated workflow. Substitute approval and lifecycle-chain coverage are source-contract tests only in the inspected evidence.

No blanket 58-scenario pass count is claimed, and the existing BP09 COMPLETE decision under §23G is unchanged. No production database operation was performed.


## 22. BP09 historical writer-source availability

A fresh recursive inspection of GitHub `main` found zero files under `db/proposals/`. This includes the BP09 writer SQL paths still referenced by `.github/workflows/pkg001-disposable-postgres.yml` and by source-contract tests. The current tree retains the BP09 scenario specification, resource readiness reader, reservation and lifecycle acceptance SQL, workflow text and test source—but not the historical writer definitions.

This changes the status of the supplemental writer-interface audit: exact historical function signatures, PostgreSQL argument/result types, internal lock order and transaction implementation cannot be recovered from the current tree. The acceptance SQL identifies expected writer names and observable behaviours, not full definitions. The successful 2026-12-08 disposable run remains historical evidence of the code that existed and ran at that time; it does not establish that those SQL source files remain present today or that the fresh production schema has been installed.

No deleted proposal chain was restored. The BP09 completion verdict under §23G is preserved at its historical accepted boundary, while the separate fresh database build must recreate required BP09 writers in the new 0001-based migration architecture. Those writers must be newly specified from original BP09 requirements, surviving acceptance SQL, runtime call sites and cross-blueprint ownership/authority contracts. Missing details are not to be guessed. The old proposal-invoking workflow also requires later reconciliation with the fresh migration workflow; it was not triggered or modified in this audit.

No production Neon write, Vercel operation or Render operation occurred.


## 23. BP09 fresh writer specification draft

Created `docs/database/SALTWATER-BP09-FRESH-WRITER-SPECIFICATION-V1.md` from the surviving BP09 specification, officer-facing PostgreSQL reader, lifecycle/reservation acceptance SQL, and BP30/BP37/BP42 ownership contracts. It inventories all 49 writer/function names exposed by the surviving lifecycle structural gate and groups them into domain transitions. The reservation fixture's observed 11-argument call and event-return behaviour are recorded without claiming exact PostgreSQL types. The document distinguishes observed, required and unresolved contracts; it explicitly leaves signatures, result types, locks, transaction boundaries, grants and FK targets open where current `main` does not prove them.

This is a source-derived design draft, not DDL or migration-ready. It does not restore historical proposal files, reopen BP09's historical completion verdict, trigger the stale proposal workflow, or authorize production writes. The fresh 0001-based migration design still depends on Architecture v2 and exact per-writer decisions.


## 24. BP09 authority, principal and tick contract draft

The BP09 fresh writer specification now contains a proposed, operation-specific BP42 action vocabulary and resource scopes for all 49 surviving writer/function names; a separate proposed BP30 authority action/scope map for restricted transitions; and a BP42 principal-binding model distinguishing officer principals, player accounts, NPC Director service principals, system workers and test principals. It is grounded in the current `PrincipalKind`/`VerifiedSession`/`AuthorizationService` contracts, the BP30 `decision_authorises` and `decision_execution_authorises` resolvers, and BP37's canonical kernel tick/pause rules.

These identifiers are proposed and not active grants or configured BP30 decisions. The existing BP09 reader is not proof of a writer integration. The draft expressly keeps BP42 security-time session expiry separate from BP37 game time, requires trusted current tick and principal derivation, and leaves BP44 action-catalogue approval, exact BP30 decision requirements, NPC delegation adapter, owner membership interfaces and per-writer acceptance open. No runtime, policy, migration or production change was made.


## 23. BP09 personnel and unit-eligibility interface audit

The fresh BP09 writer specification now records a source-level reconciliation of BP06 and BP08 interfaces. The current runtime contains a reusable BP06 `PostgresPersonnelReferenceVerifier` and `PostgresOfficerSessionVerifier` in `runtime/postgres_security.py`; both bind officer eligibility to the persisted session and the BP06 `sw_police.personnel_service_current` view, requiring active sworn-officer service. This is an existing interface to reuse, not evidence that the relation is installed in current production.

BP08's `runtime/bp08_roster_scheduler.py` contains executable tick-based roster eligibility and controlled assignment behaviour. It uses `unit_command_roles_at_tick`, `roster_slot_npc_candidates_at_tick`, `roster_slot_eligibility_at_tick`, active BP06 personnel and active NPC career episodes, then fills only existing vacancies through the BP08 assignment writer. The runtime tree does not expose a standalone general-purpose BP08 membership/custodian adapter for BP09. The BP07 dependency contract names `unit_membership` and `unit_roster_at_tick`, but its historical SQL sources are absent from current main.

Therefore BP09 shall reuse the BP06 verifier for officer-specific operations and must not copy personnel logic. BP08 must designate a reusable authoritative membership/custodian interface before BP09 DDL; roster eligibility, membership, assignment and command authority must remain distinct. Actor pathways remain operation-specific: stock receipt, system-originated events, external parties and civilian actors must not be forced through an officer-only verifier. The exact BP08 contract, operation-specific BP09 actor policy and BP32 qualification integration remain open. See `SALTWATER-BP09-FRESH-WRITER-SPECIFICATION-V1.md` §§11.1–11.5.

**Disposition:** BP06 interface reuse is evidenced; BP08 general membership adapter is not evidenced; BP09 remains not migration-ready. No production schema change or deployment is implied.


## 24. BP09 BP32 qualification and BP04 facility ownership reconciliation

The fresh BP09 writer specification §§12.1–12.5 now records the source-derived cross-domain boundaries.

BP32's runtime separates course completion, assessment and qualification award. A valid award requires a passing assessment, exact qualification/course version, authority and issuer references, and validity evaluated against the simulation tick. Suspension, revocation and reinstatement are distinct attributed transitions. BP32's active specification states BP06 owns the personnel qualification register and BP32 supplies award evidence; the expanded Academy does not claim durable production persistence. The surviving BP06 qualification acceptance SQL describes the intended BP30 approval → BP32 definition/assessment/award → BP06 publication/current-qualification projection chain, including rejection of caller-invented award strings, expiry and revocation. This is the target contract, not proof of currently installed production SQL.

Accordingly, BP09 specialist maintenance/inspection/calibration operations must consume BP06's current verified qualification interface at the trusted BP37 tick when the approved task policy requires it. BP09 must not infer competence from rank, job title, course completion or unit membership, nor issue/revoke qualifications. BP08 unit capability readiness and BP11 selected-crew task qualification remain separate owner decisions.

BP04 owns canonical facility identity, owner/operator relationships, facility service profiles and time-sensitive operational availability/event history. Surviving acceptance SQL distinguishes declared service capacity from observed operational capacity and verifies append-only service events. BP09 may record resource use at a referenced BP04 facility/service, but must not create duplicate facilities, change BP04 availability/capacity, or mutate BP04 event history. Where a resource operation depends on a facility being operational, BP09 must consume the BP04 effective-tick operational-state projection; unknown availability cannot be silently treated as available.

**Remaining blockers:** fresh BP06 current-qualification reader and BP04 facility/service operational-state reader contracts must be specified for the new 0001-based schema. Exact historical SQL definitions remain absent and are not restored. BP09 remains not migration-ready. No production schema write or deployment is implied.


## 25. BP09 BP06/BP04 owner-reader contracts specified

The BP09 fresh writer specification §13 now defines the minimum logical contracts required from BP06's current verified qualification projection and BP04's facility/service operational-state projection. These are owner-facing semantic contracts, not physical SQL signatures or claims of installation.

The BP06 contract requires an exact personnel + qualification reference/version lookup at the trusted BP37 tick, with BP32-backed verification, award provenance, effective/expiry state, and suspension/revocation/reinstatement semantics. Expiry remains inclusive through the valid-to tick. Missing, unverified, ambiguous, stale or unavailable owner state is ineligible. BP09 calls the reader only where the approved task policy requires that qualification; it does not own or duplicate the qualification register.

The BP04 contract resolves canonical facility/service relationship, declared profile separately from actual observed availability/capacity, temporary closure, schedule context, actual-state provenance and effective/recorded event timing. The existing BP04 acceptance source establishes that a newly profiled service remains actually unknown until observed, even if declared active/available; suspension/restoration and actual capacity changes are event-derived, and actual capacity does not overwrite declared capacity. BP09 may reference these records but cannot mutate BP04's identity, service profile or event history. Unknown/stale/unavailable state fails closed only where the relevant BP09 operation requires actual facility availability.

Both contracts are bound to one trusted BP37 tick and BP42 principal/action/resource/purpose context. They require fail-closed owner lookups, field-level disclosure, pause/absence mutation freeze and a transaction/serialization design that prevents stale eligibility between check and commit. The specification records 21 proposed acceptance cases covering qualification evidence and time boundaries, facility unknown/closure/restoration/capacity/schedule semantics, and BP37/BP42 execution boundaries. These are proposed requirements, not executed passes.

**Remaining blockers:** physical BP06 and BP04 reader interfaces; BP08 reusable unit membership/custodian reader; exact BP05/BP09 task-to-qualification mapping; BP30/BP42 action and actor policy; and fresh-schema concurrency, grants, redaction and audit implementation. BP09 remains **not migration-ready**. No DDL, workflow run, production Neon write, import, Vercel operation or Render operation was performed.


## 26. BP09 BP08 unit-membership reader contract specified

BP09 fresh writer specification §14 now defines the narrow BP08 membership verification contract needed for unit-scoped resource allocation, issue/return, transfer and external-loan workflows.

The ownership boundary is explicit: BP08 owns personnel-to-unit membership, posting, attachment, command-role and deployment relationships; BP09 owns asset custody, issue/return, reservation and allocation. Membership does not prove roster assignment, command authority, deployment or custody. An external borrower need not be a police unit member; the accountable police issuer/custodian must satisfy the applicable BP08/BP09 checks.

The existing protected unit_roster_at_tick(session_id, unit_id, tick) is not assumed to be a suitable BP09 internal predicate. Its acceptance source demonstrates a BP42-protected officer-facing roster listing with deny precedence, current-tick and effective-interval filters, and no direct game-role access to the membership table. The full row contract and narrow transaction-internal predicate are not established by the surviving source. BP09 must not guess its result shape or bypass its authorization boundary.

The fresh logical membership result covers primary/secondary/temporary attachment type, effective interval, host/home distinction, relationship-purpose eligibility, BP06 service eligibility, BP08 unit state, provenance and version token. Fifteen proposed acceptance cases cover membership types, expired/ended attachments, inactive personnel/units, ambiguity, authorization, stale ticks, concurrent changes, external loans and transfers. These are proposed requirements, not executed passes.

**Remaining blockers:** implement the narrow BP08 owner reader and relationship-purpose policy; finish BP05/BP30/BP42 authority and actor semantics; define BP09 custody transaction and cross-owner serialization; then implement and run the fresh-schema acceptance cases in disposable PostgreSQL. BP09 remains **not migration-ready**. No DDL, workflow run, production Neon write, import, Vercel operation or Render operation was performed.


## 27. BP09 BP05/BP30/BP42 command and actor contract

BP09 fresh writer specification §15 now reconciles the command-authority and actor boundaries against the active BP05, BP30 and BP42 sources.

- **BP05** owns institutional command structure and the scope/limits of substantive or acting command appointments. The BP05 specification requires acting appointments to retain substantive post/rank, identify the target post, authorising superior, BP30 authority reference, effective/expiry ticks, scope, delegated powers, limitations and handover. No reusable transaction-safe BP05 appointment/delegation reader for BP09 is exposed in current main; no physical signature is guessed.
- **BP30** owns specific governance decisions and grants. The durable decision_authorises and decision_execution_authorises resolver contracts are present in proposal/test sources and the PostgreSQL adapter, but the compact BP30 gameplay baseline remains in-memory and does not universally wire every restricted operation. BP09 must distinguish factual observations from controlled outcomes and apply independent proposer/approver/executor separation only where the governing policy requires it.
- **BP42** has two distinct source layers: the credential/session-backed AuthorizationService with PLAYER/OFFICER/SERVICE/SYSTEM principal kinds and durable session/audit adapters; and the compact in-game GameActor policy with only PLAYER/NPC_DIRECTOR. These are not interchangeable. The Director service must not be treated as an officer or asset custodian; an NPC officer must remain the domain actor under an explicit trusted service-delegation path.
- **BP08** continues to own membership and unit relationship facts; BP09 owns custody. Command appointment, governance decision, permission, membership, qualification and custody remain independent proofs.

The section adds a six-stage logical writer decision sequence and 17 proposed acceptance cases covering rank without appointment, acting authority expiry/scope, BP30/BP42 non-substitution, factual observations without unnecessary approvals, independent execution, NPC Director versus NPC officer attribution, system/test principals, external borrowers and paused/player-absent runtime. These cases are proposed, not executed.

**Disposition:** logical BP05/BP30/BP42 execution semantics are now specified for BP09. Physical BP05 reader, BP30 per-writer decision catalogue/durable integration, BP42 NPC service-delegation adapter, BP44 action-catalogue approval and cross-owner transactional version/locking remain blockers. BP09 remains **not migration-ready**. No DDL, migration, test run, production Neon write, import, workflow run, Vercel operation or Render operation was performed.

## 28. BP09 custody, transaction and concurrency contract

BP09 fresh writer specification §16 now defines the logical custody invariants and transaction/concurrency rules required before new DDL.

- Distinguishes canonical asset identity/ownership, home allocation, physical location, internal/external custody, reservation, serviceability and task/dispatch authorisation. These are independent facts and state dimensions.
- Requires one active accountable custody mode per serialized asset; issue only from the correct serviceable allocated unit pool to a currently eligible recipient; return closes only the matching custody record and cannot overwrite changed location/allocation or silently restore serviceability.
- Preserves the existing BP09 rules for reservations, external loans, unit diversion, stock ledger, recalls, work orders, inspection/calibration, quarantine, write-off and sanitisation.
- Defines a single PostgreSQL transaction for idempotency, trusted context revalidation, owner-version checks, BP09 state, immutable domain/simulation events, dependent projections and required audit. No network/service call may be made while database locks are held.
- Specifies a proposed deterministic lock hierarchy: trusted BP37 snapshot, idempotency claim, cross-owner references in a common canonical namespace/entity/key order, BP09 aggregate root before dependent rows, then event/projection writes. The hierarchy is explicitly proposed, not source-proven; owner lock/version contracts must be reconciled before DDL.
- Defines same-key/same-request replay, same-key/different-request conflict, immutable event history, safe whole-transaction retry and race outcomes for issue, reservation, movement, return, stock, recall and work-order transitions.
- Adds 17 proposed disposable PostgreSQL concurrency/atomicity acceptance cases C-01–C-17. They have not been executed.

**Disposition:** logical custody and transaction design is materially more complete, but physical owner transaction participation, BP37 tick stability, BP38 idempotency ownership, BP42 audit integration, exact constraints/lock sets and disposable behavioural tests remain open. BP09 remains **not migration-ready**. No DDL, migration, test run, production Neon write, import, workflow run, Vercel operation or Render operation was performed.
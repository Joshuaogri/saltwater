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

The review has directly inspected the active master blueprint, completion dashboard, division register, SW-CANON-003, SW-OPERATING-001, Architecture v1, and selected original division specifications covering BP01–BP12 and BP35–BP44. It has not yet completed a requirement-by-requirement semantic review of BP13–BP34 or the full 52→44 source crosswalk.

Therefore:
- Architecture v1 is **not approved**.
- The corrections above are confirmed design issues, not a final exhaustive defect list.
- No final table count, schema count, migration count or production readiness claim is made.
- The next review pass must inspect BP13–BP34 and the 52→44 crosswalk, then reconcile every table and relationship against the original division ownership and the implementation already present in the repository.

## 8. Production and change status

This review is documentation-only. No Neon SQL was executed for this review and no database state was changed. No production migration, seed, import, branch operation, plan upgrade, Vercel build/deployment or Render operation was performed.

# BP23 — Evidence Management

## Purpose

BP23 owns the identity, continuity, custody, integrity metadata, authorised access, disclosure receipts, retention decisions and exception history for physical and digital exhibits.

It is a text-first evidence register. It does not store binary media, perform forensic analysis, decide legal authority, or replace the source records owned by other blueprints.

## Ownership boundaries

- **BP22 — Crime Scenes:** owns scene control, search and recovery source records. BP23 links to those records and records the exhibit's recovery context.
- **BP24 — Forensic Examination:** owns laboratory methods, examination work, findings and reports. BP23 records the authorised submission and the returned BP24 report reference.
- **BP27/BP28 — Legal and Courts:** own legal authority, disclosure orders, court production, holds, retention schedules and disposal decisions. BP23 records their exact references and prevents disposal while a recorded hold remains active.
- **BP38 — Canonical Records:** owns immutable record versions, source/reference validation and append-only correction events.
- **BP39 — Persistence and Recovery:** captures the BP38 owner-domain manifest and coordinates checkpoint validation with BP23's owner validator.
- **BP42 — Access Control:** authorises each evidence action, linked-record access and field-level output.
- **BP43 — Testing and Quality Assurance:** owns the criterion evidence register and acceptance traceability.

## BP23-owned record

The canonical BP38 record is evidence.exhibit.record, schema version 1, in the bp23 reference namespace. It is restricted and source-required.

An exhibit records:

- Stable exhibit ID, description, category, state, source references, BP22 scene references and case references.
- Initial registering actor and tick through the first custody event.
- Recovery context: exact BP22 source and scene, location, method, collector, tick, condition, packaging reference and limitations.
- Custody events: releasing/receiving references, actor, tick, purpose, condition and pending/accepted/rejected acknowledgement.
- Condition assessments, package/seal history, opening and re-sealing events, and access/examination actions.
- Digital acquisition metadata: original and acquired SHA-256 values, source reference, derivative lineage, format, byte length and limitations. Hash values are recorded assertions; binary content is not stored and is not claimed to have been independently verified.
- BP24 forensic submission, explicit authority, laboratory reference, return acknowledgement and report reference.
- Field-limited disclosure and court-production receipts pinned to the exact exhibit version disclosed or produced.
- Retention schedule, review tick, authority, decision, holds and disposition history.
- Source-linked exceptions and corrections, including mislabelling, contamination, loss, damage, tampering, duplication and disputed ownership.

Corrections and dispositions create new BP38 record versions. They do not delete or rewrite earlier canonical versions. Disposal changes the exhibit's state and preserves the record and its history.

## Player command interface

The command family is evidence:

- list, register, show
- custody, transfer, accept, reject
- condition, package, quarantine
- recovery, digital, access
- forensic-submit, forensic-return
- disclose, court
- retention, dispose
- exception, resolve-exception, correct

Forensic submission requires a BP27/BP28 authority reference and a BP24 laboratory reference. Return requires the linked BP24 report reference. Disclosure and court commands return only the explicitly selected, BP42-authorised fields and record the exact exhibit version. Disposal requires the recorded authority/decision, a reached review tick, no active holds, no unresolved exceptions and no pending forensic submission.

## Acceptance criteria

| Criterion | Required outcome |
|---|---|
| BP23-AT-01 | Stable exhibit identity and explicit source, scene and case links. |
| BP23-AT-02 | Recovery time/tick, location, method, collector, condition, packaging and limitations recorded. |
| BP23-AT-03 | Complete custody handovers with releasing/receiving parties, time, purpose, condition and acknowledgement. |
| BP23-AT-04 | Versioned condition, packaging/seal, tampering, damage and exception history. |
| BP23-AT-05 | Authorised opening, sampling, testing, viewing and return with before/after condition. |
| BP23-AT-06 | Digital originals, copies and derivatives distinguished by source references and hashes. |
| BP23-AT-07 | Authorised BP24 submission and linked returned report without changing exhibit identity. |
| BP23-AT-08 | BP27/BP28 authority, disclosure, court production, retention, holds and disposal controls. |
| BP23-AT-09 | Source-linked corrections and exceptions preserve prior values, actor, reason and time. |
| BP23-AT-10 | BP42 action/field controls, BP38 durable versions, BP39 checkpoint/owner validation and BP43 evidence. |

## Implementation and verification state

- Domain rules: runtime/bp23_evidence_management.py.
- BP38 durable adapter and BP39 owner validator: runtime/bp23_evidence_store.py.
- Player command integration: runtime/player_interface.py, runtime/player_commands.py.
- Global BP38 contract: db/migrations/0015_bp23_evidence_record_contract.sql, db/schema-manifests/0015.json.
- BP42 permission overlay: db/domain-migrations/bp42/0013_bp42_bp23_evidence_player_grants.sql.
- Disposable PostgreSQL integration: tests/pkg001/test_bp23_postgres_integration.py.
- Read-only production owner verifier, for use after authorised installation and checkpoint capture: scripts/verify_bp23_neon_checkpoint.py.

The BP23 domain, durable-store, player, BP42 and disposable PostgreSQL checkpoint/owner-validation suites have passed in GitHub Actions. Production Neon remains at global migration v14 and BP42 migration v12; BP23 migrations 0015 and 0013 are pending explicit production-write approval. No BP23 production migration or checkpoint write has been performed.

# BP-24 — Forensic Examination

**Project:** Saltwater — fictional, single-player, text-first police simulation  
**Owner:** BP24  
**Formal acceptance:** 9 criteria in the BP17–BP44 Streamlined Acceptance Catalogue

## Purpose and ownership

BP24 records fictional forensic examination requests, method and examiner assignment, sample continuity, findings, independent quality review and reports. It uses the existing NPC Director for NPC examiners and reviewers. The player remains the only human player.

- **BP23** owns exhibit identity, custody, packaging, physical condition and transfers.
- **BP24** owns examination requests, method/competence references, sample actions, findings, QA, report provenance, addenda and corrections.
- **BP27/BP28** own legal authority, disclosure decisions and court production.
- **BP38** owns immutable canonical record versions and correction events.
- **BP39** captures and validates BP38 owner-domain manifests and checkpoint/recovery state.
- **BP42** authorises actions, linked-source access and field-level output.
- **BP43** owns formal acceptance evidence and traceability.

BP24 never duplicates an exhibit or case record, stores binary evidence, decides guilt, or reads BP14 hidden truth.

## Compact workflow

1. A request must link an existing BP23 exhibit, the correct case, a pending BP23 forensic submission, matching authority, a recorded exhibit condition and the exact current BP23 canonical version.
2. The NPC Director assigns an examiner and records the method/version, equipment, reference standard, examiner competence, validation reference and limitations. Every linked source is BP42-authorised.
3. The assigned examiner records sampling, subdivision, transfer, consumption or return with quantities, parent/child lineage, condition before/after, authority and limitations. Physical sampling also appends a BP23 exhibit-access/condition event. A documented NOT_REQUIRED decision is available where no sample is needed.
4. Findings distinguish observation, result, interpretation, limitation, exclusion and inconclusive outcomes. Each preserves uncertainty, source references and limitations. Interpretation scopes are restricted to observation, compatibility, exclusion, inconclusive or limited interpretation.
5. Completed work receives an independent quality review with checklist, validation references, deviations and corrective action. A passing or conditional-passing review is required before the examination can be marked reviewed or a report issued.
6. A report pins the exact BP23 source version(s), method/version, examiner, findings and quality review. Addenda and corrections append BP38 versions; corrections explicitly identify the superseded report version.

## Rules and safeguards

- Every action has a player/NPC Director actor, unique event ID and monotonic in-game tick.
- A finding can only be authored by the assigned examiner during active work.
- The quality reviewer must be independent of the assigned examiner.
- Sample quantities cannot exceed the recorded starting quantity; child samples must resolve to a parent from the same exhibit and match the parent's remaining quantity.
- Negative, excluded, inconclusive and limited findings are valid; no positive result is forced.
- A report cannot be issued without exact BP23 source-version references, a validated method record and independent passing QA.
- Findings do not themselves establish identity, guilt, causation or a court conclusion.
- Player reads require BP42 record, linked-source and field-level grants. BP27/BP28 remain the owners of legal disclosure and court production.
- Text only: no audio, video, image or binary payloads. No background/off-screen examination while the player is absent.

## Player command interface

- forensics list
- forensics request <id> <case> <exhibit[,exhibit]> "<purpose>" "<question>" <discipline> <method> <authority>
- forensics status <id> ACCEPTED <examiner> <method> <method-version> <equipment> <reference-standard> <competence> <validation> "<limitations>" "<reason>"
- forensics status <id> <IN_PROGRESS|PAUSED|COMPLETED|REVIEWED|REJECTED|CANCELLED> <examiner|-> <method|-> "<reason>"
- forensics sample <id> <sample-id> <exhibit> <parent-sample|-> <SUBDIVIDE|TRANSFER|CONSUME|RETURN|NOT_REQUIRED> <quantity-before> <quantity-transferred> <quantity-consumed> <unit> <from> <to> <authority> "<condition-before>" "<condition-after>" "<limitation>"
- forensics finding <id> <finding-id> <kind> "<text>" "<limitation>" <raw-result|-> "<uncertainty>" <interpretation-scope> <source-ref[,source-ref]|->
- forensics qa <id> <review-id> <independent-reviewer> <checklist> <PASS|CONDITIONAL_PASS|FAIL> <validation-ref[,ref]> "<deviations>" "<corrective-action>"
- forensics report <id> <report-id>
- forensics addendum <id> <report-id> "<text>"
- forensics correct <id> <report-id> <correction-id> "<corrected-text>" "<reason>" <source-ref>
- forensics show <id>

## Implementation and verification

- Domain rules: runtime/bp24_forensic_examination.py.
- BP38 durable adapter and BP39 owner validator: runtime/bp24_forensic_store.py.
- Player command and BP42 linked-source/field authorization: runtime/player_interface.py, runtime/player_commands.py.
- Composition root: runtime/application.py injects PostgresBP24ForensicStore over the shared BP38 PostgresRecordStore.
- Global BP38 contract: db/migrations/0016_bp24_forensic_examination_record_contract.sql, db/schema-manifests/0016.json.
- BP42 action and canonical-record grants: db/domain-migrations/bp42/0014_bp42_bp24_forensic_player_grants.sql.
- Unit/store/player tests: tests/pkg001/test_bp24_forensic_examination.py, tests/pkg001/test_bp24_forensic_store.py, tests/pkg001/test_bp24_player_interface.py.
- Disposable PostgreSQL/BP39 acceptance: tests/pkg001/test_bp24_forensic_postgres.py; .github/workflows/bp24-disposable-postgres.yml.
- BP43 formal evidence: docs/implementation/BP24-criterion-evidence-register-2026-12-27.md.
- Read-only production preflight: .github/workflows/bp24-production-preflight.yml.

**Production state (2026-12-27):** Installed in production Neon. Global migration 0016 and BP42 migration 0014 are applied and independently verified. The BP38 restricted forensic contract is present once; 49 BP42 BP24-scoped player grants are active; no fictional examination records were seeded. The disposable PostgreSQL suite passed 21 tests. All nine formal BP24 criteria have reproducible evidence in the BP43 register. BP22, BP23 and BP24 owner checkpoint validators, BP38 domain manifest and all 12 required BP39 technical gates passed. The separate BP39 BP04 business-minimum gate remains failed and is not owned by BP24; therefore the overall BP39 checkpoint is not claimed complete.

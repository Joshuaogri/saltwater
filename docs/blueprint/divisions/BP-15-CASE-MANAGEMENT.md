# BP15 — Case Management

**Saltwater fictional game | One human player | NPC Director controls NPCs**  
**Status:** COMPLETE — agreed persistent case-ledger and lifecycle scope verified  
**Neon:** BP15 core migrations 0001/0002 installed; BP16 chronology migration 0003 deferred until BP16 is installed

## Purpose

BP15 owns the police case record and its lifecycle. It links to BP12 incidents and BP13 classification decisions by reference. It does not copy or replace those records, generate crimes, or perform investigations (BP16).

## Simple case lifecycle

1. A case is registered from a recorded basis, normally a BP12 incident.
2. The case receives a stable case ID, initial owner (or remains unallocated), source references and a registration event.
3. The case moves through REGISTERED, TRIAGE, ALLOCATED, ACTIVE, SUSPENDED, DORMANT, COLD, REVIEW, REFERRED and CLOSED as needed.
4. Ownership changes and every state change append attributable events using simulation ticks.
5. A closed case can be explicitly reopened. Its previous closure and history remain intact.
6. BP16 performs investigative work; BP15 records case-level status and references.

## Ownership boundaries

- **BP12:** operational incident identity and lifecycle.
- **BP13:** crime/non-crime classification decisions.
- **BP14:** generated occurrence and hidden truth.
- **BP15:** case identity, ownership, state and case-level chronology.
- **BP16:** investigative plans, tasks, actions and findings.
- **BP38/BP39:** shared persistence and recovery controls; BP15 owns the case-specific durable ledger.

A case reference to an incident or classification is a link only. It does not prove guilt, merge source records, or change their owner.

## Game implementation

`runtime/bp15_case_management.py` provides immutable in-memory domain records for deterministic previews and unit tests. Durable game records are stored by `db/domain-migrations/bp15/0001_bp15_persistent_case_ledger.sql` in `sw_police.case_record` and the append-only `sw_police.case_event` ledger. `runtime/postgres_case_port.py` is the trusted PostgreSQL adapter for registration, reads, state changes, ownership transfer and history. Actors and all timestamps remain game entities and Saltwater simulation ticks.

## Acceptance coverage

The focused tests cover source linking without duplication, case registration, state changes, closure/reopening, ownership transfer, event history, invalid transitions, duplicate event IDs, actor validation and immutable prior versions. PKG-001 additionally tests durable registration/idempotency, state and owner changes, append-only history, PostgreSQL adapter calls, and BP08's requirement for an allocated/active case with an owner before case-support tasking.

**Verification:** The `case-management` fast-feedback group passed in run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975). Full PKG-001 disposable PostgreSQL validation [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016) passed, including durable BP15 case registration/idempotency, state and owner changes, append-only event history, BP08 case-support eligibility and writer-permission checks. No production Neon operation was performed.

**Deliberately excluded:** a second incident store, a second classification catalogue, investigative task execution, wall-clock scheduling, complex permissions, and any Neon changes.

## Expanded case-administration and supervisory depth — 2026-12-09

The additive runtime expansion extends BP15 beyond the original case ledger without creating another case store or taking ownership of BP16 investigative work.

### Administrative assessment

Each case can carry a concise management summary and independently controlled:
- **Priority:** CRITICAL, HIGH, MEDIUM or LOW.
- **Urgency:** IMMEDIATE, URGENT, ROUTINE or DEFERRED.
- **Complexity:** STRAIGHTFORWARD, STANDARD, COMPLEX or EXCEPTIONAL.
- **Sensitivity:** ORDINARY, RESTRICTED or HIGHLY_SENSITIVE.

These are separate dimensions. A serious case is not automatically urgent, and a complex case is not automatically high priority. Changes require an authorised player/NPC Director actor, a reason, a unique event ID and a monotonic simulation tick.

### Team, supervisory and relationship administration

- Lead ownership remains on the case record; a separate assisting-officer list records support without duplicating BP06 personnel records.
- Supervisory officer and responsible unit references are administrative links, not duplicate unit/person records.
- Related-case links are explicit, non-merging references. A case cannot link to itself, and linking does not imply a common offender or proven series.
- BP17 party references may be associated with case-level roles (reporting party, affected party, witness, subject or other). BP15 does not copy identities, contact preferences or safeguarding records from BP17.
- Document references include category and version reference only. Document content, provenance and custody remain with their owning records/services.

### Reviews, referrals and continuity

- Review schedules use simulation ticks, not wall-clock dates. Reviews record reviewer, outcome, reason and optional next review tick.
- External referrals have their own small lifecycle: PREPARED, SENT, ACKNOWLEDGED, DECLINED, COMPLETED or WITHDRAWN. An unresolved referral blocks the closure checklist.
- Officer handovers are two-stage: initiation records the proposed recipient; ownership changes only after recipient acknowledgement (or player-authorised acknowledgement). Pending handovers are visible to management and block closure.
- Closure outcome recording requires the case to have entered CLOSED through the case lifecycle, zero outstanding management actions, no unresolved referrals and no pending handovers. Reopening remains explicit and preserves earlier history.

### Management reporting

The deterministic case-management metrics helper reports total, open/closed, unallocated, critical, overdue-review, complex/exceptional, highly sensitive and pending-handover counts from supplied case records and a supplied simulation tick. It does not infer staffing capacity, advance time, or use wall-clock scheduling.

### Runtime and acceptance boundary

The expanded immutable domain API is in `runtime/bp15_case_management.py`; focused acceptance coverage is in `tests/pkg001/test_bp15_case_management.py`. It adds administrative profile updates, team references, related-case links, BP17 party references, document-version links, supervisory review, referrals, acknowledged handovers, closure controls and deterministic management metrics.

**Persistence implementation:** migration `db/domain-migrations/bp15/0002_bp15_case_administration.sql` additively extends the existing `sw_police.case_record` with a versioned JSONB administrative snapshot and extends the existing append-only `sw_police.case_event` with immutable administrative snapshots. The atomic `sw_police.update_case_administration` writer enforces optimistic version checks, idempotency, monotonic simulation ticks, bounded payload size, known fields and typed top-level values. Only `sw_game_command` receives execute permission; read-only roles cannot invoke the writer. `runtime/postgres_case_port.py` now saves and reads the snapshots, while `case_administration_payload` serializes the immutable runtime case into the durable format.

**Verification:** the expanded BP15 domain and adapter tests passed in the focused fast-feedback case-management job [48281390466](https://github.com/Joshuaogri/saltwater/actions/runs/48281390466) (commit `11859cb0fc28c551af3b49129c637fd3f3ab1cb6`). The full disposable PostgreSQL validation [48281390635](https://github.com/Joshuaogri/saltwater/actions/runs/48281390635) also passed on that same commit. It applied proposals 0250 and 0251 to isolated PostgreSQL 16 and exercised durable administrative snapshot writes, version increment, idempotent replay, persisted field readback, stale-version rejection, append-only event protection and writer/read-only permission boundaries through the BP08/BP15 integration acceptance. The fast-feedback workflow also passed compilation and all 40 jobs. **The additive BP15 administration scope is now CI-verified and durably integrated in the disposable PostgreSQL acceptance environment.** No production Neon migration, write or upload has been performed; the proposal remains unexecuted against production.


## Player command and BP35 assignment notification bridge — 2026-12-10

The existing BP15 case-owner writer is now connected to the authenticated player command catalogue and interface:

- `case show <case-id>` reads the canonical case record.
- `case assign <case-id> <expected-owner-ref|-> <new-owner-ref> "reason" <source-ref> <idempotency-key>` calls the existing compare-and-set owner writer. The expected owner is mandatory; use `-` only for an unassigned case. The player identity and current simulation tick come from trusted runtime context, not command text.
- The assignment, append-only BP15 case event, canonical `CASE_OWNER_ASSIGNED` source event and BP35 work item are written in the same PostgreSQL transaction. Conflicts or missing event registration roll back the assignment rather than leaving an unnotified owner change.
- Migration `0103_bp15_case_owner_assignment_event.sql` registers the event type; it is a repository migration only and has not been applied to production Neon.
- `runtime/bp15_case_owner_assigned_handler.py` is a read-only BP35 reconciler. It verifies the immutable BP15 assignment against the canonical causation event before the completion listener can send the BP41 alert.
- The player application registers the handler and the BP41 mailbox recognises the event as **Case owner assigned**. The existing BP42-authorised NPC Director and BP38-backed notification path are reused.

Focused verification passed in [Saltwater fast feedback run 48670061172](https://github.com/Joshuaogri/saltwater/actions/runs/48670061172): compile, BP15 case-management, runtime orchestration, BP41 notifications/reporting and player-interface groups all passed. The separate disposable PostgreSQL workflow also passed [run 48669605280](https://github.com/Joshuaogri/saltwater/actions/runs/48669605280), but it is not evidence that this new BP15 event writer was exercised against PostgreSQL. No live PostgreSQL runtime or BP41 notification write has been exercised. No production Neon migration/write/import or Vercel operation was performed.


## Production Neon installation — 2026-12-26

- BP15 migration 0001 `bp15_persistent_case_ledger` is installed in Neon under `sw_police_owner`.
- BP15 migration 0002 `bp15_case_administration` is installed in Neon under `sw_police_owner`.
- The BP15 migration ledger records both source SHA-256 checksums. The case tables remain empty; no operational case was seeded.
- BP35 migration 0005 registers the `CASE_OWNER_ASSIGNED` canonical event type required by the BP15 owner-assignment notification bridge.
- BP35 migration 0006 makes the existing event-intake function SECURITY DEFINER under `sw_runtime_owner` and grants execute-only access to `sw_game_command`, so the authenticated game API can enqueue owner-assignment notifications without direct event-work table access.
- BP35 migration 0007 adds `sw_core.simulation_event.subject_ref` as a bounded text reference while preserving legacy numeric `subject_id`; this matches the BP15 case-ID contract and its notification reader.
- BP15 migration 0003 (`bp15_bp16_investigation_chronology`) is deliberately deferred: it references `sw_police.investigation_record`, which belongs to BP16 and is not yet installed in this Neon database. It must be applied after BP16 migration 0001, not fabricated early.
- Runtime state remains STOPPED, player_present=false, world_tick=0. No cases, case events, simulation events or event-work items were created by installation.

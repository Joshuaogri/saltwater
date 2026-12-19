# Saltwater Runtime PostgreSQL Contract Details — Priority Interfaces

**Version:** 0.1 — source-derived interface contract, 2026-12-19  
**Status:** DRAFT CONTRACT INVENTORY — NOT DDL  
**Source:** current runtime Python SQL statements on GitHub `main`.

This document captures the exact columns and function calls visible in selected high-priority runtime adapters. Python argument shapes are known from call sites; PostgreSQL types, constraints, return types, triggers, grants and full transaction implementation must be specified in the fresh DDL. No function or table is asserted to exist in production.

## 1. BP38 canonical record envelope — `sw_core`

### 1.1 `sw_core.canonical_record`

The PostgreSQL adapter inserts/selects these columns:

- `record_id`
- `owner_domain`
- `record_type`
- `schema_version`
- `version`
- `payload_json`
- `references_json`
- `source_ref`
- `actor_ref`
- `recorded_tick`
- `idempotency_key`
- `content_digest`
- `supersedes_record_id`

Runtime semantics:
- New record starts at version 1.
- Payload and typed references are stored as JSONB-shaped fields in current adapter contract; this does not permit JSON to replace typed owner records or foreign keys.
- Idempotency conflict on `idempotency_key` returns the existing record only if the stored content digest matches; different content under the same key is rejected.
- Corrections lock the prior record, append a new record/version with `supersedes_record_id`, and do not update the original row.
- Record owner/type scopes and source/reference access are checked through BP42 before reads/writes.

### 1.2 `sw_core.canonical_record_event`

Runtime insert columns:
- `event_id`
- `record_id`
- `event_type`
- `actor_ref`
- `recorded_tick`
- `reason`
- `idempotency_key`

The initial event type is `RECORD_CREATED`; correction paths append correction events. The schema must guarantee append-only history, record FK, idempotency, monotonic versioning and transactional coupling with the record insert/correction.

**Design decision:** there must be exactly one canonical record envelope. Do not also create `sw_records.canonical_record` unless the runtime is explicitly and compatibly migrated.

## 2. BP35 event work — `sw_runtime`

### 2.1 `sw_runtime.submit_event_work`

Runtime calls it with 15 ordered arguments:

1. `event_code`
2. `owner_domain`
3. `handler_key`
4. `handler_version`
5. `schema_version`
6. `due_tick`
7. `priority`
8. `idempotency_key`
9. `actor_ref`
10. `source_division`
11. `source_ref`
12. `causation_event_id`
13. `correlation_id`
14. `visibility_class`
15. `max_attempts`

It returns an event ID. Prerequisites are added separately through `sw_runtime.add_event_prerequisite(event_id, parent_event_id)`.

### 2.2 `sw_runtime.claim_due_event_work()`

No caller-supplied tick is passed; SQL must use the authoritative committed runtime tick and return a single claimed work item or no row. The runtime `EventWork` shape is:

`event_id, event_code, owner_domain, handler_key, handler_version, schema_version, due_tick, priority, attempt_count, claim_token, idempotency_key, actor_ref, source_division, source_ref, causation_event_id, correlation_id, visibility_class, prerequisite_event_ids, max_attempts`.

The adapter currently expects the prerequisite list at row index 17. The exact result-column order must be frozen and tested.

### 2.3 `sw_runtime.finish_event_work`

Runtime calls with:
`event_id, claim_token, success, outcome_ref, error_code, retry_after_tick, retryable`.

The result is a status string. The database contract must reject stale claim tokens, preserve attempt history, prevent duplicate committed effects and distinguish failed/rejected/deferred/committed outcomes.

## 3. BP37 schedule work — `sw_runtime`

### 3.1 `sw_runtime.create_schedule`

Runtime calls with seven arguments:
`owner_domain, subject_ref, due_tick, interval_ticks, priority, expires_at_tick, idempotency_key`.
Returns a schedule ID.

### 3.2 `sw_runtime.claim_due_schedule()`

No caller-supplied tick is passed; database eligibility must use the canonical clock. The expected row shape is:
`schedule_id, owner_domain, subject_ref, due_tick, interval_ticks, priority, attempt_count, claim_token, idempotency_key`.

### 3.3 `sw_runtime.release_unstarted_schedule_claim`

Arguments: `schedule_id, claim_token`. Releases only a claim whose owner handler has not been invoked.

### 3.4 `sw_runtime.finish_schedule`

Arguments: `schedule_id, claim_token, success, retry_after_tick, error_code`. Returns boolean.

The current Python adapter falls back to an in-memory store only when PostgreSQL reports the create function is absent (SQLSTATE 42883). Architecture v2 must decide whether this compatibility fallback remains acceptable for the target runtime; it must not be mistaken for durable schedule persistence.

## 4. BP39 checkpoint and recovery — `sw_runtime`

### 4.1 `sw_runtime.capture_checkpoint_manifest`

Six arguments:
`environment, project, branch, database, actor_ref, approval_ref`.
Called inside a repeatable-read transaction.

### 4.2 `sw_runtime.capture_domain_record_manifest`

One argument: `checkpoint_id`.

### 4.3 Validation functions

- `sw_runtime.validate_checkpoint_manifest(checkpoint_id)`
- `sw_runtime.validate_domain_record_manifest(checkpoint_id)`

Both return JSON-like reports with explicit pass/fail status and separate technical/domain gates.

### 4.4 Event-claim recovery functions

- `begin_event_claim_recovery(actor_ref, approval_ref)`
- `reconcile_event_claim(...)` (11 ordered arguments in the current adapter)
- `resolve_quarantined_event_claim(...)` (11 ordered arguments)
- `finish_event_claim_recovery(checkpoint_id)`

Exact signatures and state transitions must be recovered from the current Python adapter and acceptance tests, then specified in the fresh DDL. A six-hour provider history-retention setting is not proof of a backup/restore policy.

## 5. BP42 authentication/session — `sw_auth`

### 5.1 `sw_auth.principal`

Runtime reads `principal_id` and `status`; session issuance is blocked unless the principal exists and status is `active`.

### 5.2 `sw_auth.policy_version`

Runtime selects the active `policy_version` from the row where `active=true`. The schema must prevent ambiguous multiple active policy versions.

### 5.3 `sw_auth.session`

Runtime inserts:
- `session_id`
- `principal_id`
- `credential_digest`
- `status`
- `issued_at`
- `expires_at`
- `active_person_id`
- `authentication_strength`
- `policy_version`
- `correlation_id`

Only SHA-256 credential digest is persisted; raw session credential is returned once to trusted caller. Revocation updates status to `revoked` and records `revoked_at`, scoped by session and optional principal.

### 5.4 `sw_auth.audit`

Read/monitor contract includes:
`audit_id, decided_at, principal_id, session_id, action, resource, purpose, allowed, reason, policy_version, correlation_id`.
Security audit rows must be append-only/tamper-evident; access to audit monitoring is separately authorised and itself audited.

## 6. BP15 case ledger — current physical location `sw_police`

### 6.1 `sw_police.case_record`

Runtime reads:
`case_id, title, case_state, owner_ref, creation_basis, incident_refs, classification_decision_ref, created_by, created_tick, last_event_tick, source_ref, case_admin_version, case_admin_payload`.

### 6.2 `sw_police.case_event`

Runtime reads:
`case_event_id, event_kind, prior_state, resulting_state, prior_owner_ref, resulting_owner_ref, actor_ref, effective_tick, reason, source_ref, idempotency_key, case_admin_payload`.

### 6.3 Atomic writer functions

- `sw_police.register_case_record` — ten arguments; returns case ID, state, owner and replay status.
- `sw_police.update_case_administration` — eight arguments; optimistic version, JSON payload, actor, tick, reason, source and idempotency.
- `sw_police.change_case_state` — eight arguments; expected/new state and provenance.
- `sw_police.assign_case_owner` — eight arguments; expected/new owner and provenance.

**Ownership note:** BP15 remains the logical owner even though current runtime places these interfaces under `sw_police`. Do not move these objects to another schema without an explicit compatibility plan.

## 7. BP16 investigation ledger — current physical location `sw_police`

### 7.1 Location validation

`sw_runtime.resolve_bp02_location(location_ref)` returns a canonical positive BP02 spatial ID. The BP16 adapter accepts explicit `offmap:` references as contextual references only; in-city references must use the `bp02:` prefix and resolve.

### 7.2 Atomic writer functions

- `sw_police.save_investigation_snapshot` — nine arguments: investigation ID, case ID, expected version, JSON snapshot, actor, tick, reason, typed source refs, idempotency key. Returns investigation ID, record version and replay status.
- `sw_police.record_investigation_activity` — nine arguments: case ID, investigation ID, event ID, kind, actor, tick, reason, source refs, projection key. Returns case ID, case-event ID and replay status.

The adapter can use a caller-owned transaction to commit investigation snapshot and BP15 chronology projections together. This must remain atomic. BP16 logical ownership does not transfer to BP15 or BP38.

## 8. BP36 relationship and household records — `sw_social`

The runtime inserts into:
- `sw_social.relationship_record`: relationship type, directionality, status, verification, confidence, visibility, basis, source, created/last tick.
- `sw_social.relationship_party`: relationship ID, person ID, party position.
- `sw_social.relationship_state_version`: relationship ID, status, verification, effective tick, actor kind/ref, source, reason.
- `sw_social.social_context_event`: aggregate kind/ID, event kind, effective tick, actor, source, reason, idempotency key, JSON event payload.
- `sw_social.household_record` and `sw_social.household_membership`: household/premises and effective membership history.

The runtime uses advisory transaction locks, append-only successor versions, exact idempotency replay and rollback if event insertion fails. BP03 remains person owner; BP36 owns relationship/household assertions.

## 9. DDL completion gates

This contract inventory is not enough to author production DDL. Before Architecture v2 is approved, every listed object must have:
- exact PostgreSQL object type and full signature/column type;
- PK/FK/unique/check/exclusion constraints and index justification;
- owner BP and data classification/retention;
- transaction and rollback boundary;
- idempotency/replay/concurrency contract;
- BP42 grants and security-definer/search-path review where relevant;
- exact disposable PostgreSQL test and BP43 evidence reference;
- migration dependency and expected storage footprint.

No production write, schema creation, migration, seed or import is authorised by this document.

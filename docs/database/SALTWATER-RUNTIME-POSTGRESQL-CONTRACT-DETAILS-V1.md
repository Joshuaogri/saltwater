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


## 10. BP09 police resource schema contract inventory — `sw_police`

The active BP09 resource adapter and SQL acceptance use the existing `sw_police` physical namespace. The logical owner is BP09; the schema name does not make BP05/BP06/BP08 the owner of resource lifecycle meaning.

### 10.1 Runtime reader contract

`runtime/bp09_resource_service.py` reads:
- `sw_police.unit_resource_readiness`
- `sw_police.unit_resource_requirement`
- `sw_police.resource_model`
- `sw_police.resource_allocation`
- `sw_police.resource_asset`

The eight tests in `tests/pkg001/test_bp09_resource_service.py` cover bounded readiness/inventory reads, field-level redaction, default-deny, player-principal rejection, unknown unit and invalid unit ID. The exact column/result shapes must be taken from the current adapter before DDL authoring.

### 10.2 Lifecycle object families

The active `tests/pkg001/bp09_resource_lifecycle_acceptance.sql` references 63 unique qualified resource objects, grouped as:

- Catalogue/model/policy: `resource_category`, `resource_model`, `resource_model_operating_policy`, `resource_model_effective_policy`.
- Asset identity, receipt and custody: `resource_asset`, `resource_asset_identity`, `resource_asset_receipt`, `resource_asset_receipt_queue`, `resource_asset_receipt_inspection`, `resource_asset_receipt_inspection_status`, `resource_asset_receipt_discrepancy_resolution`, `resource_asset_custody`, `resource_asset_custody_event`.
- Inspection, defect, work and calibration: `resource_asset_inspection`, `resource_asset_defect`, `resource_work_order`, `resource_work_order_event`, `resource_calibration_requirement`, `resource_asset_calibration`, `resource_asset_calibration_status`, `resource_data_sanitisation`.
- Vehicle: `vehicle_profile`, `vehicle_operational_event`, `vehicle_dispatch_readiness`.
- Stock and procurement receipt: `stock_item`, `stock_lot`, `stock_event`, `stock_inventory_status`, `resource_stock_receipt`, `resource_stock_receipt_inspection`, `resource_stock_receipt_discrepancy_resolution`, `resource_stock_receipt_status`, `stock_request`, `stock_request_line`, `stock_request_commitment`, `stock_request_event`, `stock_request_status`, `stocktake_count`, `stock_request_substitute_approval`, `stock_request_substitute_history`.
- Facility use: `facility_use`, `facility_use_event`, `facility_use_readiness`.
- Exception/recall: `resource_exception_case`, `resource_recall`, `resource_recall_target`, `resource_recall_closure`, `resource_recall_scope_snapshot`.
- Reservation: `resource_asset_reservation`, `resource_asset_reservation_event`, `resource_asset_reservation_status`.
- External loan/diversion: `resource_external_loan`, `resource_external_loan_event`, `resource_external_loan_status`, `resource_external_loan_escalation`, `resource_external_loan_return_assessment`, `resource_unit_diversion`, `resource_unit_diversion_event`, `resource_unit_diversion_status`.
- Digital entitlement/capacity: `digital_resource_catalog`, `digital_entitlement`, `digital_entitlement_event`, `digital_entitlement_status`, `digital_resource_capacity_status`.

### 10.3 Lifecycle function inventory

The same SQL acceptance checks for the presence of 49 `sw_police` functions:

`move_resource_asset`, `issue_resource_asset`, `return_resource_asset`, `record_resource_asset_inspection`, `report_resource_asset_defect`, `open_resource_work_order`, `start_resource_work_order`, `complete_resource_work_order`, `resolve_resource_asset_defect`, `accept_resource_work_order`, `record_resource_asset_calibration`, `record_vehicle_operation`, `record_stock_movement`, `record_facility_use`, `record_resource_exception`, `apply_resource_recall`, `close_resource_recall`, `change_digital_entitlement`, `publish_resource_model_policy`, `expand_resource_recall_scope`, `reserve_resource_asset`, `change_resource_asset_reservation`, `record_resource_asset_receipt`, `resolve_resource_asset_receipt_discrepancy`, `accept_resource_asset_receipt`, `reject_resource_asset_receipt`, `record_resource_asset_receipt_inspection`, `record_resource_stock_receipt`, `record_resource_stock_receipt_inspection`, `resolve_resource_stock_receipt_discrepancy`, `accept_resource_stock_receipt`, `reject_resource_stock_receipt`, `record_stock_request`, `reserve_stock_request`, `issue_stock_request`, `release_stock_request_commitment`, `decide_stock_request`, `record_stocktake_count`, `reconcile_stocktake_variance`, `open_resource_external_loan`, `return_resource_external_loan`, `divert_resource_asset_to_unit`, `return_diverted_resource_asset`, `record_external_loan_escalation`, `assess_returned_external_loan_asset`, `digital_entitlement_allows`, `approve_stock_request_substitute`, `record_resource_data_sanitisation`, `cancel_resource_work_order`.

### 10.4 Important acceptance limitation

The consolidated SQL file explicitly describes itself as schema-object acceptance: it verifies required tables/functions exist, selected catalogue/constraint/projection/trigger properties exist, and does **not** execute all behavioural edge cases. Behavioural evidence resides in focused resource tests, reservation acceptance, lifecycle-chain tests and cross-owner readiness tests. The 63 object references and 49 function-presence checks are not 63/49 behavioural passes and do not constitute a physical DDL specification.

The current tree does not contain the historical `db/proposals/` SQL sources referenced by older BP09/BP15/BP11 traceability records. Do not restore those as migrations. Recover exact function signatures, table columns, constraints, grants and transaction semantics from current runtime adapters and approved source specifications; where absent, author fresh DDL in the new Architecture v2 sequence after design approval.



### 10.5 Exact officer-facing resource reader SQL contract

Source: `runtime/bp09_resource_service.py` (current `main`).

**Readiness query**

```sql
SELECT unit_id, resources_ready, requirement_count, satisfied_requirements
FROM sw_police.unit_resource_readiness
WHERE unit_id = $1;
```

Required result contract:
- `unit_id`: canonical BP08 unit reference.
- `resources_ready`: boolean readiness projection owned by BP09.
- `requirement_count`: integer count of applicable resource requirements.
- `satisfied_requirements`: integer count currently satisfied.

**Inventory query**

```sql
SELECT req.resource_model_id, model.model_name, req.minimum_quantity,
       count(asset.asset_id) FILTER (
         WHERE allocation.status='active'
           AND allocation.effective_to_tick IS NULL
           AND asset.lifecycle_state='allocated'
       )::integer AS allocated_quantity,
       count(asset.asset_id) FILTER (
         WHERE allocation.status='active'
           AND allocation.effective_to_tick IS NULL
           AND asset.lifecycle_state='allocated'
           AND asset.serviceability_state='serviceable'
       )::integer AS serviceable_quantity
FROM sw_police.unit_resource_requirement req
JOIN sw_police.resource_model model USING(resource_model_id)
LEFT JOIN sw_police.resource_allocation allocation
  ON allocation.unit_id=req.unit_id
 AND allocation.status='active'
 AND allocation.effective_to_tick IS NULL
LEFT JOIN sw_police.resource_asset asset
  ON asset.asset_id=allocation.asset_id
 AND asset.resource_model_id=req.resource_model_id
WHERE req.unit_id=$1
GROUP BY req.resource_model_id, model.model_name, req.minimum_quantity
ORDER BY model.model_name, req.resource_model_id;
```

Exact columns required by the current adapter:
- `unit_resource_requirement`: `unit_id, resource_model_id, minimum_quantity`.
- `resource_model`: `resource_model_id, model_name`.
- `resource_allocation`: `unit_id, status, effective_to_tick, asset_id`.
- `resource_asset`: `asset_id, resource_model_id, lifecycle_state, serviceability_state`.

The reader returns counts only; it does not return asset serials, custodian identities, asset locations or detailed security/inspection history. Those fields must not be added to this interface by assumption.

**Authorization/redaction boundary**
- Validate unit ID before authorization or database access.
- Authorize action `bp09.resources.unit.read` against resource `police-resources:unit:<unit_id>`, purpose `police_workflow`, expected principal kind OFFICER and the service's bound principal UUID.
- Every returned field is independently redacted under `bp09.resources.read_field`.
- Default-deny and player-principal rejection happen before SQL execution.
- Unknown unit readiness returns not-found; database failures are converted to a generic service-unavailable error.
- The service is read-only; allocation, reservation, movement and all lifecycle changes must use BP09's controlled database writers.

The exact PostgreSQL types, FK targets, uniqueness/exclusion constraints, RLS/grants, view-vs-table implementation and transaction isolation remain DDL design decisions. This source contract does not establish that the queried objects currently exist in production Neon.



### 10.6 Writer-source availability and fresh-DDL boundary — 2026-12-19

A fresh recursive GitHub `main` tree inspection found **zero files under `db/proposals/`**. The active `.github/workflows/pkg001-disposable-postgres.yml` still names and invokes the historical BP09 proposal files (0155–0174, 0179–0184, 0188–0189), and `tests/pkg001/test_bp09_lifecycle_chain_contract.py` attempts to read several of those paths. The referenced proposal files are not present in the current tree.

Consequences:
- Historical workflow run 48163029238 is valid evidence that its then-available disposable fixture and SQL checks passed on 2026-12-08. It is **not** proof that the deleted proposal source is available on today's `main`, nor that the fresh database baseline exists.
- The current lifecycle schema acceptance enumerates required table/view and function names, but does not provide complete function signatures or implementations.
- The reservation acceptance calls `reserve_resource_asset` and `change_resource_asset_reservation`; it documents replay, overlap, reservation-protected movement, rollback, fulfilment, expiry and append-only event expectations, but not their complete argument/result types or internal transaction implementation.
- The consolidated gate's function-name inventory is an interface checklist, not a substitute for writer source.

The acceptance SQL currently names these resource writers: `move_resource_asset`, `issue_resource_asset`, `return_resource_asset`, `record_resource_asset_inspection`, `report_resource_asset_defect`, `open_resource_work_order`, `start_resource_work_order`, `complete_resource_work_order`, `resolve_resource_asset_defect`, `accept_resource_work_order`, `record_resource_asset_calibration`, `record_resource_exception`, `apply_resource_recall`, `close_resource_recall`, `publish_resource_model_policy`, `expand_resource_recall_scope`, `reserve_resource_asset`, `change_resource_asset_reservation`, `record_resource_asset_receipt`, `resolve_resource_asset_receipt_discrepancy`, `accept_resource_asset_receipt`, `reject_resource_asset_receipt`, `record_resource_asset_receipt_inspection`, `record_resource_stock_receipt`, `record_resource_stock_receipt_inspection`, `resolve_resource_stock_receipt_discrepancy`, `accept_resource_stock_receipt`, `reject_resource_stock_receipt`, `open_resource_external_loan`, `return_resource_external_loan`, `divert_resource_asset_to_unit`, `return_diverted_resource_asset`, `approve_stock_request_substitute`, `record_resource_data_sanitisation`, and `cancel_resource_work_order`.

**Do not restore the missing proposal files.** The active fresh-start rule requires the new database to begin with a newly designed migration sequence at 0001. For BP09, each writer must be specified anew from the original BP09 requirements, surviving acceptance SQL, current runtime call sites and cross-BP contracts. Before DDL can be authored, each writer needs a fresh exact signature, argument/result types, owner, authority action, BP37 tick rule, idempotency key, lock order, transaction boundary, append-only event contract, foreign keys, error outcomes and disposable acceptance assertion. Unknown details remain explicitly unresolved rather than inferred.

The current workflow's historical proposal invocations also need a future workflow redesign against the fresh migration set. Do not trigger a run merely to confirm the known missing-path condition, and do not edit unrelated workflow chains in this BP09 audit.


## 10.7 Fresh BP09 writer specification

The source-derived fresh writer inventory and per-family contract matrix are recorded in `docs/database/SALTWATER-BP09-FRESH-WRITER-SPECIFICATION-V1.md`. The matrix preserves the surviving read adapter contract, all 49 function names in the structural acceptance SQL, the reservation fixture's observable 11-input/event-return shape, and BP03/BP04/BP06/BP08/BP23/BP30/BP32/BP34/BP37/BP42 ownership constraints. It does not infer missing PostgreSQL types, signatures, lock order or transaction internals. Treat this as design-only; no writer DDL is migration-ready.

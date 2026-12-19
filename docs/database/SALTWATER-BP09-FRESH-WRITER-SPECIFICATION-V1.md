# BP09 Fresh Writer Specification V1

**Date:** 2026-12-19  
**Status:** SOURCE-DERIVED DESIGN DRAFT — NOT DDL, NOT MIGRATION-READY  
**Scope:** Re-specification of BP09 Police Resources writers for the fresh 0001-based database baseline.  
**Authority:** Active BP09 specification; surviving runtime and acceptance sources; BP30, BP37 and BP42 contracts.  
**Physical/logical ownership:** BP09 owns the resource domain; current surviving SQL acceptance and runtime contracts place resource objects in `sw_police`. Retain that namespace unless Architecture v2 records an explicit compatibility decision. Do not create `sw_resource`.

## 1. Purpose and hard boundaries

The current GitHub `main` tree contains no `db/proposals/` writer definitions. Historical BP09 proposal files are not to be restored or treated as migration inputs. The surviving acceptance SQL identifies writer names and observable behaviours, but does not provide complete PostgreSQL signatures, result types, lock ordering or transaction implementations.

This document translates the surviving requirements into a fresh writer inventory. It deliberately leaves unproven details unresolved. It is a design input to Architecture v2, not permission to author or apply DDL.

- Fresh migration numbering begins at `0001`; historical proposal numbers are not reused.
- Production Neon remains unchanged absent specific write approval and a measured artifact-size report.
- No resource catalogue, asset, stock, person, property, facility or other gameplay seed/import is implied.
- BP09 must not create person identities or exceed the BP03 population cap.
- No routine NPC/player approval workflow is added; existing NPC Director and domain authorities remain the actors.
- A reservation, allocation, issue, dispatch permission and operational readiness are distinct concepts.

## 2. Verified surviving contracts

### 2.1 Runtime read contract

`runtime/bp09_resource_service.py` is a read-only officer-facing adapter. It:
- accepts a trusted connection factory, `AuthorizationService`, officer principal UUID and purpose fixed to `police_workflow`;
- checks `bp09.resources.unit.read` against `police-resources:unit:{unit_id}`, expected officer principal and purpose;
- reads `sw_police.unit_resource_readiness`, `unit_resource_requirement`, `resource_model`, `resource_allocation` and `resource_asset`;
- redacts each returned field under `bp09.resources.read_field`;
- returns unit readiness and per-model minimum, allocated and serviceable quantities;
- fails closed on authorization denial and does not mutate resources.

The writer API must not be inferred from this read adapter. The fresh schema must preserve these read-side object/column contracts or explicitly version and update the adapter with corresponding tests.

### 2.2 Surviving lifecycle acceptance contract

`tests/pkg001/bp09_resource_lifecycle_acceptance.sql` names the following 49 function names and the corresponding resource object families. Its principal purpose is schema-object presence and selected structural checks, not invocation of every function or behavioural proof.

**Writer/function inventory found in that acceptance source:**

- Serialized asset/custody: `move_resource_asset`, `issue_resource_asset`, `return_resource_asset`.
- Inspection/defects/maintenance: `record_resource_asset_inspection`, `report_resource_asset_defect`, `open_resource_work_order`, `start_resource_work_order`, `complete_resource_work_order`, `resolve_resource_asset_defect`, `accept_resource_work_order`, `cancel_resource_work_order`.
- Calibration/vehicle: `record_resource_asset_calibration`, `record_vehicle_operation`.
- Stock/facility: `record_stock_movement`, `record_facility_use`.
- Exception/recall: `record_resource_exception`, `apply_resource_recall`, `close_resource_recall`, `expand_resource_recall_scope`.
- Digital entitlement/model policy: `change_digital_entitlement`, `digital_entitlement_allows`, `publish_resource_model_policy`.
- Reservations: `reserve_resource_asset`, `change_resource_asset_reservation`.
- Asset receipt: `record_resource_asset_receipt`, `resolve_resource_asset_receipt_discrepancy`, `accept_resource_asset_receipt`, `reject_resource_asset_receipt`, `record_resource_asset_receipt_inspection`.
- Stock receipt: `record_resource_stock_receipt`, `record_resource_stock_receipt_inspection`, `resolve_resource_stock_receipt_discrepancy`, `accept_resource_stock_receipt`, `reject_resource_stock_receipt`.
- Stock request/count: `record_stock_request`, `reserve_stock_request`, `issue_stock_request`, `release_stock_request_commitment`, `decide_stock_request`, `record_stocktake_count`, `reconcile_stocktake_variance`.
- External loans/diversion: `open_resource_external_loan`, `return_resource_external_loan`, `record_external_loan_escalation`, `assess_returned_external_loan_asset`, `divert_resource_asset_to_unit`, `return_diverted_resource_asset`.
- Substitute/sanitisation: `approve_stock_request_substitute`, `record_resource_data_sanitisation`.

The SQL also checks 63 named resource relations, selected event-subject structure/index, category catalogue, model/category FK, vehicle readiness output and a disposal trigger. This is structural evidence only; it is not 49 successful writer executions.

### 2.3 Reservation acceptance's observable contract

`tests/pkg001/bp09_asset_reservation_acceptance.sql` provides the clearest surviving writer call shape. The reservation function is called positionally with 11 values: reservation reference, asset reference, task reference, beneficiary reference, start tick, end tick, actor kind, authority reference, reason, source reference and idempotency token. The returned event value is assigned to a bigint variable. This proves the observed call arity and the test's event-return expectation, **not** exact PostgreSQL argument types or declared return type.

The acceptance asserts:
- same-key replay returns the original event;
- overlapping active reservations are rejected;
- direct asset-location change is blocked while reserved;
- a release and its dependent snapshot operation roll back atomically;
- reservation creation and its event roll back together on failure;
- release replay returns the original event;
- fulfilment is reflected in the status projection;
- reservation expiry is evaluated against simulation time;
- event history is append-only.

The test file is not evidence that its dedicated workflow has a verified completed run in the inspected audit. Do not mark its behavioural assertions run-verified on that basis.

## 3. Cross-blueprint invariants

| Contract | BP owner | BP09 writer obligation |
|---|---|---|
| Person identity and 10,000 living-population cap | BP03 | Reference canonical person IDs only. Never create duplicate people or count an asset/entitlement as a person. |
| Property/building/facility identity | BP02/BP04 | Store typed references to canonical property/building/facility records. Do not create or claim ownership of premises. |
| Employment/separation | BP06 | Validate current personnel relationship through the owning interface; recover issued assets through BP09 custody records. |
| Unit membership and duty eligibility | BP08 | Check current unit membership where issue/use policy requires it; do not author BP08 roster or membership. |
| Incident/case/evidence identity | BP11/BP12/BP15/BP16/BP23 | Keep typed references; evidence is not inventory until BP23 releases it under its own process. |
| Governance authority | BP30 | Every restricted mutation carries an exact authority decision/action/scope reference. Independent execution applies where the governing policy requires it. |
| Qualification | BP32 | Reference canonical qualification/eligibility; BP09 does not issue qualifications. |
| Procurement/contract | BP34 | Consume procurement/contract references; do not own purchase orders or payments. |
| Canonical simulation time | BP37 | Use the authoritative committed tick/effective-time semantics. No host clock or wall-clock progression. |
| Persistence/recovery | BP38/BP39 | Preserve canonical records, event history and deterministic projections under the single persistence/recovery authority. |
| Authorization/access/audit | BP42 | Deny by default; authorize principal + action + resource + purpose + context at the owning service/data boundary; redact before disclosure. |
| Evidence/QA/change | BP43/BP44 | Preserve traceable acceptance and controlled configuration; do not self-certify untested behaviour. |

### 3.1 Time and pause

BP37 is the sole simulation clock. Every time-sensitive mutation must bind to a committed simulation tick and reject while paused, absent or otherwise outside the permitted active advancement boundary. A scheduled expiry or due time becomes eligible only through BP37/BP35 execution; a database writer must not advance time, run NPC work or perform offline catch-up. Effective time, occurred time and recorded/committed time must remain distinct where the domain requires them.

### 3.2 Authorization

BP42 requires a decision over principal, action, resource, purpose, context/effective time and policy version. A role, rank, UI state or caller-supplied actor label is not sufficient authority. The legacy reservation fixture passes actor labels and authority references as arguments; fresh design must verify these against trusted session/principal and BP30/BP42 services rather than trusting caller text. Authorization failure or unavailable policy evaluation must fail closed. Record attributable allow/deny audit outcomes without leaking protected data.

### 3.3 Atomicity and history

For each mutation, domain state, canonical simulation event, idempotency outcome and dependent projection/snapshot update must commit or roll back together where the acceptance contract requires atomicity. Event/audit history is append-only; current-state tables/projections are rebuildable from canonical facts where the approved persistence design requires it. Do not assume lock order, isolation level or concurrency strategy from the surviving acceptance SQL; specify them per writer before DDL.

## 4. Fresh writer specification matrix

Status vocabulary:
- **Observed:** directly supported by surviving source.
- **Required:** directly stated by active BP09/cross-BP contract.
- **Unresolved:** not established by current source; must be decided before migration-ready DDL.
- **Not inferred:** no invented signature, PostgreSQL type, lock order or transaction algorithm.

| Writer family / functions | Required state transition and safeguards | Idempotency / event | Foreign-owner references | Unresolved before DDL |
|---|---|---|---|---|
| Asset custody — `move_resource_asset`, `issue_resource_asset`, `return_resource_asset` | Record location/custody changes; issue only serviceable asset in allocated unit pool to eligible current unit member; return restores recorded pre-issue location but does not certify serviceability. Active reservation blocks movement/issue. | Stable command key and immutable custody event required; exact key scope unresolved. | BP03 person; BP08 unit/member; BP30 authority; BP37 tick; BP42 principal. | Exact args/results/types; custody acknowledgement rules; lock order across asset/allocation/reservation; return authority action; event schema. |
| Inspection/defect — `record_resource_asset_inspection`, `report_resource_asset_defect` | Immutable inspection/defect evidence; failed inspection and safety-critical defect quarantine/unserviceable; major/minor restrictions applied; passing inspection alone does not clear quarantine or close defects. | Append-only inspection/defect facts; command replay contract unresolved. | BP30/BP37/BP42; BP23 only for separately owned evidence. | Defect taxonomy, severity enum, inspection payload, assessor identity, exact state projection rules and result types. |
| Work order — `open_resource_work_order`, `start_resource_work_order`, `complete_resource_work_order`, `resolve_resource_asset_defect`, `accept_resource_work_order`, `cancel_resource_work_order` | Separate open/start/complete/accept/cancel transitions. Completion leaves asset in maintenance. Return-to-service acceptance requires post-completion passed inspection, no unresolved defects, no open personnel custody, required calibration current and BP30 authority. | Append-only work-order events; stock consumption is not erased by cancellation. | BP30/BP37/BP42; BP32 qualification if a policy requires a qualified technician; BP06 custody/person status. | Exact transition graph, allowed cancellation points, work/parts accounting, signatures, concurrency locks and error catalogue. |
| Calibration — `record_resource_asset_calibration` | Immutable certificate/result, provider/technician, as-found/as-left readings and tolerance; failed/out-of-tolerance/expired/missing required calibration blocks serviceability/acceptance. | Immutable calibration records; expiry projection derived using BP37 tick. | BP32 qualification; BP30/BP37/BP42. | Measurement representation/units, tolerance precision, calibration standard version, interval semantics and function types. |
| Vehicle — `record_vehicle_operation` | Append usage/refuel/recharge/roadworthiness; odometer monotonic; energy cannot exceed configured capacity; vehicle resource readiness considers condition, inspection, critical defects and energy reserve. This projection is not dispatch authorization. | Immutable vehicle operation events and idempotent command handling required; exact replay key unresolved. | BP10/BP11 dispatch gates; BP08 crew; BP32 driver eligibility; BP30/BP37/BP42. | Operation kind/value schema, units, odometer/energy constraints, lock ordering, result type. |
| Stock — `record_stock_movement` | Controlled receipt/issue/reasoned adjustment; non-negative quantities; lot expiry and FEFO issue; pending receipts excluded from on-hand stock. | Append-only stock ledger; duplicate source event protection required. | BP34 procurement; BP30/BP37/BP42. | UOM/quantity precision, lot selection/locking, correction/void policy, exact idempotency and transaction rules. |
| Facility use — `record_facility_use` | Controlled police use, agreement/occupancy, room function, access class, custodian, permitted resource categories and operational state; BP09 does not create facility/property identity. | Append-only facility-use history. | BP02/BP04 property/building/facility; BP30/BP37/BP42. | Canonical FK target and reference type; effective period/overlap policy; closure/utility failure interface. |
| Exception — `record_resource_exception` | Record loss/theft/damage/recovery/write-off/disposal; recovery returns only to quarantine; write-off/disposal cannot reactivate asset. | Idempotent exception command and append-only events required. | BP23 evidence where attached; BP30/BP37/BP42. | Case/exception state machine, required evidence, disposition policy, disposal gate payload and exact function contract. |
| Recall — `apply_resource_recall`, `expand_resource_recall_scope`, `close_resource_recall` | Campaign/targets; complete model/item scope snapshot at a BP37 tick; frozen target population; closure only after exact target-action reconciliation and documented outcome; closure does not release quarantine. | Immutable target actions and closure; per-target stable replay/provenance identifiers. | BP30/BP37/BP42; BP23 evidence references. | Scope snapshot locking, target enumeration isolation, hash algorithm/version, closure transaction and exact return contracts. |
| Digital entitlement — `change_digital_entitlement`, `digital_entitlement_allows` | Catalogue and grant/suspend/reinstate/revoke lifecycle; enforce capacity, subject/scope and tick validity; no credentials/secrets stored. | Append-only entitlement change history; replay semantics unresolved. | BP03 person or service principal; BP30/BP37/BP42. | Subject polymorphism/reference design, capacity concurrency, exact allow-function semantics and result type. |
| Model policy — `publish_resource_model_policy` | Immutable versioned operating policy; provenance/effective dates; explicit approval; superseded policy closes once; do not seed assumed calibration/maintenance standards. | Versioned immutable publication and supersession event. | BP30/BP37/BP42; BP32 qualification reference. | Policy schema/version ordering, effective-date overlap and publication result. |
| Asset reservation — `reserve_resource_asset`, `change_resource_asset_reservation` | Time-bounded reservation of serialized asset for task/beneficiary; reject overlap; active reservation blocks movement/lifecycle change; fulfil/release before issue/movement; reservation starts at current tick. | Observed fixture: 11 positional inputs for reserve; event value returned into bigint; same-key replay returns original event. Release replay and rollback asserted. | BP03 beneficiary; BP11/BP12/BP15 task reference as applicable; BP30 authority; BP37 tick; BP42 principal. | Exact PostgreSQL types/signature/result, trusted actor derivation, inclusive/exclusive interval boundary, expiry rule, locking/exclusion strategy and full transaction boundary. |
| Asset receipt — `record_resource_asset_receipt`, `record_resource_asset_receipt_inspection`, `resolve_resource_asset_receipt_discrepancy`, `accept_resource_asset_receipt`, `reject_resource_asset_receipt` | Stage receipt before asset registration; record supplier/transferor, condition, location, ownership component, warranty/service refs and discrepancies; acceptance requires resolved discrepancies and passing/latest inspection or explicitly unnecessary inspection; duplicate manufacturer serial rejected; pending/rejected receipt creates no operational asset. | Stable receipt identity and append-only inspection/discrepancy/decision history. | BP34 procurement/contract; BP02/BP04 location/property; BP30/BP37/BP42. | Receipt source identity, serial normalization, ownership model, inspection ordering and exact acceptance transaction. |
| Stock receipt — `record_resource_stock_receipt`, `record_resource_stock_receipt_inspection`, `resolve_resource_stock_receipt_discrepancy`, `accept_resource_stock_receipt`, `reject_resource_stock_receipt` | Pending quantity excluded from inventory; latest inspection, condition and discrepancy gate; acceptance posts stock movement exactly once; expiry rechecked; positive receipt event only for accepted staged receipt. | Unique accepted receipt posting; immutable inspection/discrepancy/decision history. | BP34 procurement; BP30/BP37/BP42. | Quantity/UOM rules, partial acceptance, discrepancy state, transaction coupling to stock ledger. |
| Stock request/count — `record_stock_request`, `decide_stock_request`, `reserve_stock_request`, `issue_stock_request`, `release_stock_request_commitment`, `record_stocktake_count`, `reconcile_stocktake_variance` | Request/line/commitment lifecycle; reserve/issue/release commitments; stocktake variance reconciled without rewriting historical movement. | Request and stock event history; replay/duplicate protection required. | BP08 unit; BP30/BP37/BP42; BP34 where purchase commitment is referenced. | Request state graph, partial fulfilment, quantity locking, adjustment authorization, exact writer signatures. |
| External loan/diversion — `open_resource_external_loan`, `return_resource_external_loan`, `record_external_loan_escalation`, `assess_returned_external_loan_asset`, `divert_resource_asset_to_unit`, `return_diverted_resource_asset` | Record external custody and overdue escalation; returned asset requires assessment; unit diversion is controlled and reversible without erasing custody history. | Append-only loan/diversion event streams; stable command identity. | BP03 person/organization identity as applicable; BP04 organization; BP08 units; BP30/BP37/BP42. | External-party reference owner, due tick/escalation schedule, damage/return assessment state and lock order. |
| Substitute — `approve_stock_request_substitute` | Approval must preserve original requested item and quantities, enforce matching UOM and append-only approval/replay order. | Append-only substitute approval/history; exact idempotency contract to be recovered from current source test assertions. | BP30/BP37/BP42. | Allowed conversion rules, approver scope, function signature and exact SQL behaviour (current inspected tests are source-contract tests). |
| Sanitisation — `record_resource_data_sanitisation` | Record data-bearing asset sanitisation as a controlled prerequisite to permitted disposal/reassignment; preserve disposal gate. | Immutable sanitisation record and provenance. | BP30/BP37/BP42; BP23 evidence if a certificate is evidence-owned. | Sanitisation standards, verifier identity/qualification, exact relation to disposal trigger and result. |

## 5. Common writer envelope — proposal, not a signature

Every restricted writer should be designed around a common conceptual envelope:
1. authenticated principal/session supplied by trusted service context (not caller-supplied actor text);
2. exact BP09 action and target resource;
3. owning-domain command payload;
4. BP30 authority decision reference where required;
5. BP37 committed tick/effective-time context;
6. idempotency key and source/correlation reference;
7. purpose and provenance;
8. atomic domain event and state/projection update.

This is a logical checklist only. Do not implement a generic SQL wrapper or force identical signatures on unlike domain commands. Exact parameter types, result types, grants, function ownership and security-definer/invoker choice remain unresolved per function.

## 6. Acceptance design required before DDL

For each writer, the migration-ready specification must include:
- exact function name, PostgreSQL signature, parameter/result types and nullability;
- source requirement/scenario IDs and owning domain;
- authenticated principal, exact BP42 action/resource/purpose and BP30 authority requirement;
- BP37 running/player-present tick rule and effective-time semantics;
- idempotency scope, replay result and conflicting-key behaviour;
- lock set/order, isolation assumptions, transaction boundary and rollback assertions;
- canonical event type/subject/provenance and append-only enforcement;
- FK targets owned by BP02/BP03/BP04/BP06/BP08/BP11/BP12/BP15/BP16/BP23/BP30/BP32/BP34/BP37/BP38/BP39/BP42 as applicable;
- state transition table, check/exclusion/unique constraints and projection rebuild rule;
- denial, stale authority, paused clock, expired reservation, duplicate, conflict and unavailable dependency outcomes;
- disposable PostgreSQL tests with both positive and negative behavioural assertions.

The existing reservation SQL provides a starting set of behavioural assertions. The lifecycle acceptance SQL remains a structural gate and must not be relabelled as behavioural coverage. The substitute test remains source-contract evidence until a fresh disposable behavioural test exists.

## 7. Migration and workflow implications

- Fresh BP09 DDL must be placed in the approved new migration sequence beginning at `0001`, ordered after its real owner dependencies.
- The 49 function names above are a source-derived inventory, not an instruction to put all writers in one migration.
- The existing `pkg001-disposable-postgres.yml` references absent historical proposal paths. Do not run it expecting a meaningful current BP09 writer test, and do not restore those paths. Its future replacement/reconciliation must run the fresh migration sequence in disposable PostgreSQL.
- Keep the officer-facing read adapter contract operationally distinct from writer commands.
- Preserve one shared event engine, one canonical clock, one authorization authority and one persistence/recovery system.
- No workflow, production migration, seed or import is triggered by this document.

## 8. Open decisions and readiness

**Not migration-ready.** Blocking design work remains:
1. complete exact function contracts and typed FK owner map;
2. inspect all current BP09 acceptance and source-contract assertions line-by-line and map each to writer/negative case;
3. specify BP30 action codes and authority scopes for every restricted writer;
4. specify BP37 tick/pause/expiry boundary for every time-sensitive writer;
5. resolve BP42 principal derivation, grants, field redaction and audit schema;
6. specify lock ordering, transaction boundaries and idempotency for all writer families;
7. derive full fresh table/column/constraint/index catalogue from Architecture v2;
8. validate fresh migrations and writer behaviour only in disposable PostgreSQL.

No production Neon write, migration, import, Vercel operation or Render operation was performed in preparing this specification.

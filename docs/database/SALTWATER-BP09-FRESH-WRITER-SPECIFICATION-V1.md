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
- BP09 must not create duplicate person identities or bypass BP03's uncapped distinct-person ledger.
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
| Person identity and uncapped living-population ledger | BP03 | Reference canonical person IDs only. Never create duplicate people or count an asset/entitlement as a person. |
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


## 9. BP30 action vocabulary and BP42 principal binding — proposed contract

**This section is a proposal for the fresh BP09 integration, not a claim that these BP09 action grants or authority decisions already exist.** Current code proves the shared interfaces; it does not prove any BP09 writer is already wired to them.

### 9.1 Existing interfaces verified in current source

- `runtime/security.py` defines `PrincipalKind.OFFICER` as a distinct principal kind, alongside PLAYER, SERVICE and SYSTEM. `VerifiedSession` carries principal UUID, principal kind/status, session status, roles, active canonical person ID, authentication strength, policy version and correlation ID.
- `AuthorizationService.decide` verifies the opaque credential, checks session/principal state and validity, optional expected principal ID/kind and step-up requirements, then evaluates exact action, resource, purpose, principal/kind/role grants. It defaults to deny, explicit deny wins, provider failure denies, and every decision is audited.
- The BP09 reader currently requires a valid credential and calls actions `bp09.resources.unit.read` and `bp09.resources.read_field` for purpose `police_workflow`. This is an existing read contract only.
- `runtime/postgres_bp30_authority.py` verifies a BP30 decision through `sw_governance.decision_authorises(authority_ref, actor_ref, action, scope_kind, scope_ref, tick)`; the independent path uses `decision_execution_authorises` and requires distinct proposer, approver and executor. Both fail closed on database errors and denial.
- `runtime/bp42_game_access.py` is a separate compact player/NPC Director game-actor policy. It is not the officer-session authorization provider and must not be used as a substitute for `AuthorizationService` on officer-facing resource operations.
- `runtime/kernel.py` is the canonical tick authority. BP37 source says advancement requires RUNNING and sole-player-present; paused/stopped/recovering/safe-halted/player-absent states freeze time and due dispatch. The writer must read the trusted current tick; it must not accept a caller's tick as authoritative or advance time itself.

### 9.2 Principal-binding rules

| Actor class | BP42 binding | BP09 treatment |
|---|---|---|
| Player acting through an officer persona | Authenticated session principal kind `OFFICER`, active person reference and active officer/persona binding verified by trusted session adapter. The player account itself is not silently substituted for the officer principal. | Permit only actions granted to that principal/role, current unit/personnel relationship and purpose. |
| NPC officer | A distinct officer principal/session or a narrowly scoped service-mediated delegation that preserves the NPC officer as the domain actor and the NPC Director/service as the invoking service. | Never fabricate an officer credential or trust an `actor_ref` string from a command payload. |
| NPC Director | Distinct `SERVICE` principal for the Director workload, with declared purpose and restricted scopes; it is not an `OFFICER` and does not inherit officer grants. | May coordinate an NPC command only through an explicit delegated/owner-authorised path; cannot self-grant BP30 authority or impersonate the officer. |
| System/runtime worker | Distinct `SYSTEM` or `SERVICE` principal, narrowly scoped to a non-human system purpose. | Only deterministic owner-handler work already authorized by the owning domain; no blanket resource-management permission. |
| Administrator/operator/developer/test | Their own BP42 principal kinds and environment constraints. | No automatic in-game authority from technical access. Test principals are restricted to disposable PostgreSQL fixtures. |

For every protected writer, derive the actor from a verified BP42 session or an explicit trusted service delegation. Bind the canonical BP03 person ID and BP08 unit membership where the operation requires an officer. Check principal status, session status, session expiry, role/assignment and revocation at point of action. The caller must not be able to choose the principal UUID, principal kind, active person, role, or authority holder by supplying text fields.

The BP42 session's real security-time expiry is not BP37 game time. Both are checked independently: session validity under security time, and operation eligibility under the current committed simulation tick.

### 9.3 Proposed BP42 action IDs and resource scopes

The following action IDs are proposed canonical identifiers for grants and audit. They are deliberately operation-specific rather than a broad `bp09.resource.write` permission. Resource scopes use stable BP09 resource identities; exact final URI grammar must be aligned with the fresh schema before implementation.

| Writer(s) | Proposed BP42 action | Proposed resource scope | Purpose |
|---|---|---|---|
| `move_resource_asset` | `bp09.resource.asset.move` | `police-resources:asset:{asset_id}` | `police_resource_management` |
| `issue_resource_asset` | `bp09.resource.asset.issue` | `police-resources:asset:{asset_id}` | `police_resource_management` |
| `return_resource_asset` | `bp09.resource.asset.return` | `police-resources:asset:{asset_id}` | `police_resource_management` |
| `record_resource_asset_inspection` | `bp09.resource.asset.inspect` | `police-resources:asset:{asset_id}` | `police_resource_maintenance` |
| `report_resource_asset_defect` | `bp09.resource.asset.report_defect` | `police-resources:asset:{asset_id}` | `police_resource_maintenance` |
| `open_resource_work_order` | `bp09.resource.work_order.open` | `police-resources:work-order:{work_order_id}` | `police_resource_maintenance` |
| `start_resource_work_order` | `bp09.resource.work_order.start` | `police-resources:work-order:{work_order_id}` | `police_resource_maintenance` |
| `complete_resource_work_order` | `bp09.resource.work_order.complete` | `police-resources:work-order:{work_order_id}` | `police_resource_maintenance` |
| `resolve_resource_asset_defect` | `bp09.resource.asset.resolve_defect` | `police-resources:asset:{asset_id}` | `police_resource_maintenance` |
| `accept_resource_work_order` | `bp09.resource.work_order.accept` | `police-resources:work-order:{work_order_id}` | `police_resource_maintenance` |
| `cancel_resource_work_order` | `bp09.resource.work_order.cancel` | `police-resources:work-order:{work_order_id}` | `police_resource_maintenance` |
| `record_resource_asset_calibration` | `bp09.resource.asset.calibrate` | `police-resources:asset:{asset_id}` | `police_resource_maintenance` |
| `record_vehicle_operation` | `bp09.resource.vehicle.record_operation` | `police-resources:vehicle:{asset_id}` | `police_vehicle_operation` |
| `record_stock_movement` | `bp09.resource.stock.record_movement` | `police-resources:stock-lot:{lot_id}` | `police_stock_management` |
| `record_facility_use` | `bp09.resource.facility.record_use` | `police-resources:facility:{facility_id}` | `police_facility_management` |
| `record_resource_exception` | `bp09.resource.asset.record_exception` | `police-resources:asset:{asset_id}` | `police_resource_disposition` |
| `apply_resource_recall` | `bp09.resource.recall.apply` | `police-resources:recall:{recall_id}` | `police_resource_recall` |
| `expand_resource_recall_scope` | `bp09.resource.recall.expand_scope` | `police-resources:recall:{recall_id}` | `police_resource_recall` |
| `close_resource_recall` | `bp09.resource.recall.close` | `police-resources:recall:{recall_id}` | `police_resource_recall` |
| `change_digital_entitlement` | `bp09.resource.entitlement.change` | `police-resources:entitlement:{entitlement_id}` | `police_resource_entitlement` |
| `digital_entitlement_allows` | `bp09.resource.entitlement.check` | `police-resources:entitlement:{entitlement_id}` | `police_resource_entitlement_check` |
| `publish_resource_model_policy` | `bp09.resource.model_policy.publish` | `police-resources:model:{model_id}` | `police_resource_policy` |
| `reserve_resource_asset` | `bp09.resource.asset.reserve` | `police-resources:asset:{asset_id}` | `police_resource_reservation` |
| `change_resource_asset_reservation` | `bp09.resource.asset.reservation_change` | `police-resources:reservation:{reservation_id}` | `police_resource_reservation` |
| `record_resource_asset_receipt` | `bp09.resource.asset_receipt.record` | `police-resources:asset-receipt:{receipt_id}` | `police_resource_receiving` |
| `record_resource_asset_receipt_inspection` | `bp09.resource.asset_receipt.inspect` | `police-resources:asset-receipt:{receipt_id}` | `police_resource_receiving` |
| `resolve_resource_asset_receipt_discrepancy` | `bp09.resource.asset_receipt.resolve_discrepancy` | `police-resources:asset-receipt:{receipt_id}` | `police_resource_receiving` |
| `accept_resource_asset_receipt` | `bp09.resource.asset_receipt.accept` | `police-resources:asset-receipt:{receipt_id}` | `police_resource_receiving` |
| `reject_resource_asset_receipt` | `bp09.resource.asset_receipt.reject` | `police-resources:asset-receipt:{receipt_id}` | `police_resource_receiving` |
| `record_resource_stock_receipt` | `bp09.resource.stock_receipt.record` | `police-resources:stock-receipt:{receipt_id}` | `police_resource_receiving` |
| `record_resource_stock_receipt_inspection` | `bp09.resource.stock_receipt.inspect` | `police-resources:stock-receipt:{receipt_id}` | `police_resource_receiving` |
| `resolve_resource_stock_receipt_discrepancy` | `bp09.resource.stock_receipt.resolve_discrepancy` | `police-resources:stock-receipt:{receipt_id}` | `police_resource_receiving` |
| `accept_resource_stock_receipt` | `bp09.resource.stock_receipt.accept` | `police-resources:stock-receipt:{receipt_id}` | `police_resource_receiving` |
| `reject_resource_stock_receipt` | `bp09.resource.stock_receipt.reject` | `police-resources:stock-receipt:{receipt_id}` | `police_resource_receiving` |
| `record_stock_request` | `bp09.resource.stock_request.record` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `decide_stock_request` | `bp09.resource.stock_request.decide` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `reserve_stock_request` | `bp09.resource.stock_request.reserve` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `issue_stock_request` | `bp09.resource.stock_request.issue` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `release_stock_request_commitment` | `bp09.resource.stock_request.release_commitment` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `record_stocktake_count` | `bp09.resource.stocktake.record_count` | `police-resources:stock-lot:{lot_id}` | `police_stocktake` |
| `reconcile_stocktake_variance` | `bp09.resource.stocktake.reconcile` | `police-resources:stocktake:{stocktake_id}` | `police_stocktake` |
| `open_resource_external_loan` | `bp09.resource.external_loan.open` | `police-resources:external-loan:{loan_id}` | `police_resource_external_custody` |
| `return_resource_external_loan` | `bp09.resource.external_loan.return` | `police-resources:external-loan:{loan_id}` | `police_resource_external_custody` |
| `record_external_loan_escalation` | `bp09.resource.external_loan.escalate` | `police-resources:external-loan:{loan_id}` | `police_resource_external_custody` |
| `assess_returned_external_loan_asset` | `bp09.resource.external_loan.assess_return` | `police-resources:external-loan:{loan_id}` | `police_resource_external_custody` |
| `divert_resource_asset_to_unit` | `bp09.resource.asset.divert_unit` | `police-resources:asset:{asset_id}` | `police_resource_management` |
| `return_diverted_resource_asset` | `bp09.resource.asset.return_diversion` | `police-resources:asset:{asset_id}` | `police_resource_management` |
| `approve_stock_request_substitute` | `bp09.resource.stock_request.approve_substitute` | `police-resources:stock-request:{request_id}` | `police_stock_request` |
| `record_resource_data_sanitisation` | `bp09.resource.asset.record_sanitisation` | `police-resources:asset:{asset_id}` | `police_resource_disposition` |

These action IDs and purposes are a proposed vocabulary to be reviewed against the fresh BP44-controlled configuration catalogue. They are not active grants. Do not create blanket wildcard grants over `police-resources:*` for mutating actions. Field reads remain separately authorized with `bp09.resources.read_field`; the current reader's `police_workflow` purpose is retained unless a separately tested versioned read-purpose change is approved.

### 9.4 BP30 authority decision mapping

BP30 action strings are independent from BP42 permission action strings. A BP42 allow means the authenticated principal may request the operation; it does not prove the operation has the required governance approval. Conversely, a BP30 decision does not bypass BP42.

Use `decision_authorises` with the exact proposed BP30 action and resource scope below only for transitions whose BP09 requirements call for governance authority. The current BP30 resolver accepts action, scope kind, scope reference and current tick. It does not itself authenticate the BP42 principal; the writer adapter must bind the verified actor to the BP30 holder/executor reference.

| Operation class | Proposed BP30 action | Scope kind/reference | BP30 gate |
|---|---|---|---|
| Asset movement, issue, return, diversion | `resource_asset_move`, `resource_asset_issue`, `resource_asset_return`, `resource_asset_diversion` | `resource_asset` / canonical asset ID | Required for controlled custody/issue/transfer decisions; ordinary location projections are not authority. |
| Reservation create/release/fulfil | `resource_asset_reservation`, `resource_asset_reservation_change` | `resource_asset` or `resource_reservation` / canonical ID | Required for reservation approval/release/fulfilment; exact actor/requester/approver separation policy to be configured. |
| Maintenance and serviceability | `resource_work_order_open`, `resource_work_order_start`, `resource_work_order_complete`, `resource_work_order_accept`, `resource_work_order_cancel`, `resource_asset_inspection`, `resource_asset_defect`, `resource_asset_calibration` | `resource_asset` or `resource_work_order` / canonical ID | Required for controlled lifecycle/acceptance decisions; routine factual inspection entry may use the narrower BP42 grant if BP09 policy does not require separate approval. |
| Stock receipt/movement/request/count | `resource_stock_receipt_accept`, `resource_stock_movement`, `resource_stock_request_decide`, `resource_stock_request_substitute`, `resource_stocktake_reconcile` | `resource_stock_lot`, `resource_stock_request` or `resource_stocktake` / canonical ID | Required for acceptance, adjustment, decision, substitute and variance reconciliation; count observation is not itself an adjustment. |
| Facility use | `resource_facility_use` | `resource_facility` / canonical facility ID | Required for restricted facility-use/occupancy decisions; BP04 remains premises owner. |
| Exception/disposition/sanitisation | `resource_asset_exception`, `resource_asset_writeoff`, `resource_asset_disposal`, `resource_asset_sanitisation` | `resource_asset` / canonical asset ID | Required for loss/write-off/disposal and controlled sanitisation. Recovery remains quarantine-only. |
| Recall | `resource_recall_apply`, `resource_recall_close` | `resource_recall` / canonical recall ID | Required for campaign application/closure; target expansion is constrained by approved campaign scope and frozen population. |
| Model policy | `resource_model_policy_publish` | `resource_model` / canonical model ID | Required for publication and supersession of versioned operating policy. |
| Digital entitlement | `resource_entitlement_change` | `resource_entitlement` / canonical entitlement ID | Required for grant/suspend/reinstate/revoke when governance policy marks the change privileged. |
| External custody | `resource_external_loan_open`, `resource_external_loan_return`, `resource_external_loan_escalation` | `resource_external_loan` / canonical loan ID | Required for loan opening/return and escalation decisions; external borrower receives no police authority. |

This is a proposed action/scope map, not a claim that these action codes exist in current BP30 configuration. For writers that record observations (for example defect report, inspection evidence, stocktake count or receipt discrepancy), do not force a separate approval if the BP09 requirement does not require one; BP42 still authorizes the actor and BP30 authority is checked for the consequential controlled transition. Every restricted writer must have a documented yes/no BP30 requirement before DDL. Where independent approval/execution is required, use `decision_execution_authorises` and distinct proposer, approver and executor; do not apply that separation rule indiscriminately to routine NPC actions.

### 9.5 BP37 trusted tick contract

1. The runtime obtains the current committed tick and lifecycle state from the canonical kernel/time service. No writer accepts a client-selected tick as authoritative.
2. Any writer that changes in-world state is rejected unless the runtime is active, running and the sole player is present, except narrowly defined owner-approved recovery/reconciliation transitions explicitly permitted by BP37/BP39.
3. The writer does not increment the clock. The caller/Simulation Director advances through the existing kernel; the mutation records the current committed tick.
4. BP30 authority is checked against that same current tick. A decision effective in a different tick, expired, suspended or revoked is rejected.
5. Reservation, loan, recall, maintenance and entitlement expiry are computed only from BP37 tick. Pausing freezes them; no host-time catch-up occurs.
6. Session issue/expiry and credential revocation remain BP42 security-time controls and continue to be checked independently of simulation pause.
7. All state, event, idempotency and dependent projection changes are atomic. A failed writer leaves the last committed domain state and BP37 watermark unchanged.

### 9.6 Implementation acceptance cases added to the design

For every mutating writer, the fresh disposable PostgreSQL acceptance must prove:
- correct BP42 officer principal and exact action/resource/purpose grant succeeds;
- player-only, NPC Director, service, system, test, wrong-officer and inactive/revoked-session identities cannot impersonate an officer;
- missing grant, explicit deny, wrong purpose, wrong resource, expired session, unavailable verifier/provider and insufficient step-up fail closed;
- canonical active-person and required BP08 unit membership checks use owner data, not caller claims;
- missing, wrong-action, wrong-scope, wrong-holder, expired, suspended or revoked BP30 decision is denied where BP30 is required;
- independent execution rejects proposer=approver, approver=executor or proposer=executor where that gate applies;
- paused, stopped, recovering, safe-halted or player-absent runtime rejects ordinary mutations; caller-supplied future/past tick is ignored/rejected;
- BP37 tick and BP30 effective tick are identical at commit;
- a session may remain security-valid while the game is paused, but this does not permit world mutation;
- denied attempts are auditable without writing domain state; successful domain event and state change commit atomically;
- explicit deny always wins over allow, and no broad read grant permits a write.

## 10. Readiness outcome

The BP09 action/principal/time contract is now substantially specified at the design level, but is still **not migration-ready**. Before DDL:
1. BP44 must approve/freeze the exact action IDs, purposes and resource URI grammar.
2. BP30 must confirm which action rows require a governance decision, and which require independent execution.
3. BP42 must define trusted officer-session and NPC Director service/delegation adapters for BP09 writes; the existing reader alone does not prove writer integration.
4. BP08/BP06 must supply authoritative membership/personnel validation interfaces for issue and custody recovery.
5. BP37 kernel adapter must expose a single atomic current-tick/lifecycle snapshot to each writer transaction.
6. Disposable acceptance must exercise every action family and the negative cases above.

No BP30 grant, BP42 policy, runtime writer, migration, production database write or deployment is created by this design update.


## 11. BP06 personnel and BP08 unit-eligibility interface reconciliation (2026-12-19)

This section records a source-level interface audit of the current `main` tree. It distinguishes executable Python contracts from SQL names referenced by runtime code or historical dependency metadata. It does not restore missing proposal SQL or approve new DDL.

### 11.1 BP06 — verified personnel eligibility interface

**A concrete reusable BP06 verifier already exists:** `runtime/postgres_security.py` defines `PostgresPersonnelReferenceVerifier`.

Observed contract:
- Callable inputs are `person_id: int` and `personnel_ref: str`.
- The personnel reference must parse as a canonical UUID string.
- It queries `sw_police.personnel_service_current`.
- It requires the same `person_id` and `personnel_id`, `service_status='active'`, `personnel_category='sworn_officer'` and `service_state='active'`.
- Invalid identifiers return false; database errors propagate, so protected work fails closed.
- The class documentation says the person ID must originate from the verified authentication session, not caller-supplied command text.

A second existing contract, `PostgresOfficerSessionVerifier`, accepts an officer session only when the persisted session's active person has an active sworn-officer service row in the same `personnel_service_current` view. The underlying session verifier also binds the session's principal person to its active person; the officer principal cannot switch dossiers.

**BP09 consequence:** reuse these existing BP06 verifiers for the human/officer session and personnel dossier check. Do not introduce a parallel BP09 personnel table, duplicate active-service logic, or accept a caller-selected person/personnel pair as trusted identity. A resource operation that is valid for civilian staff or a non-officer role needs a separately specified BP06 category/authority rule; the current verifier is explicitly sworn-officer-only.

**Unavailable evidence:** the current tree's pinned BP07 dependency contract names `sw_police.personnel`, `sw_police.personnel_service_engagement` and `sw_police.personnel_service_current`, but points to historical `db/proposals/0024...` and `0211...` files that are absent from current `main`. The live production database was separately observed to have no user tables. Thus these names and the executable verifier establish the expected interface, not a presently installed production relation.

### 11.2 BP08 — verified roster eligibility behaviour, but no reusable public membership adapter

The current executable BP08 scheduler is `runtime/bp08_roster_scheduler.py`.

Observed behaviour:
- It obtains the acting command personnel and authority reference from `sw_police.unit_command_roles_at_tick(world_tick)`; it does not trust a command-supplied actor.
- It reads shortfalls from `sw_police.roster_coverage_shortfalls_at_tick(world_tick)`.
- Candidate selection joins `sw_police.roster_slot_npc_candidates_at_tick(world_tick)` to `sw_police.roster_slot_eligibility_at_tick(world_tick)` on shift, coverage slot and personnel ID.
- It additionally requires an active BP06 personnel row (`sw_police.personnel.service_status='active'`) and an active NPC career episode (`career_episode.player_id IS NULL`, `career_status='active'`).
- It checks overlapping assigned shifts and prior slot assignments before filling an existing vacancy.
- It calls the existing controlled assignment writer `sw_police.assign_roster_slot_npc` and uses a deterministic source/idempotency reference for vacancy repair.
- It never manufactures missing coverage slots or replaces an incumbent merely because an eligibility projection excludes occupied posts.

The pinned BP07 dependency contract separately identifies `sw_police.unit_membership` and `sw_police.unit_roster_at_tick(uuid,text,bigint)` as BP08-owned interfaces. However, the current runtime tree exposes no standalone Python BP08 membership verifier/port. The roster scheduler's eligibility projections are the strongest surviving executable evidence, but they are internal roster-planning SQL interfaces, not a proven general-purpose BP09 custody/issue membership API.

**BP09 consequence:** for a resource operation requiring current unit membership, use a BP08-owned authoritative check at the operation's trusted current tick. The exact callable interface and whether `unit_roster_at_tick` is the approved general reader remain unresolved. Do not directly query a guessed column layout in `unit_membership`, copy BP08 eligibility rules into BP09, or treat an active assignment as equivalent to membership.

### 11.3 BP09 writer-family eligibility matrix

| BP09 operation family | BP06 check | BP08 check | Current readiness |
|---|---|---|---|
| Asset issue to an officer | Verified active sworn officer/session and dossier binding | Verify current membership in the receiving unit if the issue is unit-scoped | BP06 adapter exists; BP08 reusable membership adapter not evidenced |
| Asset return / custody recovery | Verify the returning actor/session where the return is actor-attributed; do not require current active service for an independently verified return/receipt unless BP09 policy says otherwise | Validate receiving custodian/unit only when custody is assigned to a unit | Conditional; returner and receiving-custodian policy must be explicit |
| Asset movement / diversion | Verify the responsible officer/service actor when human-attributed | Validate source and destination unit authority/membership where a unit is the custodian | BP06 reusable; BP08 general check unresolved |
| Reservation | Verify requester/holder only when BP09 policy restricts reservation to serving personnel | Validate unit scope when the reservation is unit-bound | Not a universal membership requirement; exact reservation policy remains open |
| Inspection, defect, maintenance, calibration | Verify the actor's current role/qualification under the relevant owner; BP06 sworn status alone is insufficient proof of technical qualification | Unit membership only if the work order or assigned asset is unit-restricted | Requires BP32 qualification interface where applicable; do not infer skill from rank |
| Receipt, stock, recall, model policy, sanitisation, disposal | Verify an attributable actor and applicable BP30 authority; do not impose officer-only identity on system/vendor-originated facts without a BP09 requirement | Usually no unit membership unless the target record is unit-scoped | Operation-specific; no blanket officer gate |
| External loan | Verify the police custodian/approver; external borrower is not a police officer principal | Validate police unit custodian where assigned | BP08 adapter unresolved for unit custody |

### 11.4 Fresh writer contract decisions

1. BP06 officer identity validation shall call the existing session/personnel verifiers; the BP09 writer shall not accept a caller-provided identity as authoritative.
2. BP06's active sworn-officer verifier is not a universal actor eligibility rule for every BP09 writer. System, service, NPC-mediated, civilian and external-party records require distinct, owner-approved actor pathways.
3. BP08 membership shall be checked only for operations whose target/custodian is unit-scoped. BP08 membership, roster assignment, command authority and shift eligibility remain distinct concepts.
4. The check must be evaluated against the same trusted BP37 current tick used for the resource mutation and BP30 decision. A caller-provided tick cannot select historical membership.
5. The BP09 transaction must fail closed if the BP08 owner interface is unavailable or cannot establish the required membership/custodian relationship.
6. Do not create a BP09-owned mirror of personnel or unit membership. Persist only the BP09 event's owner references and the result/provenance required by its approved audit contract.

### 11.5 Remaining blockers before writer DDL

- BP08 must designate or expose the supported membership/custodian reader contract, including input types, output fields, effective-tick semantics and treatment of temporary attachments.
- BP09 must decide which asset/stock/facility operations are personally attributed, unit-custodied, service-originated or external-party-originated; officer-only checks must not be applied indiscriminately.
- BP32 qualification verification is still required for maintenance/calibration tasks where the BP09 rule demands certified competence.
- The old SQL definitions remain absent, and the live production database has no installed application schema. No exact physical function signature, lock order, RLS policy or transaction implementation is inferred here.

**Disposition:** BP06 has a reusable executable personnel verifier. BP08 has executable roster eligibility and assignment behaviour, but no proven reusable BP09 membership/custodian adapter. The BP09 writer specification is therefore improved but remains **not migration-ready**. No production database write, migration, import, deployment or workflow run was performed.


## 12. BP32 qualification and BP04 facility ownership reconciliation (2026-12-19)

This section reconciles the surviving BP32, BP06, BP08 and BP04 source contracts relevant to BP09 inspection, maintenance, calibration, facility use and task eligibility. It does not reopen BP32 or BP04 completion and does not authorize DDL.

### 12.1 BP32 qualification is a controlled award, not a course-completion flag

The active BP32 specification explicitly separates enrolment, attendance, completion, assessment and qualification award. A qualification award requires a passing assessment, exact course/qualification version, explicit authority and issuer, and a validity end tick that must be after the award tick when present. Qualification validity is evaluated at the current simulation tick; expiry is inclusive through the stated valid-to tick and invalid from the following tick. Suspension, revocation and reinstatement are separate attributable actions with authority and evidence references.

The current Python implementation in `runtime/bp32_training.py` confirms:
- `award_qualification` rejects a learner who has not passed the assessment or whose course lacks a linked qualification/version;
- it records award, authority, issuer, validity tick and an immutable event;
- `qualification_is_valid` checks the current tick against the validity end;
- `change_qualification_status` controls suspension, revocation and reinstatement and requires authority/evidence references.

BP32's own specification says BP06 owns the personnel qualification register and BP32 supplies exact award evidence. It also says the expanded Academy remains in-session; durable restart persistence or production Neon integration is not claimed.

The surviving `tests/pkg001/bp06_qualification_eligibility_acceptance.sql` describes the cross-domain durable contract: BP30 approves qualification definition and award; BP32 registers the definition, assessment outcome and award; BP32 publishes the approved award to BP06; BP06 exposes `personnel_qualification_current`; post eligibility requires a verified current qualification; a caller-provided BP32-looking string is not award evidence; expiry and later revocation invalidate the gate. This is a detailed acceptance source, not proof that these relations/functions exist in current production.

**BP09 consequence:** where a resource task requires a specialist qualification (for example, a maintenance, calibration, inspection or technical operation), BP09 must consume BP06's current verified qualification projection at the authoritative BP37 tick, using the exact qualification reference/version required by the approved BP05/BP09 task policy. It must not infer competence from course attendance, completion, rank, job title, unit membership or an unverified award reference. BP09 must not issue, publish, suspend or revoke qualifications. The qualification requirement itself must be defined by the owning policy (BP05/BP09 as applicable) and approved through BP30; BP32 is the source of award evidence and BP06 is the personnel eligibility authority.

**Important distinction:** the BP32 Python implementation is in-session. The SQL acceptance file demonstrates the intended integrated PostgreSQL contract, but the missing historical SQL definitions and empty live production schema mean the exact fresh BP06/BP32 database interfaces and their current installation cannot be assumed. The fresh migration design must explicitly implement and test the cross-owner contract before any BP09 writer relies on it.

### 12.2 BP08 unit capability readiness is not an individual qualification

The surviving `bp08_capability_qualification_readiness_acceptance.sql` confirms that unit capability qualification readiness is reported as `unknown` when no approved requirement is configured; once a requirement is configured, insufficient verified qualified members is reported as a capability `gap`. Requirements are tied to declared unit capabilities, effective ticks, approval references and source references, and policy history is immutable.

The BP11 task acceptance further requires a selected crew to have current verified task-capability qualification, the capability to be declared by the selected unit, and the qualification policy to be known at the deployment tick.

**BP09 consequence:** an individual qualification, a unit's capability requirement, a unit's current qualified-member readiness, and a selected crew's task qualification are four different checks. A resource maintenance/inspection writer must perform only the individual qualification gate required by that task. A unit deployment or task dispatch decision remains BP08/BP11-owned. BP09 must not mark a unit ready or substitute a unit-level capability projection for the individual competence check.

### 12.3 BP04 facility identity and operational-state ownership

The active BP04 specification identifies facilities, premises and physical built-world relationships as BP04-owned canonical entities. It distinguishes facility owner organisation from facility operator organisation and models facility services separately from the facility itself. The surviving facility acceptance SQL confirms:
- `sw_property.facility` owns facility identity and links owner organisation, operator organisation and property;
- `sw_property.facility_service` owns declared service type/status, declared capacity and BP37 schedule reference;
- `sw_property.facility_service_operational_state` exposes current observed availability/capacity state;
- `sw_property.facility_service_event` records append-only operational changes with effective tick, recorded tick, actor, source, idempotency key and event payload;
- service availability and temporary closure are time-sensitive, and operational capacity events do not overwrite the declared capacity profile;
- supplier/service disruptions retain causal event and dependency references.

The facility health/transport acceptance further demonstrates that healthcare and transport service profiles link back to BP04 facility/service identity, BP02 route references and BP37 timetable references. BP04 stores only service metadata needed for world continuity; it explicitly avoids duplicating clinical charts or person health records.

**BP09 consequence:** `record_facility_use` and any facility-linked resource writer must reference the canonical BP04 `facility_id` (and, where relevant, service/premises reference). BP09 may own the police resource, its custody, reservation, condition, maintenance and the attributable use event. It must not create a second facility identity, overwrite facility owner/operator, change BP04 service availability/capacity, mutate BP04's event history, or claim the BP04 property record. If the operation requires a facility to be open/available or a particular service to be operational, BP09 must consume the BP04 time-valid operational-state projection at the same trusted tick; a facility's declared active status alone is not proof of actual availability.

BP04 owns physical facility identity; BP09 owns police equipment and resource lifecycle. The fact that BP09 may use or maintain equipment located at a facility does not transfer facility ownership. A facility repair or service disruption remains BP04-owned unless the event specifically concerns a BP09-owned resource.

### 12.4 Updated BP09 writer-family eligibility and ownership matrix

| Writer family | Required owner checks | BP09 responsibility | Explicit non-responsibility |
|---|---|---|---|
| Asset inspection / defect report | BP06 actor eligibility where role requires it; BP32/BP06 current qualification only for regulated/specialist task; BP04 facility availability only if site access is required | Record asset condition, inspection/defect event and evidence reference | Does not certify a qualification or change facility operational state |
| Work order open/start/complete/accept/cancel | BP30 authority for controlled transitions; BP32 award evidence through BP06 where the task requires a qualified technician; BP04 facility/service check if work is site-dependent | Own work order and resource condition/lifecycle | Does not change facility identity, service profile or BP04 service event history |
| Calibration | Exact current BP06 verified qualification where calibration policy requires it; BP30 authority and BP37 tick | Record calibration result, evidence and due/validity facts for the resource | Does not issue a BP32 qualification or infer competence from rank/course attendance |
| Facility use | Canonical BP04 facility/service reference; BP04 operational availability at the trusted tick if required by use policy; BP30/BP42 actor authorization | Record use of BP09-owned resource at the facility and any BP09-specific use event | Does not own facility, operator, service capacity, schedule or availability |
| Facility-linked stock/asset receipt | BP04 facility reference for destination; BP34 procurement/contract reference when applicable; BP30 authority for acceptance/discrepancy decisions | Record BP09 stock/asset receipt and custody | Does not create premises, supplier identity or procurement/payment ledger |
| Unit task resource allocation | BP08 current membership/custodian interface; BP08/BP11 capability/task policy where the selected task requires it; BP06/BP32 individual qualification | Check resource suitability and record BP09 allocation/custody | Does not make unit deployment or crew qualification decisions |

### 12.5 Fresh-design requirements before BP09 DDL

1. Define a single BP06 current verified qualification reader contract with person/personnel reference, qualification reference and version, current simulation tick, verification status, validity and revocation semantics. Do not let BP09 read BP32 training session state directly.
2. Define which BP09 operation/task categories require which qualifications. Do not impose a blanket technician qualification where the approved policy does not require one.
3. Ensure BP30 definition/award approvals are independently verifiable and BP32 award publication to BP06 is idempotent and source-attributed.
4. Preserve BP37's inclusive expiry semantics consistently across BP06 eligibility, BP08 capability readiness and BP09 task gates.
5. Define the BP04 facility/service reader contract with effective tick, actual availability, temporary closure and any required capacity/service facts. A missing/unknown operational-state record must not be silently treated as available.
6. Preserve BP04 declared facility/service profiles and append-only operational event history. BP09 writers may only reference BP04 identities and emit BP09-owned resource events.
7. Do not assume the legacy SQL function signatures, RLS, locks or transaction internals are available; current source proves observable contracts and ownership, not the old implementation.

**Disposition:** BP32 award/validity rules and BP04 facility/service ownership are source-evidenced. The exact fresh durable BP06 qualification reader and BP04 facility operational-state interfaces remain to be specified and implemented in the new 0001-based schema. BP09 remains **not migration-ready**. No production write, import, migration or deployment was performed.


## 13. Fresh BP06 qualification and BP04 facility-state reader contracts (2026-12-19)

This section defines the minimum owner-facing interfaces BP09 needs before writer DDL. These are **logical contracts**, not SQL signatures or claims that the readers are installed. Exact PostgreSQL types, relation/function names, grants and implementation remain Architecture v2 decisions.

### 13.1 BP06 current verified qualification reader

**Owner:** BP06 Personnel and Careers. BP32 remains the award-evidence producer; BP06 remains the authoritative personnel eligibility projection.

**Purpose:** answer whether a particular person/personnel record holds one exact qualification version that is verified and currently valid at the trusted simulation tick.

**Logical request context:**
- canonical BP06 personnel reference (with its linked person identity resolved by BP06);
- exact qualification reference and qualification version;
- trusted current BP37 tick, obtained inside the trusted transaction/context and not accepted as a caller-selected historical tick;
- authenticated principal, action, purpose and resource context for BP42 authorization.

BP09 must not supply a free-form person ID, award string or tick and treat it as proof. For officer-attributed operations, reuse the existing persisted-session/personnel verifier before the qualification lookup. Non-officer, system, NPC Director and external actor pathways remain operation-specific and must be authorised separately; the qualification reader does not itself authenticate the actor.

**Minimum logical result:**
- resolved personnel reference and linked canonical person reference;
- exact qualification reference and version requested;
- verification status (including unverified/rejected states);
- current eligibility result (currently_valid);
- award reference and BP32 source/publication provenance;
- award/effective tick and optional valid-to tick;
- current suspension/revocation/reinstatement disposition as represented by the BP06 authoritative projection;
- source event/publication reference sufficient to trace the BP32 award into BP06;
- evaluated BP37 tick and projection/source version sufficient to detect stale reads.

The reader returns one unambiguous result for the requested personnel + qualification + version at that tick. Missing personnel, missing qualification, duplicate/ambiguous projection, unknown verification, absent BP32 publication, unavailable owner service or stale/inconsistent projection is not eligible. Do not substitute a different version or infer from rank, post, course attendance/completion, unit capability or a caller-provided award reference.

**Temporal rules:**
- a qualification with valid_to_tick = T remains valid at tick T;
- it is expired at tick T+1;
- suspension or revocation effective at or before the evaluated tick makes it ineligible;
- reinstatement only restores eligibility from its authorised effective tick and only if all other validity conditions still hold;
- a future-effective change must not affect an earlier tick, but BP09 writers may evaluate only the trusted current tick, not arbitrary historical ticks.

The surviving BP06 acceptance source explicitly checks valid_to_tick >= s.world_tick, requires BP32-backed verified publication, and verifies expiry/revocation behaviour. It does not disclose the full view column list or complete fresh reader signature. Therefore the fields above are minimum semantic output, not a claim about legacy physical columns.

**BP09 consumption rule:** only tasks whose approved BP05/BP09 policy requires a qualification call this reader. A required qualification must resolve to eligible=true; otherwise the operation is denied with a non-sensitive reason code. Preserve the decision/provenance reference needed for audit, not a BP09-owned duplicate qualification register.

### 13.2 BP04 facility/service operational-state reader

**Owner:** BP04 Property and Facilities. BP04 owns facility identity, service profile, declared capacity, schedules and operational event history.

**Purpose:** resolve the observed operational state of a canonical facility and, where applicable, one of its services at the trusted BP37 tick.

**Logical request context:**
- canonical BP04 facility reference;
- optional canonical BP04 service reference, which must belong to that facility;
- trusted current BP37 tick obtained from the authoritative runtime context;
- authenticated principal, action, purpose and resource context for BP42 authorization.

**Minimum logical result:**
- canonical facility and optional service references, with their relationship validated;
- facility lifecycle status and service lifecycle status (when service-scoped);
- declared facility/service availability and declared capacity/unit, kept distinct from actual observed state;
- actual operational availability (available, unavailable or unknown);
- actual operational capacity/unit where observed, distinct from declared capacity;
- temporary-closure indicator where applicable;
- planned BP37 schedule reference and whether the relevant schedule window is active at the evaluated tick, if schedule gating is required by the BP09 operation;
- actual-state source (not_observed versus event-derived or other BP04-approved source);
- latest relevant operational event type/reference, effective tick and recorded tick;
- evaluated BP37 tick and projection/source version sufficient to detect stale reads.

A service profile marked active/available and a planned schedule do **not** establish actual observed availability. The surviving BP04 acceptance source deliberately expects actual_availability_status=unknown and actual_state_source=not_observed for newly profiled services until an operational observation exists. A temporary suspension changes actual availability; restoration and capacity changes are separately represented by append-only events. Actual capacity events must not overwrite declared capacity.

**BP09 consumption rule:** where the approved operation requires an operational facility/service, only an owner-resolved actual state of available at the trusted tick can satisfy the availability gate. unknown, missing, stale, ambiguous or unavailable state fails closed for that operation. Where the approved operation does not depend on facility operations (for example, a resource merely has a storage-location reference), do not add an unnecessary availability gate. If capacity is relevant, BP09 must not infer remaining capacity from a declared maximum alone; a BP04-owned authoritative capacity/occupancy contract must be defined before enforcing such a limit.

BP09 may record its own asset use at the referenced facility/service. It must not update BP04 facility/service profiles, schedule, operational-state projection or event history.

### 13.3 Shared BP37 and BP42 execution boundary

Both readers must execute within a consistent trusted operation context:
1. Resolve the authenticated principal/session and BP42 action/resource/purpose decision. The caller's actor label, role string or UI state is not authority.
2. Obtain the canonical BP37 current tick and active/paused runtime state from the owner-controlled runtime context. A caller-supplied tick is not accepted.
3. Evaluate the BP06 or BP04 projection at that same tick, with owner-defined effective-time semantics.
4. If the simulation is paused, absent, recovering or safe-halted, do not perform a world mutation. A read may be allowed only under its separately authorised read policy; it must not imply that a writer may proceed.
5. Fail closed when authorization, canonical time, owner reader or required projection is unavailable. Do not silently fall back to a cache, stale snapshot, declared profile or caller-supplied value.
6. Record the evaluated tick and owner provenance in the BP09 mutation's attributable audit/event context where the approved audit policy requires it. Keep BP42 security-session expiry on security time; do not conflate it with BP37 game time.
7. Apply the owner checks and BP09 mutation atomically enough that a concurrent revocation, closure or policy change cannot be bypassed between check and commit. Exact lock/version/serialization strategy must be specified by Architecture v2; this document does not guess it.

The read contracts must honour BP42 field-level disclosure and purpose restrictions. A BP09 writer should receive only the eligibility/availability facts needed to decide the operation, not unrelated personnel training history, private facility data or other protected records. Exact grants, security-definer/invoker arrangement, RLS and redaction implementation remain open.

### 13.4 Proposed fresh-schema acceptance requirements (not executed)

| ID | Owner contract | Required scenario | Expected result |
|---|---|---|---|
| Q-01 | BP06 | BP32-backed, verified award; exact version; tick within validity | Eligible |
| Q-02 | BP06 | Same qualification but unverified or no BP32 publication | Ineligible |
| Q-03 | BP06 | Qualification valid through valid_to_tick | Eligible on that tick |
| Q-04 | BP06 | Evaluate at the tick after valid_to_tick | Expired/ineligible |
| Q-05 | BP06 | Suspension effective at or before current tick | Ineligible |
| Q-06 | BP06 | Revocation effective at or before current tick | Ineligible |
| Q-07 | BP06 | Reinstatement effective now, with otherwise valid award | Eligible only from reinstatement tick |
| Q-08 | BP06 | Wrong personnel, qualification ref or version | No match/ineligible |
| Q-09 | BP06 | Missing, ambiguous, stale or unavailable projection | Fail closed |
| Q-10 | BP06/BP42 | Caller supplies fabricated BP32 award or historical tick | Reject; do not trust caller value |
| F-01 | BP04 | Newly declared active/available service, no actual observation | Actual state remains unknown |
| F-02 | BP04 | Actual service suspension/temporary closure effective now | Unavailable |
| F-03 | BP04 | Restoration effective now | Available from restoration tick |
| F-04 | BP04 | Capacity event changes actual capacity | Actual capacity changes; declared profile remains unchanged |
| F-05 | BP04 | Service reference belongs to another facility | Reject mismatched relationship |
| F-06 | BP04 | Missing, stale, ambiguous or unavailable operational-state projection | Fail closed when state is required |
| F-07 | BP04/BP37 | Planned schedule inactive at current tick | Reject only where the BP09 operation requires schedule availability |
| F-08 | BP04 | No observed state but declared profile says available | Do not treat as actually available |
| X-01 | BP37/BP42 | Paused/absent runtime or denied action | No BP09 world mutation |
| X-02 | BP37/BP42 | Tick changes or owner state changes during a concurrent operation | Serialization/version check prevents stale eligibility |
| X-03 | BP42 | Caller requests fields beyond authorised purpose | Redact/deny without leaking protected values |

These are fresh-design acceptance requirements. They have not been executed and must not be represented as passes. They do not create additional BP09 features; they specify the owner interfaces already required by the existing inspection, maintenance, calibration and facility-use writer families.

### 13.5 Remaining design blockers

Before BP09 writer DDL can be considered migration-ready:
- Architecture v2 must choose the physical BP06 reader interface and implement its complete result/provenance contract.
- Architecture v2 must choose the physical BP04 reader interface and implement actual-state, schedule and capacity semantics without duplicating BP04 ownership.
- BP08 must still specify its reusable unit membership/custodian reader.
- BP05/BP09 must provide the exact task-to-qualification policy mapping; no blanket qualification requirement is inferred.
- BP30/BP42 must settle exact decision/action/resource/purpose requirements and trusted NPC/system actor pathways.
- Architecture v2 must define concurrency/serialization, transaction, grants, redaction and audit implementation for cross-owner checks.
- All proposed acceptance cases above must be implemented and run in disposable PostgreSQL against the fresh schema before production approval.

**Disposition:** BP06 and BP04 logical reader contracts are now specified to the minimum BP09 semantic level. Physical interfaces and execution evidence remain open. BP09 remains **not migration-ready**. No DDL, migration, test run, production write, import or deployment was performed.


## 14. BP08 unit-membership verification contract (2026-12-19)

This contract resolves the BP08 dependency for BP09 unit-scoped allocation, return, transfer and external-loan workflows. It is a logical owner interface, not a physical SQL signature and not a claim that a new reader is installed.

### 14.1 Ownership distinction

BP08 owns the canonical relationship between a BP06 personnel identity and a police unit: primary/secondary membership, posting, effective interval and temporary attachment. BP08 also owns unit command-role and deployment authority projections.

BP09 owns asset custody, issue/return, reservation, allocation and the resource's accountable custodian record. BP08 must not become a second equipment-custody ledger. A BP09 custody row must reference the canonical personnel and, where unit-scoped, the BP08 unit. BP09 validates the custody transaction against BP09's own current custody state; BP08 answers only whether the named person is an eligible member/authorised representative of the named unit at the trusted tick.

The concepts remain separate:
- membership proves an organisational relationship;
- roster assignment proves planned duty coverage;
- command role proves a BP05-backed unit command appointment;
- deployment order proves a bounded operational tasking;
- BP09 custody proves responsibility for a particular resource.
None substitutes for another.

### 14.2 Logical request

A BP09 writer requiring unit membership supplies:
- canonical BP06 personnel reference;
- canonical BP08 unit reference;
- relationship purpose (for example, unit-scoped asset issue/return, unit allocation, or designated unit representative);
- authenticated principal and BP42 action/resource/purpose context;
- trusted current BP37 tick from the transaction context.

The caller cannot choose an arbitrary historical tick or assert a membership type. BP08 resolves the actual effective relationship at the canonical current tick. A personnel identity supplied by the caller must first be bound to the authenticated actor or authorised NPC/system actor pathway; unit membership does not authenticate the caller.

### 14.3 Minimum logical result

The BP08 owner reader returns a single unambiguous result containing:
- resolved personnel and unit references;
- membership state and type (primary, secondary, or active temporary attachment where applicable);
- effective-from tick and applicable planned/actual end ticks;
- whether the relationship is active at the trusted tick;
- whether the relationship is permitted for the requested purpose under approved BP08/BP05 policy;
- home-unit reference for an attachment, without treating the host as a permanent primary posting;
- source membership/attachment record reference and policy/version provenance;
- evaluated BP37 tick and a record/version token usable by the enclosing transaction to detect stale state.

No matching relationship, ended/future relationship, suspended/ineligible personnel service, ambiguous overlapping primary memberships, invalid attachment, inactive unit, stale version or unavailable BP08 owner reader must not be treated as membership. An active secondary membership or temporary attachment is not automatically sufficient for every action: the relationship-purpose policy decides whether it qualifies. A primary membership must not be inferred from roster assignment or command-role output.

The existing protected sw_police.unit_roster_at_tick(session_id, unit_id, tick) is an officer-facing roster projection protected by BP42. Its acceptance source requires a live session, matching read_unit_roster allow, deny precedence, current tick, effective membership intervals, personnel service state, post ownership and NPC career filters; game roles cannot query the underlying membership table directly. This is evidence of an existing protected roster-read boundary, **not** proof that it is a suitable transaction-internal membership predicate for BP09. It returns roster rows for a unit, is session/decision-scoped, and its complete output contract is not established by the surviving source reviewed here. Do not call it from BP09 by guessing a row shape or bypassing its BP42 purpose boundary.

### 14.4 Required owner-reader behaviour

The fresh BP08 interface must:
1. Resolve membership and attachment history at the trusted current BP37 tick, respecting effective-from, planned-end and actual-end intervals.
2. Confirm the personnel record is active/eligible through BP06's owner contract; do not copy BP06 service state into BP08 or BP09.
3. Confirm the unit is active and the membership/attachment is valid under BP08 policy.
4. Distinguish primary, secondary and temporary host attachment. For a host attachment, preserve and return the home primary unit and attachment authority/supervisor provenance.
5. Apply the approved relationship-purpose policy; do not make all membership types interchangeable.
6. Return only the minimum relationship facts needed by BP09 under BP42 purpose/field restrictions.
7. Fail closed on missing, ambiguous, stale or unavailable owner data.
8. Provide a transaction-safe version/locking contract so a membership end, transfer or attachment expiry cannot race a BP09 unit-scoped mutation. Exact lock ordering and physical implementation remain Architecture v2 decisions.

### 14.5 BP09 consumption rules

- For a unit-scoped resource allocation or issue, require the BP08 relationship type allowed by the approved BP09/BP05 policy and validate the designated unit representative/command authority separately where required.
- For an external borrower, do not require the borrower to be a police unit member. Validate the accountable police issuer/custodian and record the external party through the BP09-owned loan/custody record.
- For a return, verify the BP09 current custodian/loan state and the return actor's authorised BP09 action. BP08 membership alone does not prove that the actor currently holds the asset.
- For unit-to-unit transfer, validate the releasing and receiving unit representatives against their respective BP08 membership/authority facts, then perform the custody transition solely through BP09.
- For deployment-linked resource assignment, consume BP08 deployment/command facts only when the resource operation explicitly depends on a valid deployment order. Do not equate a published roster with an authorised deployment.
- Do not use the full protected roster listing as a substitute for a narrow owner predicate or expose other unit personnel to BP09 callers.

### 14.6 Proposed fresh-schema acceptance requirements (not executed)

| ID | Owner contract | Required scenario | Expected result |
|---|---|---|---|
| M-01 | BP08/BP06 | Active primary member of target unit, eligible service | Eligible for policy-approved primary-member action |
| M-02 | BP08 | Active secondary member; action policy permits secondary membership | Eligible only for that permitted purpose |
| M-03 | BP08 | Secondary membership where primary-only rule applies | Denied |
| M-04 | BP08 | Valid temporary host attachment within effective interval | Eligible only for permitted host-unit purpose; home unit preserved |
| M-05 | BP08 | Attachment expired, returned, cancelled or not yet effective | Ineligible for host-unit action |
| M-06 | BP08 | Membership ended or transferred before current tick | Ineligible for former unit |
| M-07 | BP08/BP06 | Personnel service inactive, suspended or otherwise ineligible | Ineligible |
| M-08 | BP08 | Unit inactive/dissolved or membership-unit mismatch | Ineligible |
| M-09 | BP08 | Duplicate/overlapping or ambiguous primary membership | Fail closed and raise integrity diagnostic |
| M-10 | BP08/BP42 | Missing/denied session or purpose not authorised | Deny without revealing roster data |
| M-11 | BP37 | Caller supplies stale or historical tick | Reject; use trusted current tick only |
| M-12 | BP08/BP09 | Membership ends or attachment expires concurrently with custody mutation | Version/serialization check prevents stale authorisation |
| M-13 | BP08/BP09 | External borrower is not a unit member, but police issuer is eligible | Permit only under approved external-loan authority |
| M-14 | BP08/BP09 | Unit transfer has eligible releasing and receiving representatives | BP09 custody transition succeeds only after both owner checks |
| M-15 | BP08/BP09 | Roster assignment exists but membership/authority is absent | Deny; roster is not membership or command authority |

These are proposed fresh-schema acceptance requirements, not executed results. They add no new gameplay capability; they specify the BP08 integration already required by BP09 unit-scoped resource operations.

### 14.7 Remaining BP09 design blockers

- Implement the narrow BP08 owner reader and its BP42-aware authorization/transaction contract; do not infer a physical signature from the protected roster listing.
- Define the exact BP05/BP09 relationship-purpose policy for primary, secondary and temporary attachment eligibility.
- Complete the BP05/BP30/BP42 action, decision, principal and NPC/system actor contract.
- Define BP09-owned custody invariants and transaction-safe cross-owner lock/version ordering.
- Implement all proposed BP06, BP04 and BP08 acceptance cases against the fresh schema in disposable PostgreSQL.

**Disposition:** BP08 membership semantics and existing protected roster-reader boundary are source-evidenced. A narrow BP09-suitable BP08 membership predicate is now specified logically but is not implemented or verified. BP09 remains **not migration-ready**. No DDL, migration, test run, production write, import or deployment was performed.

## 15. BP05 command authority and BP30/BP42 actor execution contract (2026-12-19)

This section tightens §9 using the active BP05, BP30 and BP42 specifications and current runtime source. It does not activate grants, create a new actor subsystem, or establish a physical BP05 command-role reader.

### 15.1 The three authorities are not interchangeable

| Owner | What it proves for a BP09 writer | What it does not prove |
|---|---|---|
| BP05 | Institutional command structure, target command post, reporting/supervisory relationship, substantive or acting appointment scope, and structural limits of a command role. | BP30 governance decision, BP42 authenticated identity, current unit membership, qualification, or asset custody. |
| BP30 | Specific governance decision/authority grant for a named action and exact scope at the trusted BP37 tick; independent execution where required. | Authentication of executor, general permission to access BP09, person identity, or proof operational work was completed. |
| BP42 | Verified principal/session and action + resource + purpose permission, including explicit-deny precedence, policy version and audit. | Police command appointment, BP30 approval, BP08 membership, qualification, or domain-state validity. |
| BP08 | Current personnel-to-unit membership/attachment and owner-defined command/deployment projections at the trusted tick. | BP05 institutional appointment, BP30 decision, BP42 session, or BP09 asset custody. |

A BP09 mutation requiring all relevant controls must pass each independently. Senior rank, command title, roster slot, membership row, player UI command or caller-supplied authority reference cannot replace another owner's proof.

### 15.2 BP05 command-role consumption

BP05 is the authority-model owner, while BP06 owns the person's substantive personnel/career record, BP08 owns unit membership/assignment and BP30 owns governance decision/delegation records. BP05 requires acting command appointments to retain substantive post and rank, identify target post, authorising superior, BP30 authority reference, start/end ticks, scope, delegated powers, limits, handover and source. Acting authority expires at its expected tick; early termination and renewal are separately recorded. An acting appointment does not silently promote the person or confer unrelated powers, clearance or qualification.

For BP09, a command-only operation must resolve: (a) canonical BP05 command post and target scope; (b) active substantive or acting appointment at the trusted tick; (c) appointment's explicit resource-related delegated authority; (d) BP08 relationship to the affected unit where relevant; and (e) separate BP42 and BP30 checks. A unit commander is not automatically a procurement approver, asset write-off approver, stocktake reconciler or independent reviewer. Those powers require an explicit applicable delegation/decision.

The current tree demonstrates BP05 command succession and handover runtime, and BP30 authority gates for other domains. It does not expose a complete reusable BP05 reader that returns appointment/delegation facts to BP09 inside a transaction. No physical function name, row shape or lock contract is inferred. This remains a fresh-schema owner-interface blocker.

### 15.3 BP30 decision requirements: routine records versus controlled transitions

The BP30 compact gameplay specification says a decision is recorded with type, scope, authority reference, status and effective in-game tick; refused, deferred, suspended and revoked decisions are inactive. An approval is not proof of task completion. The durable decision_authorises and decision_execution_authorises contracts exist in proposal/test sources and the PostgresBP30AuthorityResolver, but the BP30 compact runtime itself is in-memory and its specification explicitly says no database persistence in that baseline. Neither contract is universally wired to all resource operations.

Apply this boundary to BP09:
- No separate BP30 approval merely to record a factual observation unless an existing BP09 requirement explicitly says otherwise. Examples include defect/inspection observations, receipt discrepancy facts, stocktake counts, vehicle-operation facts and external-loan condition assessments. BP42 still authorizes the actor and the relevant BP09 writer validates domain state.
- BP30 decision required for controlled outcomes where BP09 policy requires approval: asset issue/transfer/diversion, reservation approval/release/fulfilment, work-order authorization/acceptance/cancellation, stock receipt acceptance, stock-request decision/substitute approval/issue where controlled, stock variance reconciliation, recall application/closure, model-policy publication, privileged entitlement changes, facility-use decisions, external-loan opening/return/escalation, and write-off/disposal/sanitisation.
- No blanket independent-execution rule. Use decision_execution_authorises only where governing BP09/BP30 policy requires separation of proposer, approver and executor. Routine NPC handling, factual recording and ordinary owner-controlled work must not be blocked by an extra approval step. Where independent execution applies, all three references must differ and the grant must match exact action, scope and tick.
- The proposed action names in §9.4 remain candidate identifiers. BP30 must approve the final action/scope vocabulary and each writer's required/not-required classification before DDL. A missing required decision, mismatched action/scope/holder, ineffective or revoked decision, or unavailable BP30 resolver denies the controlled transition.

### 15.4 BP42 actor binding: supported evidence and unresolved integration

The current source exposes two different BP42 layers which must not be conflated:
1. runtime/security.py plus runtime/postgres_security.py implement credential/session-backed authorization. PrincipalKind distinguishes at least player, officer, service and system. VerifiedSession binds principal ID/kind/status, session status and security-time validity, active person, roles, policy version and correlation ID. The officer verifier requires the active person to match the canonical person linked to the principal. AuthorizationService is default-deny, checks exact action/resource/purpose and expected-principal constraints, applies explicit-deny precedence, and writes an audit decision; provider/audit failure denies.
2. runtime/bp42_game_access.py implements a separate compact in-game GameActor policy with only PLAYER and NPC_DIRECTOR kinds. Its npc-director:main identity and in-process policy are not a durable SERVICE principal/session and are not an officer credential. Its durable audit adapter records Director decisions under a dedicated audit principal, but this does not turn the Director into an officer.

Consequently, the proposed actor paths are:
- Player acting as an officer: verify officer session, active canonical person and persona binding; then independently verify BP06 service, BP08 membership/appointment as required, BP05 delegated command scope where relevant, BP42 action/resource/purpose, BP30 decision where required, and BP37 runtime state.
- NPC officer action: preserve the NPC officer as the domain actor. A trusted NPC Director/service invocation may orchestrate the action only through an explicit, narrow delegation/owner-approved service path. Do not mint or invent a player/officer credential for the NPC, and do not substitute the Director service principal as asset custodian or accountable officer.
- NPC Director orchestration: may select and schedule NPC work under its existing Director remit; it cannot self-grant BP05 command powers, BP30 approval, BP42 officer permissions or BP09 custody. Its invoking service identity and the NPC officer/domain actor must both be attributable.
- System-owned deterministic event: use a separately identified SYSTEM/SERVICE principal and a named owner-approved action/purpose, only for an existing deterministic handler. System status is not blanket authority and must not be used for ordinary officer decisions.
- External borrower/supplier: is a counterparty reference in the BP09 loan/receipt record, not an authenticated police principal and not a police unit member by default. A police issuer/receiver remains the accountable internal actor and must pass applicable checks.
- Administrator, operator, developer and test identities: technical access never confers in-game authority. Test principals are restricted to disposable PostgreSQL.

The current BP09 officer-facing reader is evidence only for the officer credential path on reads. There is no source-evidenced, reusable writer adapter that safely carries both NPC Director service identity and NPC officer as separate identities. The service-delegation and actor-attribution interface must be specified before implementation.

### 15.5 Transaction decision sequence and non-substitution rules

A future BP09 writer must use one trusted execution context and follow this logical sequence (the exact physical lock order remains open):
1. Resolve trusted invocation identity; verify session or service delegation. Never accept principal, actor kind, officer ID, rank, command role or authority holder from untrusted payload fields.
2. Resolve canonical BP37 current tick and runtime lifecycle state. Reject ordinary mutations while paused, stopped, recovering, safe-halted or player-absent.
3. Resolve BP06 personnel/service and BP08 membership/attachment when required; resolve BP05 command appointment/delegation only for operations whose policy requires command authority.
4. Evaluate BP42 permission for the exact proposed writer action, canonical resource, purpose and current policy version; preserve deny precedence and attributable audit.
5. Evaluate BP30 decision for the exact controlled action/scope/tick; use independent-execution contract only where required.
6. Revalidate owner versions and BP09's own pre-state within the transaction; commit domain state, event, idempotency result and required audit atomically or roll everything back.

BP42 permission is necessary but not sufficient. BP30 approval is necessary only for controlled outcomes identified by policy, but never sufficient by itself. BP05 command appointment is necessary only where the action depends on command authority, but never substitutes for BP08 membership. BP08 membership never proves custody. The NPC Director is an orchestrator, not an omnipotent principal. The BP37 tick is not a caller-selected value or a security-session timestamp.

### 15.6 Proposed acceptance cases (not executed)

| ID | Required scenario | Expected result |
|---|---|---|
| A-01 | Valid officer session, matching person, active service, exact BP42 grant, and otherwise valid ordinary factual BP09 observation | Permit without inventing a BP30 approval requirement |
| A-02 | Explicit BP42 deny matches an otherwise valid allow | Deny; no BP09 mutation |
| A-03 | Officer has rank but no active BP05 appointment/delegation for a command-restricted action | Deny |
| A-04 | Acting commander appointment is effective but its end tick has passed | Deny |
| A-05 | Acting command appointment exists but does not delegate the requested resource power | Deny |
| A-06 | BP30 decision is approved but BP42 permission is absent or denied | Deny |
| A-07 | BP42 permission exists but required BP30 decision is absent, wrong-scope, ineffective, suspended or revoked | Deny |
| A-08 | Factual observation submitted without BP30 approval where BP09 policy marks BP30 not required | Permit only if BP42 and domain checks pass |
| A-09 | Independent execution is required and executor equals proposer or approver | Deny |
| A-10 | NPC Director attempts to execute as an officer without service delegation and distinct NPC actor attribution | Deny |
| A-11 | Properly delegated NPC officer action retains NPC officer as domain actor and Director as invoking service | Permit only after all owner and policy checks pass |
| A-12 | System worker attempts ordinary officer-only issue/return using SYSTEM identity | Deny |
| A-13 | External borrower has no police membership but valid controlled external-loan transaction is performed by authorised police custodian | Permit only through external-loan policy path |
| A-14 | Test principal attempts same action against production/runtime scope | Deny |
| A-15 | BP05/BP08/BP30/BP42 owner service unavailable or version changes before commit | Fail closed; no partial mutation |
| A-16 | BP30 approval reference supplied as caller text but no matching durable decision exists | Deny |
| A-17 | BP37 paused/player-absent state while BP42 session remains security-valid | Deny world mutation; do not advance tick |

These cases supplement §9.6 and §14.6. They are fresh-design acceptance requirements and have not been run. They do not create new gameplay features or extra NPC approval steps.

### 15.7 Remaining blockers

- BP05 must expose the narrow, versioned command appointment/delegation reader required by resource operations; no physical signature or row shape is established.
- BP30 must freeze per-writer decision requirements and action/scope vocabulary, including where independent execution is required; current compact governance runtime is not durable and its database resolver is not universal.
- BP42 must provide a trusted service-delegation adapter that retains separate invoking-service and NPC domain-actor identities; current game-actor and durable session layers are distinct.
- BP44 must approve exact BP42 action IDs, purpose values and resource URI grammar before policy configuration.
- BP09 must implement cross-owner version/locking contract and run A-01–A-17 plus prior proposed cases in disposable PostgreSQL.

**Disposition:** BP05/BP30/BP42 ownership and current source boundaries are now reconciled to a logical BP09 execution contract. Required owner adapters, policy catalogue and acceptance remain unimplemented. BP09 remains **not migration-ready**. No DDL, migration, test run, production write, import, workflow run or deployment was performed.
## 16. BP09 custody invariants, transaction boundaries and concurrency contract (2026-12-19)

This section closes the logical custody/transaction design gap using the active BP09 specification and surviving reservation assertions. It is a fresh-design contract, not recovered historical SQL. The exact physical lock order and SQL implementation remain subject to owner-interface verification and disposable PostgreSQL acceptance.

### 16.1 Canonical asset state and custody are separate facts

BP09 must not collapse the following into one status or one relationship:
- **Identity/ownership:** which canonical serialized asset exists and which organisation owns it.
- **Home allocation:** the unit/store/facility pool to which the asset is assigned. Allocation is not possession or permission to issue.
- **Physical location:** the last verified canonical location. A location label is not proof of custody.
- **Custody:** the accountable person or external custodian currently holding the asset, with issue/return provenance and effective interval.
- **Reservation:** a time-bounded claim on future/near-term use for a task and beneficiary. It is not allocation, issue, dispatch authorisation or physical custody.
- **Serviceability/lifecycle:** operational condition, quarantine, maintenance, recall and disposal state. A return or custody close does not itself restore serviceability.
- **Operational authorisation:** BP10/BP11 task, crew, driver, access and dispatch controls remain independent of BP09 readiness.

An asset may have one canonical home allocation and a distinct current physical location while diverted/loaned, but it must never have two simultaneous accountable custody holders or two mutually exclusive active custody modes.

### 16.2 Non-negotiable custody invariants

1. A serialized asset has one canonical asset identity and one authoritative current-state row/aggregate. No writer creates a duplicate asset to represent issue, return, transfer or loan.
2. At most one active internal person-custody record may exist for an asset at a tick. The same applies to external-loan custody and emergency diversion; mutually exclusive modes cannot overlap.
3. An internal issue requires the asset to be serviceable, not quarantined/recalled/disposed/written off, physically in the expected unit pool, allocated to the issuing unit, not actively reserved, not already issued/loaned/diverted, and the accountable recipient to have current BP06 service and the required BP08 unit relationship. Apply BP32 qualification only when the approved model/task policy requires it.
4. The issuing officer/custodian is derived from the verified actor context. The beneficiary/recipient is a canonical BP03 person reference. A caller-provided actor label, person ID or unit ID is not proof.
5. Issue records the actual pre-issue location and home allocation separately. Return closes only the matching open custody record and restores the recorded return location only if the asset remains in the expected issued state. A conflicting move, new custody mode or changed allocation causes a safe conflict; return must not overwrite it.
6. Return records condition/observations but never auto-clears defects, quarantine, recall, maintenance, failed inspection or expired calibration. Required inspection/repair/acceptance remains a separate lifecycle path.
7. Active reservation blocks movement, issue and incompatible lifecycle transitions. Fulfilment/release must be an explicit reservation transition. Expiry is derived from BP37 tick; an expired reservation is not silently treated as a successful release or rewritten as history.
8. Emergency diversion preserves the canonical home unit/allocation and records the receiving unit, expected return tick and actual diversion state. It cannot override person custody, active reservation, external loan or unserviceable state. Return from diversion requires the asset still be in the expected diversion state.
9. External loan preserves Saltwater ownership and records the counterparty/custodian, agreement, scope, restrictions, due tick and issue/return locations. The external counterparty gains no police principal, unit membership or police authority. Loan return requires the expected external-custody marker and records condition; it does not certify serviceability.
10. Stock/consumable custody is quantity-ledger based, not serialized-person custody. Stock movement is append-only; balances cannot become negative; pending receipt quantities are not on-hand; acceptance posts each receipt once; issue follows approved lot/expiry/FEFO rules. Do not model a stock lot as one serialized asset.
11. Work-order completion, inspection pass, calibration pass, custody return and recall closure are distinct facts. None alone silently performs the others' transitions.
12. Write-off/disposal cannot reactivate an asset. Data-bearing disposal must pass the existing sanitisation gate. Recovery returns to quarantine pending assessment.
13. Every state transition has a corresponding immutable domain event and provenance. Current-state/status projections are derived from accepted domain facts and may not be independently edited to bypass writer rules.
14. Every writer rechecks all relevant preconditions at commit. A preflight read is advisory only and cannot authorise a later mutation after state has changed.

### 16.3 Single-transaction boundary

For a BP09 command, one PostgreSQL transaction is the atomic boundary for all same-database effects that constitute that command:
- idempotency claim/result and canonical request fingerprint;
- revalidation of the trusted execution context, current BP37 tick/lifecycle snapshot and relevant owner version tokens;
- BP30 decision revalidation/consumption where the approved policy requires it;
- BP09 aggregate state and custody/allocation/reservation/stock rows affected by the command;
- immutable BP09 domain event(s) and the canonical simulation event;
- same-transaction status/readiness projection updates or durable projection invalidation/outbox fact where the approved architecture requires it;
- required audit outcome and the durable replay result.

If any required write, event, projection update or audit persistence fails, the entire domain mutation rolls back. A denied attempt may write a security audit denial only through the BP42 audit contract; it must not leave a partial BP09 state/event/idempotency success record. Do not commit a BP09 mutation and then attempt a second transaction to write its required event.

Do not hold PostgreSQL row locks while calling an external HTTP service, model, plugin, NPC planner or other network dependency. Owner adapters must participate in the same database transaction or return versioned, verifiable facts that are revalidated under the transaction before commit. If an owner is in a separate persistence boundary and cannot provide atomic/versioned participation, the operation must fail closed or use an already-approved durable handoff contract; do not pretend a distributed transaction exists.

### 16.4 Deterministic lock-order contract

Current source does not establish a safe complete cross-owner lock order. The following is the required deterministic design rule for fresh DDL; it is not a claim that the order is already implemented:

1. Establish the trusted BP37 tick/lifecycle snapshot using the kernel's approved concurrency contract. Ordinary writers must not take an exclusive lock that serializes every unrelated BP09 operation merely to read the clock. The tick must remain stable for the command; if it changes before commit, retry the whole transaction under a fresh context or reject.
2. Claim the idempotency key in its unique scope. A concurrent identical request waits for the first result; after it commits, replay returns the stored original result. A same-key/different-request or different-actor attempt returns a conflict and performs no domain mutation.
3. Acquire all required owner-row locks in one globally documented order, independent of which BP09 writer is called. For cross-owner references, order by canonical owner namespace (BP02, BP03, BP04, BP05, BP06, BP08, BP11, BP12, BP15, BP16, BP23, BP30, BP32, BP34, BP37, BP38, BP39, BP42), then stable entity type, then canonical entity ID. This is a proposed common order; any existing owner lock contract that conflicts must be reconciled before DDL, not worked around with ad hoc per-writer order.
4. Within BP09, lock the canonical aggregate/root asset or stock item/lot before its dependent reservation, custody, work-order, receipt, loan/diversion, stock-ledger or status rows. For multiple roots, sort by stable canonical ID. For parent/child collections, lock parent before children and children in stable ID order.
5. Revalidate BP05/BP06/BP08/BP30/BP32/BP34/BP42 version/effective-state facts and BP09 state after locks are acquired. Any changed version, revoked permission, changed appointment/membership, changed reservation, changed lifecycle state or stale tick aborts; never continue on stale preflight data.
6. Append events and write dependent projections/results only after all required validations and locks succeed. Keep the commit path short; no external calls or user interaction while locks are held.

Use PostgreSQL uniqueness/exclusion constraints as the final concurrency backstop for active custody and overlapping reservations; do not rely on a prior SELECT alone. The precise interval convention and index expressions must be made explicit in DDL and tested at boundary ticks. A deadlock/serialization failure is a retryable whole-command outcome only when the same idempotency key and unchanged request are reused; retries are bounded and must not create duplicate events.

### 16.5 Idempotency and event semantics

- Idempotency is scoped to a canonical writer/action namespace and a stable caller command key; the stored fingerprint includes the canonical target, normalized payload, effective tick semantics, verified invoking principal, domain actor/beneficiary and relevant source reference. It must not hash secrets or raw credentials.
- First successful execution stores the original result/event identity. An identical replay by the same authorized actor returns that exact result without repeating state changes, event insertion, stock posting, custody open/close or authority consumption.
- Reuse of a key with a different payload, target, actor or action is a conflict, not a replay. It must not disclose the prior result to an unauthorised caller.
- A denied or failed transaction does not reserve a successful idempotency result. A security denial may have a separate BP42 audit correlation, but it cannot masquerade as a committed domain command.
- Domain events are append-only. Corrections are new compensating/corrective events through authorised writers; UPDATE/DELETE of historical custody, reservation, stock, inspection, receipt, loan, diversion, recall or work-order events is prohibited.
- Event provenance must distinguish verified invoking principal, domain actor, beneficiary/counterparty, source command, action, resource, BP30 decision where applicable, BP37 effective tick, recorded sequence and correlation/idempotency identity. Do not overload a person-only simulation-event subject field for an asset; use the canonical typed/text subject reference contract.
- Event sequence/order used for latest inspection, receipt inspection, calibration, custody or recall decisions must be the authoritative committed event sequence, not wall-clock timestamps or arbitrary client ordering.

### 16.6 Deadlock, conflict and retry behaviour

1. Two concurrent issues of the same asset: exactly one may commit; the other returns a stable already-issued/conflict outcome and creates no second custody row/event.
2. Two concurrent reservations for overlapping intervals: exactly one may commit; the other is rejected by both transaction validation and the database constraint.
3. Reservation versus issue/move/loan/diversion: all contend on the same asset aggregate and only one compatible state transition may commit.
4. Return versus transfer/diversion/loan: the matching open custody/version token is required; one transition commits, the stale competing command conflicts without overwriting actual location.
5. Concurrent stock issue/receipt/adjustment: lock the canonical lot/item, enforce non-negative quantity and accepted-receipt uniqueness in the same transaction; no overspend or double posting.
6. Concurrent recall expansion/closure: freeze the target population at its BP37 snapshot tick; closure is denied until exactly the frozen target set has one valid target outcome each. New targets cannot be inserted after freeze except through the explicitly approved expansion transition.
7. Concurrent work-order completion/acceptance/cancellation: serialize on the work-order and asset aggregate; only valid state transitions commit. Completion never implies acceptance; cancellation never erases consumed parts/history.
8. Deadlock, serialization failure or owner-version conflict: rollback all writes and return a retryable conflict classification. Retry the entire command only with the same request identity; never retry individual SQL statements inside a partially committed business operation.
9. Unique/exclusion violation: translate only known domain constraints into stable domain conflict outcomes. Unexpected database errors fail closed and are surfaced to the controlled runtime error boundary without leaking SQL internals.

### 16.7 Proposed disposable PostgreSQL acceptance cases (not executed)

| ID | Concurrent/atomic scenario | Required assertion |
|---|---|---|
| C-01 | Two sessions issue the same available asset to different recipients | Exactly one active custody row and one issue event; loser conflicts |
| C-02 | Two sessions reserve the same asset for overlapping tick intervals | Exactly one reservation succeeds; exclusion/unique backstop rejects the other |
| C-03 | Reservation creation races with issue, movement, diversion or external loan | Only one compatible transition commits; no overlapping active state |
| C-04 | Return races with a transfer or new custody attempt | Matching custody version wins once; stale command cannot restore obsolete location |
| C-05 | Same idempotency key and identical request replay concurrently | Both callers receive same original result; one state change and one event |
| C-06 | Same idempotency key reused with different actor, target or payload | Conflict; no second mutation and no disclosure of prior result |
| C-07 | Failure after custody row insert but before event/projection/audit completion | Entire transaction rolls back, including idempotency success claim |
| C-08 | Failure after stock ledger posting but before receipt acceptance completes | Receipt and stock movement both roll back |
| C-09 | Two simultaneous stock issues would drive a lot below zero | One succeeds at most; balance never negative |
| C-10 | BP30 decision revoked or owner version changes between preflight and commit | Revalidation denies; no BP09 state/event mutation |
| C-11 | BP37 tick changes or runtime pauses before commit | Abort/re-evaluate under a new trusted context; never commit against stale tick |
| C-12 | Return after asset has been independently moved or reallocated | Conflict; no restoration to stale pre-issue location |
| C-13 | Concurrent recall target expansion and closure | Frozen target count/set remains exact; premature closure denied |
| C-14 | Concurrent work-order complete, accept and cancel attempts | Only legal transition sequence commits; no bypass of inspection/calibration/custody gates |
| C-15 | Deadlock/serialization failure after locks acquired | Full rollback; bounded whole-command retry returns one result/event |
| C-16 | Direct UPDATE/DELETE of custody or other immutable event history | Rejected by privilege/trigger guard; correction requires a new authorised event |
| C-17 | NPC Director service submits action with missing or changed NPC actor attribution | Deny; no custody is assigned to the Director service by substitution |

These cases extend the existing reservation assertions; they are not test results. No new feature is introduced. They specify the transaction guarantees already required by BP09's controlled custody, stock, reservation, recall and lifecycle scope.

### 16.8 Remaining physical-design blockers

- Freeze exact canonical owner table/key/version interfaces and confirm they can participate in one PostgreSQL transaction; the proposed owner order must be reconciled with existing BP02/BP03/BP04/BP05/BP06/BP08/BP30/BP32/BP34/BP37/BP38/BP39/BP42 contracts.
- Define the precise BP37 snapshot/locking semantics that prevent a tick/lifecycle transition from racing a writer without globally serializing unrelated resource operations.
- Approve the idempotency ledger owner, unique key scope, canonical request fingerprint and safe replay disclosure rules under BP38/BP42.
- Approve the canonical event and audit transaction contract, including verified invoking principal versus domain actor attribution.
- Define exact BP09 aggregate root keys, active custody uniqueness/exclusion constraints, reservation interval boundary and lock sets for every writer family.
- Turn C-01–C-17 and the earlier reservation, membership, qualification, facility and authorization cases into disposable PostgreSQL behavioural tests after fresh DDL exists.

**Disposition:** the logical BP09 custody invariants, transaction atomicity, idempotency, concurrency outcomes and a proposed deterministic lock hierarchy are now specified. The hierarchy is intentionally marked proposed because current source does not prove compatible physical owner locks or version adapters. BP09 remains **not migration-ready**; no fresh DDL or production write is authorised by this specification.
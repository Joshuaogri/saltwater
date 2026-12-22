# BP08 Temporary Attachment Lifecycle — Implementation Design

**Date:** 2026-12-05  
**Branch:** `main`  
**Blueprint:** BP-08 — Units and Deployment  
**Acceptance scenarios:** UNIT-011 and UNIT-012  
**State:** LEDGER SCHEMA PROPOSAL COMMITTED; CONTROLLED WRITERS AND ACCEPTANCE TESTS NOT IMPLEMENTED

## 1. Design decision

Use the existing BP08 unit membership and personnel records as the authoritative home-unit and host-unit references. Add an attachment-specific lifecycle record only for information that the current membership row cannot safely express. Do not create a second personnel, unit, or general membership subsystem.

A temporary attachment is an effective-dated operational relationship:
- the officer retains their existing primary/home-unit membership;
- the host unit is recorded separately as the attachment destination;
- the attachment does not change substantive rank, post, employment, or career history;
- the attachment has a purpose, scope, accountable host supervisor, issuing authority, equipment responsibility and return condition;
- expiry, return, cancellation and extension are explicit, attributable events.

The existing `unit_membership.membership_type='attachment'` value is not sufficient proof of this lifecycle. In the current schema it is coupled to a career post appointment and post reference, which does not cover a temporary host attachment that leaves the substantive post untouched.

## 2. Proposed canonical extension

Add an attachment ledger in schema `sw_police`, linked to existing canonical records:

### `unit_temporary_attachment`

| Field | Meaning |
|---|---|
| attachment_id | Stable UUID primary key |
| personnel_id | Existing BP06 personnel identity |
| home_membership_id | Existing active primary BP08 membership |
| host_unit_id | Existing BP08 unit profile |
| purpose_code / purpose_ref | Controlled purpose and supporting task/need |
| scope_ref | Geographic or functional scope reference within Saltwater |
| authority_ref | Explicit BP05 authority/approval reference |
| host_supervisor_personnel_id | Explicit accountable NPC supervisor |
| equipment_responsibility_ref | BP09 responsibility/issue reference; no copied inventory |
| return_condition_ref | Controlled return/handover condition |
| effective_from_tick | BP37 simulation tick |
| planned_end_tick | Mandatory finite planned end |
| actual_end_tick | Set only by a controlled closure |
| lifecycle_state | proposed, authorised, active, returned, cancelled, expired |
| policy_ref / policy_version | Attachment policy actually applied |
| idempotency_key | Prevent duplicate commands |
| source_ref / created_by / created_tick | Provenance and audit |

The row references the existing primary membership and host unit; it does not duplicate the person's home posting. The attachment-specific table is a typed extension, not a competing general membership ledger.

### `unit_attachment_event`

Append-only events record proposal, authorisation, commencement, extension, return, cancellation and expiry processing. Corrections supersede prior events; they do not erase them.

## 3. Mandatory controls

1. The home membership must be the officer's active primary membership at the attachment start tick.
2. The host unit must exist, be active and have a valid host supervisor appointment at the relevant tick.
3. The officer must be an NPC for Simulation Director automatic assignment. Player personnel remain governed by the same authority rules but are never silently attached by an NPC automation path.
4. Personnel service, leave, suspension, rank, qualifications, clearance and workload checks are consumed from their owning blueprints; BP08 does not duplicate them.
5. The attachment must have an explicit authority reference, purpose, scope, equipment responsibility and return condition.
6. The planned end tick is mandatory and must be later than the start tick. Indefinite attachments are rejected.
7. An extension is a new authorised event, never an in-place silent date change.
8. Expiry does not silently convert the attachment into a permanent host posting. It creates an expiry-due state requiring controlled return or an authorised extension.
9. Return closes the attachment and records the actual end tick, return condition outcome and handover reference. The home primary membership remains unchanged unless a separate authorised transfer closes it.
10. A separated, suspended or otherwise ineligible officer cannot continue in active attachment status; the owning BP06/BP33 event triggers controlled reconciliation.
11. All temporal checks use BP37 simulation ticks. A paused simulation does not age an attachment.
12. Direct table mutation is denied to game roles; controlled SECURITY DEFINER command functions enforce validation and idempotency.

## 4. Duration policy — intentionally configurable

BP08 section 18 explicitly leaves maximum attachment duration and renewal controls open. No approved numerical maximum is present in the current source inspected.

Therefore:
- do not hard-code a guessed number of hours, days, shifts or ticks;
- require an active, versioned attachment policy reference before authorisation;
- policy data must carry maximum duration, permitted renewal count or review cadence, eligible authorising roles, and any emergency exception route;
- if no approved policy exists, the writer must fail closed and leave the home membership unchanged;
- an emergency exception must carry its own authority, scope, expiry and review event.

This makes the implementation policy-driven without turning an arbitrary model assumption into permanent Saltwater canon.

## 5. Controlled command surface

Implement only after the policy record and owning-schema references are confirmed:

- `propose_unit_temporary_attachment(...)`
- `authorise_unit_temporary_attachment(...)`
- `commence_unit_temporary_attachment(...)`
- `extend_unit_temporary_attachment(...)`
- `return_unit_temporary_attachment(...)`
- `cancel_unit_temporary_attachment(...)`
- `expire_due_unit_temporary_attachments(tick)` — deterministic, idempotent reconciliation; no wall-clock timer.

Every command validates current simulation tick, authority, source records, effective intervals, policy version and idempotency key. No command creates a personnel identity, career appointment or home-unit transfer.

## 6. Required acceptance evidence

### UNIT-011 — Add temporary attachment
- Create an authorised attachment for an NPC with a valid active primary home membership.
- Assert the home membership remains active and unchanged.
- Assert the host, purpose, authority, scope, supervisor, equipment responsibility, return condition, policy version and finite end tick are recorded.
- Reject missing/invalid home membership, host, supervisor, authority, policy or purpose.
- Reject an attachment that exceeds the active policy limit.
- Reject duplicate idempotency key replay without creating a second attachment.
- Prove no rank, post, career or personnel row is created or changed.

### UNIT-012 — Attachment expires
- Advance simulation tick to the planned end and prove expiry is due without wall-clock dependence.
- Prove the attachment cannot continue as active without a new authorised extension.
- Prove an authorised extension records a new event and policy decision.
- Prove return closes the attachment while preserving the home membership.
- Prove a paused simulation does not advance attachment time.
- Prove duplicate expiry processing is idempotent.
- Prove a late or out-of-order event cannot reopen a closed attachment.

## 7. Implementation sequence

1. Confirm the BP05 policy authority/reference and BP37 tick contract already used by current migrations.
2. Add the policy-versioned attachment ledger and append-only event table.
3. Add controlled writers and grants; deny direct writes.
4. Add disposable PostgreSQL acceptance tests for UNIT-011 and UNIT-012.
5. Wire migration and tests into the existing disposable PostgreSQL workflow after the current BP08 chain.
6. Run the full disposable PostgreSQL workflow and record its commit-specific result.
7. Update the 40-scenario evidence matrix only after executable tests pass.

## 8. Explicit non-goals

- No NPC is appointed or attached by this design.
- No maximum duration is invented.
- No new unit, personnel, career, general membership, roster or deployment subsystem is created.
- No production Neon migration, seed or write is authorised.
- No claim of UNIT-011/012 completion is made until the implementation and disposable PostgreSQL acceptance pass.

## 9. Confirmed owning-system interfaces — 2026-12-05

### BP05/BP30 authority

The existing BP30 authority proposal `db/proposals/0061_bp30_governance_authority_records.sql` supplies the authority-validation interface. The attachment writer must call:

`sw_governance.decision_authorises(decision_id, actor_ref, action, scope_kind, scope_ref, tick)`

The function checks the approved/approved-with-conditions decision, the approving actor, exact decision class and scope, effective/expiry ticks, matching authority grant recipient/action/scope/interval, and suspension/revocation history. It returns false when the decision or grant does not authorise the requested action at that tick.

Implementation consequences:
- `authority_ref` must resolve to an existing `sw_governance.governance_decision.decision_id`; it is not a free-text assertion.
- The writer must validate the exact actor, action, scope kind, scope reference and current committed tick through the BP30 function.
- Do not create an attachment-specific parallel authority-grant or approval ledger.
- Do not invent the action code, scope-kind vocabulary, approving office, delegated authority or emergency exception. Those values must be supplied by an approved BP30 policy/decision.
- The authority function is a command-role executable interface; game roles do not receive direct governance-table privileges.

### BP09 equipment responsibility

BP09 owns equipment issue, return, transfer and custody accountability. The attachment record may reference the applicable BP09 issue/custody or approved responsibility record, but must not copy inventory, create an equipment allocation, or treat an attachment authorisation as permission to issue restricted equipment. Actual issue/return remains a separate BP09 transaction with its own actor, authority, custody acknowledgement and idempotency.

### BP37 temporal contract

The current runtime schedule contract uses the committed `sw_runtime.state.world_tick`. Scheduling and dispatch require the running, player-present runtime state; paused or absent-player state does not advance or process due work. Attachment expiry therefore uses tick comparisons and owner-domain reconciliation only. It must not use wall-clock timers, elapsed real time, or a guessed tick-to-hour/day conversion.

### Remaining implementation gate

The BP30 proposal confirms an authority-validation function, but it does not by itself establish an approved temporary-attachment policy, duration maximum, renewal count/review cadence, eligible approver class, action code or scope vocabulary. The BP30 specification describes policy lifecycle, while the inspected authority proposal does not provide a policy-version registry suitable for this attachment rule. These inputs remain an explicit policy gate; the implementation must fail closed until the owning approved policy record and exact decision values exist.



## 10. Ledger schema proposal committed — 2026-12-05

Added `db/proposals/0154_bp08_temporary_attachment_ledger.sql`.

The proposal creates:
- `unit_temporary_attachment_policy_version`: immutable, versioned policy rows carrying maximum duration in BP37 ticks, renewal count, optional review interval, approved action/scope values, eligible authority codes and optional emergency-exception action/scope. No policy values are seeded.
- `unit_temporary_attachment`: typed attachment records referencing existing personnel, home membership, host unit, host supervisor, BP30 governance decision and BP09 equipment-responsibility reference. It has finite planned end ticks and an idempotency key.
- `unit_attachment_event`: append-only proposal, authorisation, commencement, extension, return, cancellation and expiry history.

Policy and event history are protected against update/delete/truncate. Direct table privileges are revoked from game command and read-only roles; read-only receives SELECT. The proposal does not create any NPC assignments or change home membership/career records.

**Important status:** this is a schema proposal only. It has not been applied to Neon, has not been added to a production migration, and has not yet been executed against disposable PostgreSQL. Controlled SECURITY DEFINER writers, temporal/authority guards, and UNIT-011/012 acceptance tests remain next. The schema intentionally contains no default policy and cannot authorise an attachment without a separately approved policy and valid BP30 decision.

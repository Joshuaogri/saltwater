# BP08 Temporary Attachment Lifecycle — Implementation Design

**Date:** 2026-12-05  
**Branch:** `main`  
**Blueprint:** BP-08 — Units and Deployment  
**Acceptance scenarios:** UNIT-011 and UNIT-012  
**State:** DESIGN READY FOR POLICY INPUT; NOT IMPLEMENTED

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

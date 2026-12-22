# BP11 Dispatch Board

**Status:** Dispatch board, multi-unit assignment, lifecycle transitions, append-only route reassessment and NPC restart-reconciliation reader implemented on `main`; scenario-level COM closure remains partial  
**Dependencies:** BP08 unit readiness; BP12 incident master  
**Production Neon:** unchanged

## Delivered

`runtime/bp11_dispatch_board.py` provides an officer-only dispatch board over the existing canonical records.

- `incident_queue` returns a bounded, priority-ordered queue of non-terminal BP12 incidents.
- `unit_readiness` reads the BP08 `sw_police.unit_readiness` projection and its unit capability catalogue.
- `snapshot` composes both views for a dispatcher console.

Every read requires a dedicated BP11 permission and is audited by the shared authorization service. Player principals cannot use the officer board. Database errors fail closed as service errors; no incident or unit records are mutated.

## Readiness is not assumed

BP09 now contributes verified resource readiness to `sw_police.unit_readiness.dispatch_eligible`. The officer board reads that canonical projection. The PostgreSQL NPC dispatch factory also joins the same projection and marks a unit dispatchable only when both the unit profile permits dispatch and BP09 reports `dispatch_eligible = true`. Staffing sufficiency or an available operational status alone can no longer make an NPC unit selectable.

BP11 deployment creation and lifecycle commands operate against canonical BP08 deployment records; the board remains a read model and does not create a second dispatch source of truth. The NPC dispatch factory is read-only and creates no persistent deployments.

## Tests

`tests/pkg001/test_bp11_dispatch_board.py` covers canonical incident queue reads, BP08 readiness projection, combined snapshot, zero assignment side effects, default-deny access, principal-kind separation and bounded queue limits. It is included in the PKG-001 Python workflow.

## Tests and current boundary

`tests/pkg001/test_postgres_npc_dispatch.py` now covers the canonical readiness gate: a resource-unready unit cannot be selected even when staffed and operationally available, while a resource-ready unit remains selectable. The disposable PostgreSQL integration verifies the NPC source against canonical BP05/BP08 records and ensures vacant posts do not fabricate a crew. The full disposable workflow is also exercising BP04's 20,000-name reservation acceptance before that integration step.

The NPC dispatch simulator remains a read-only simulation layer. Persistent deployment issue/acknowledgement/reassignment/completion continues through BP11/BP08's authorised command path. The BP11 lifecycle writer now atomically mirrors an incident deployment's acknowledgement into BP12 as `DISPATCH_ACKNOWLEDGED`, carrying deployment, unit, officer, authority and source references. A mirror failure rolls back the acknowledgement transaction; BP08 remains the deployment source of truth and BP12 the incident chronology. Disposable SQL acceptance checks this bridge and idempotent replay.

BP10 field-activity lifecycle and accepted two-sided handover are implemented in proposals 0073, 0143–0144 and the corresponding runtime handlers. A dispatch acknowledgement is not proof of departure or arrival: those transitions require BP10 field-activity events and source references. BP11 lifecycle acceptance now covers issue, acknowledgement, refusal, cancellation and reassignment transitions; cancellation/reassignment after departure preserve the last recorded unit location, and reassignment requires a distinct replacement deployment for the same incident to be acknowledged before an immutable old/new handover link is recorded. Route reassessments are append-only so corrected destinations do not overwrite prior route evidence. COM-039 still needs an explicit two-session race test; complete BP10 field-activity handover/arrival chronology and delivery acknowledgement of corrected destination routes remain outstanding. After an explicit unit refusal, the NPC Director now selects a fresh idempotency slot and excludes all previously assigned units; it does not automatically retry dispatcher cancellations.


## Multi-unit dispatch and freshness

The durable console supports an explicit `assign_multiple <incident-id> <unit-count>` command. The requested count is a dispatcher decision, not inferred from priority. Each unit receives its own BP08 deployment, crew membership and idempotency key. A unit is never selected twice in one group. If fewer distinct units are eligible, the command reports a partial assignment and the exact resource shortfall; it does not create placeholder units.

Automatic selection requires a unit-location event effective at the current simulation tick. An older last-known location is not treated as current. Route evidence must independently be feasible and current at that same tick.

BP04 owns the interagency service register (proposal 0219); BP09 owns console, channel and recipient configuration (proposal 0220). BP11 reads those owner records and applies only its outage overlay. No duplicate BP11-owned shadow registry or pre-seeded partner/device/channel is created.


## Restart reconciliation

Proposal 0221 exposes a read-only recovery queue for unfinished contacts, active deployments, unacknowledged messages, untransferred interagency requests, open outages and open operator-console sessions. The queue contains references and state only; it never auto-closes or replays work. The trusted dispatcher application exposes this queue through `npc_recovery_reader.snapshot()`. On restart, the NPC Director reads it and reconciles each item against its owning BP04/BP08/BP09/BP10/BP12 record before resuming it. Missing or contradictory owner evidence remains unresolved and is not guessed.

## Movement preservation and corrected destinations

BP08 proposal 0094 preserves the last recorded unit_status_event.location_ref when a deployment ends, is cancelled or is reassigned. The task destination is never treated as proof that a unit arrived there; an unknown location remains unknown. BP11 proposal 0206 now retains multiple append-only route assessments per deployment, keyed idempotently, and the assignment replay path reads the latest assessment. This supports a new route decision after a destination correction without overwriting the original assessment. COM-041 and COM-042 have disposable PostgreSQL scenario acceptance for post-departure reassignment/handover and cancellation with last-known location preservation. COM-043 is PASS: the disposable PostgreSQL scenario appends the corrected BP12 location and BP02/BP10 route, exposes the pending route update, rejects a non-crew acknowledgement, and accepts the current assigned crew member's acknowledgement and exact replay.

## Latest disposable validation

- BP11 dispatch state synchronisation and route-history acceptance are included in the full PKG-001 disposable PostgreSQL workflow.
- No production Neon schema or data has been changed.

The full disposable workflow now includes a two-session race acceptance for the BP08 allocation writer. It only runs when the canonical test database contains an actually dispatch-eligible unit with current crew and no active BP10 patrol commitment. If no such authoritative unit exists, the test reports SKIPPED rather than inventing a unit, officer, vehicle or staffing record; COM-039 remains partial until a real eligible roster is available for the race.

## Numerical patrol-coverage impact

Each successful single- or multi-unit assignment now returns a coverage_impact snapshot at the effective simulation tick: the number of active BP10 coverage plans in force, the number disrupted by the selected dispatch units, and the number preserved. Candidate selection excludes every unit committed to an active BP10 coverage plan, so a successful assignment reports zero disrupted plans. This is an auditable pre-dispatch impact check, not a forecast of geographic coverage quality or a substitute for BP10's coverage evidence.

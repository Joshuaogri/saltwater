# BP12 NPC incident supervision extensions

## Scope

This is a compact optional extension to the already accepted BP12 incident service. It reuses BP12's canonical incident assessment and immutable decision history, the existing BP12 command-handover builder/writer, BP08/BP10 assignment reconciliation and the shared Simulation Director. It creates no shadow incident, CAD, dispatch, deployment or staffing ledger.

## Implemented behaviours

1. **NPC-led escalation**
   - Escalates a live incident for critical severity, three or more repeat contacts, or a response wait of at least three simulation ticks.
   - Raises priority one step (priority 1 is the highest) and updates severity where the trigger supports it.
   - Records the change through `sw_incident.record_incident_assessment`, with an NPC Director actor, policy authority and deterministic idempotency key.
   - Terminal incidents and incidents without a trigger are not changed.

2. **Major-incident command**
   - Declares a coordinated command for a critical incident or a group of at least three active incidents sharing one explicit canonical cluster reference.
   - The supplied NPC Director commander selector chooses the commander; the player does not select an NPC.
   - Records the declaration in the existing append-only `sw_incident.incident_decision` ledger and links it to an `INCIDENT_DECISION_RECORDED` event.
   - Decision writes are transactionally idempotent and reject conflicting reuse of an idempotency key.

3. **Shift-to-shift incident handover**
   - The NPC Director selects an incoming commander different from the outgoing commander.
   - Reuses the BP08/BP10 assignment reconciliation and BP12 command-handover document builder.
   - The incoming NPC's acceptance is recorded in the handover document; unresolved deployments or reconciliation discrepancies block persistence.
   - Persists through the existing append-only `sw_incident.record_command_handover` API. Outstanding actions can be transferred rather than silently discarded.

## Runtime integration contract

`SimulationDirector` now accepts an optional BP12 incident supervisor and invokes it once per running, player-present cycle, after the existing BP42 `npc.act` authorization check. Paused or absent-player states freeze supervision.

`create_postgres_player_application` accepts two optional trusted host dependencies:

- `incident_supervision_provider(world_tick)`: reads current BP12 incidents, repeat-contact/response-delay signals, related-incident cluster groups, and handover contexts from their canonical owning services.
- `npc_commander_selector(exclude_ref, purpose)`: delegates commander selection to the existing NPC Director/workforce authority and returns the selected NPC reference.

Both must be supplied together. The provider must not infer repeat contacts from a generic source count or invent assignments, commanders, or cluster references. The handover context must include an authorised BP08/BP10 reconciliation snapshot. This preserves source ownership and prevents fabricated operational state.

## Verification boundary

Focused tests cover escalation rules, terminal-state protection, critical and clustered major-incident declarations, NPC selection, accepted handover persistence projection, unresolved-deployment rejection, and Simulation Director cycle/freeze integration. PostgreSQL adapters use existing BP12 tables/functions; production Neon is not touched.

The extension code is present and the composition hook is available. Automatic gameplay activation remains dependent on the trusted host supplying the canonical provider and NPC commander selector; this document does not claim those host dependencies are already configured in production.

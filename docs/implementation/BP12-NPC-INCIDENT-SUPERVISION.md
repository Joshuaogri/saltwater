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

The application composition now supplies these dependencies automatically: `PostgresBP12IncidentSupervisionProvider` reads the canonical BP12 incident/location/event records, and `PostgresNPCCommanderSelector` selects from effective BP08 command authority and eligible active NPC personnel. The provider remains read-only and deliberately leaves optional datasets empty when no canonical owner data is exposed; it does not infer repeat contacts, fabricate assignments, commanders or cluster references. Any supplied handover context must include an authorised BP08/BP10 reconciliation snapshot. This preserves source ownership and prevents fabricated operational state.

## Verification boundary

Focused tests cover escalation rules, terminal-state protection, critical and clustered major-incident declarations, NPC selection, accepted handover persistence projection, unresolved-deployment rejection, and Simulation Director cycle/freeze integration. PostgreSQL adapters use existing BP12 tables/functions; production Neon is not touched.

The provider and selector are implemented and automatically wired through the application composition path. Fast-feedback run [48202307929](https://github.com/Joshuaogri/saltwater/actions/runs/48202307929) passed all 30 jobs, including compile and incident-command tests. Disposable PostgreSQL validation [48202308034](https://github.com/Joshuaogri/saltwater/actions/runs/48202308034) passed. This verifies the implementation and disposable database gate; a live production simulation session has not been claimed or run. Production Neon remains untouched.


## Additional compact integrations

The same optional supervision cycle now also accepts four more bounded inputs:

4. **Related-incident detection**
   - Uses an explicit shared canonical cluster reference, or a strict fallback of exact location + exact category + receipt ticks within two ticks.
   - Records candidate relationships in BP12 decision history.
   - Never merges, closes or marks incidents as duplicates automatically; an NPC command decision is still required.

5. **Incident performance monitoring**
   - Calculates age, missing dispatch, missing arrival and stale-update exceptions from explicit canonical world ticks.
   - Uses default thresholds of 3 ticks for intake, 5 for dispatch-to-arrival and 5 for stale updates; the trusted host may pass reviewed alternatives.
   - Missing source timestamps are not invented. Exceptions are recorded in BP12 decision history for supervisor attention.

6. **Post-incident review**
   - Runs only after a terminal incident state.
   - The NPC Director selects a reviewer distinct from the previous incident commander.
   - Requires a supplied outcome summary and preserves any supplied source references, findings and lessons in the existing immutable decision ledger.

7. **Multi-agency coordination**
   - Requests assistance only from a canonical partner-registry entry explicitly marked AVAILABLE.
   - Records requests and source-referenced partner acknowledgements/progress in BP12 decision history.
   - BP12 does not dispatch partner resources or replace BP11's interagency registry/communications ownership; partner agencies remain responsible for their own operational state.

The optional supervision provider may now supply related-incident groups, performance incident snapshots, post-incident review contexts, interagency requests and source-linked interagency updates alongside the existing escalation, major-incident and shift-handover inputs. All snapshots and partner availability must come from their authoritative owning services. The Simulation Director continues to invoke the supervisor once per running, player-present cycle; paused/absent-player states remain frozen.

Focused regression coverage is in tests/pkg001/test_bp12_incident_intelligence.py. These additions are runtime decision/projection integrations over existing BP12 history, not new database tables or production data. No production Neon operation is permitted or required.

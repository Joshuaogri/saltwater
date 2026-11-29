# BP10 — Field Activity Lifecycle

**Status:** Initial persistent vertical slice implemented on `main`; disposable PostgreSQL acceptance pending  
**Dependencies:** BP08 deployment ledger; BP12 incident timeline; BP37 runtime clock; BP42 authorisation boundary  
**Production Neon:** unchanged

## Ownership

- BP08 owns the unit deployment and assigned crew.
- BP10 owns the actual field activity and its departure, arrival and completion history.
- BP12 owns the incident master and incident chronology.
- BP37 owns simulation time.
- BP42 authorises the officer-facing command service. The SQL writer functions are callable only by the trusted `sw_game_command` role; direct table access is revoked.

No duplicate deployment, crew, incident, resource, geography or clock record is created.

## Implemented lifecycle

Proposal `0073_bp10_field_activity_lifecycle.sql` adds:

- `sw_police.field_activity`: one active activity per deployment, stable activity ID, activity type, current state, start/arrival/completion ticks, optional start location, actual arrival location, actor, authority, reason, source and source-event links.
- `sw_police.field_activity_event`: append-only start, arrival and completion history.
- `start_field_activity(...)`: accepts only a currently active BP08 deployment and records departure as `en_route`.
- `record_field_activity_arrival(...)`: accepts only an `en_route` activity, records the actual arrival location/time and changes state to `on_scene`.
- `complete_field_activity(...)`: completes only an `on_scene` activity.

All commands require a running, player-present simulation and an effective tick no earlier than the committed world clock or preceding lifecycle event. Commands have idempotency keys and reject conflicting replay. The field-activity event history is immutable; direct game-role table writes are revoked.

## BP12 arrival bridge

For an incident deployment, BP10 arrival calls `sw_incident.record_operational_timeline_event(..., 'UNIT_ARRIVED', ...)` in the same PostgreSQL transaction. The event carries the actual BP10 activity ID, BP08 deployment ID, unit, actor, authority and source references. A missing/closed incident or failed timeline write aborts the arrival transaction. Non-incident patrol activities do not fabricate an incident event.

Dispatch acknowledgement remains distinct from departure and arrival:
- BP11/BP08 acknowledgement means the unit accepted the dispatch.
- BP10 `en_route` means field movement has actually commenced.
- BP10 `on_scene` means the arrival has been recorded at the stated location.
- BP10 `completed` means the field activity has ended; it does not close the BP08 deployment or BP12 incident.

## Acceptance

`tests/pkg001/bp10_field_activity_acceptance.sql` exercises the complete lifecycle using disposable fictional fixtures. It checks idempotent start/arrival/completion, conflicting arrival replay rejection, exactly one BP12 `UNIT_ARRIVED` event and correct field-activity/deployment/unit/actor/source provenance. The test is included in the PKG-001 disposable PostgreSQL workflow after BP12 schema installation and BP10 proposal application.

The BP10 acceptance step passed in disposable PostgreSQL workflow [46313202193](https://github.com/Joshuaogri/saltwater/actions/runs/46313202193), including lifecycle persistence, replay controls and the BP12 arrival mirror. The Python regression [46313202198](https://github.com/Joshuaogri/saltwater/actions/runs/46313202198) also passed, including the new BP10 officer-authorisation adapter tests. The full disposable PostgreSQL workflow is still running its later BP04 20,000-name and NPC-dispatch checks. Do not mark the entire BP10 division complete.

## Not yet implemented

This is not BP10 completion. Remaining work includes the BP42-authorised Python service adapter and field-activity reader/redaction, active-task board integration, real crew/attendance eligibility, travel and route derivation, patrol beats and coverage, movement events, contacts and observations, traffic and welfare workflows, assistance/distress, shift briefing/handover, supervisor review and NPC patrol execution.

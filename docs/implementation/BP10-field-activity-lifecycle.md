# BP10 — Field Activity Lifecycle

**Status:** Lifecycle, crew eligibility, explicit attendance, and authorised current-read slices implemented; movement checkpoint slice added on `main` and awaiting disposable SQL/Python verification; broader patrol gameplay remains outstanding  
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

The full disposable PostgreSQL workflow [46313202193](https://github.com/Joshuaogri/saltwater/actions/runs/46313202193) passed, including BP10 lifecycle persistence, replay controls and the BP12 arrival mirror. The Python regression [46314362869](https://github.com/Joshuaogri/saltwater/actions/runs/46314362869) passed the BP10 read-model tests. The later application-composition and console-render regression [46315699978](https://github.com/Joshuaogri/saltwater/actions/runs/46315699978) also passed. The separate BP10 read-model SQL ACL acceptance [46314273939](https://github.com/Joshuaogri/saltwater/actions/runs/46314273939) was still running at the last status check. The new application composition and console-render tests are now registered through the Python regression workflow. Do not mark the entire BP10 division complete.

## Not yet implemented

This is not BP10 completion. Remaining work includes field movement checkpoints and route validation, patrol beats and coverage, contacts and observations, traffic and welfare workflows, assistance/distress, shift briefing/handover, supervisor review and NPC patrol execution.


## Authorised current field-activity read model

Proposal `0074_bp10_field_activity_read_model.sql` adds the bounded `sw_police.current_field_activities(limit)` SECURITY DEFINER projection. It returns only active `en_route` and `on_scene` activities joined to the canonical BP08 deployment/unit identity. The underlying BP10 activity and immutable event tables remain unreadable directly by both game roles; only the bounded function is executable by the game read-only and command roles.

`runtime/bp10_field_activity_read.py` adds a PostgreSQL read port and BP42 officer-authorised wrapper. The wrapper requires an officer-level board grant, then independently authorises every disclosed field against the exact field-activity UUID. Unknown fields are omitted; malformed identities/states fail closed. The read port uses only the SQL function and validates row shape, UUID identities, unit identity and lifecycle state. Regression tests cover default-deny before database access, player-principal rejection, field-specific denial, malformed rows and bounded function use. The disposable SQL acceptance verifies table ACLs and function execution grants.

`create_postgres_dispatcher_application(...)` now composes the authorised BP10 reader, BP11 board, BP08 deployment port and BP11 lifecycle service into the officer dispatcher console. The console renders the current field-activity list, including unit, status and activity type. Composition tests verify that the trusted officer credential is passed only to the console and the reader remains BP42-authorised. No patrol-route, movement or observation workflow is implied. The new Python and SQL acceptance steps are registered in their respective GitHub Actions workflows; results are pending.


## Concrete PostgreSQL command adapter and dispatcher wiring (2026-11-29)

Added `runtime/bp10_field_activity_port.py`, a concrete adapter for the three canonical BP10 SECURITY DEFINER lifecycle functions: `start_field_activity`, `record_field_activity_arrival`, and `complete_field_activity`. It enforces exact command argument contracts, validates returned activity identity/status/event IDs, preserves the optional BP12 incident-arrival mirror ID, and wraps persistence failures without exposing database details. The adapter does not accept player credentials or invent actor identity; `PostgresFieldActivityService` authorizes the officer and derives `officer-person:<id>` before invoking it.

The trusted dispatcher application now composes and exposes both the authorised BP10 read model and the BP10 command service/port. The credential remains supplied by trusted host context. Added adapter contract tests for all three function calls, malformed/conflicting results, invalid ticks/arguments and error sanitisation, plus composition assertions. The main Python regression workflow now runs the adapter tests.

This closes the Python persistence-adapter and composition gap. It does not yet claim that an officer-facing command parser or gameplay action routes into the service; the dispatcher console remains focused on BP11 deployment operations and the BP10 active-activity feed. SQL lifecycle acceptance remains the authority for database-side state transitions and BP12 arrival mirroring. BP10 remains **PARTIAL** pending command-surface integration, crew/attendance validation and the remaining field-operations gameplay loop. Production Neon remains unchanged.


### Dispatcher command surface connection (2026-11-29)

The trusted BP11 dispatcher console now exposes three BP10 operations: start a field activity, record actual arrival, and complete the activity. Each method delegates to the composed officer-authorised BP10 service using the credential held in trusted host context; the credential is never taken from command arguments. Calls fail closed if the service is not configured. Application-composition and console tests verify all three delegations and trusted credential use. This is a callable application surface, not yet a player/NPC text-command grammar or a full in-game patrol workflow. BP10 remains PARTIAL.


### BP08 crew eligibility enforcement (2026-11-29)

The BP10 SQL lifecycle writer now validates the actual BP08 deployment crew at departure, arrival and completion. For the effective tick, each assigned member must have an active deployment-member assignment, a currently effective unit membership (including planned and actual end boundaries), and active/probationary police service. The crew must meet the unit's configured minimum size, and the officer issuing each field-activity lifecycle action must be a member of that assigned crew. BP08 remains the authoritative crew/assignment record; BP10 does not create a duplicate crew roster.

The disposable BP10 acceptance fixture now creates three temporary canonical BP03 people, BP06 personnel/service records and BP07 career/post appointments, which generate BP08 unit memberships through the normal post trigger. It selects a dispatchable unit with enough vacant sworn posts, assigns the minimum crew to a test deployment, derives the acting officer from that crew, and verifies that an officer outside the crew is rejected without creating a field activity. It also exercises normal departure, arrival, BP12 mirror and completion using the assigned officer. All fixture records are inside the acceptance transaction and roll back at the end. This validates deployment crew assignment and eligibility; explicit roll-call is implemented and verified in the later attendance section below. The updated BP10 lifecycle and crew-validation SQL acceptance passed in disposable PostgreSQL workflow [46319566416](https://github.com/Joshuaogri/saltwater/actions/runs/46319566416). The separate explicit attendance SQL acceptance is documented below. BP10 remains PARTIAL.


### Explicit crew roll-call and arrival attendance gate (2026-11-29)

Added `db/proposals/0075_bp10_field_activity_attendance.sql`. BP10 now has a current attendance projection and immutable attendance-event history, keyed to the existing BP08 deployment membership. Attendance states are `present`, `absent` and `excused`; records are explicit and are never inferred from unit assignment, GPS or deployment status. The officer recording attendance must themselves be an active member of the deployment crew, and the subject membership must still be assigned, effective and backed by active/probationary police service. Updates (for example absent to present) append history, idempotency is payload- and tick-bound, and attendance cannot be changed after arrival.

A database guard now prevents BP10 arrival unless every active assigned crew membership has an attendance record, the number of distinct present personnel meets the unit's minimum crew size, and the arriving officer is recorded present. BP08 remains the source of the crew roster; BP10 stores only activity-specific roll-call.

Added the officer-authorised Python service and PostgreSQL port, and exposed attendance recording through the trusted dispatcher console. Disposable SQL acceptance now checks attendance replay, absent-to-present correction history, rejection of arrival below minimum attendance, and successful arrival with the required crew present. The SQL proposal and acceptance are wired into disposable PostgreSQL CI. This implementation remains subject to successful CI; no production Neon migration has been applied.


### Attendance SQL verification correction (2026-11-30)

The first attendance acceptance run found an ambiguous conflict target in `record_field_activity_attendance(...)`. The upsert now names the `field_activity_attendance_pkey` constraint explicitly. In corrected disposable PostgreSQL run [46322089355](https://github.com/Joshuaogri/saltwater/actions/runs/46322089355), the complete BP10 field-activity lifecycle/crew/attendance acceptance step passed, and the authorised current-activity read-model/table-ACL step passed with attendance-table SELECT restrictions and writer-function grants verified. The full workflow was still running its later storage/calendar/NPC checks at documentation time. Python regression [46320122351](https://github.com/Joshuaogri/saltwater/actions/runs/46320122351) passed. This validates the attendance slice in disposable PostgreSQL only; production Neon remains unchanged.


### Field movement checkpoints (2026-11-30)

Proposal `0076_bp10_field_activity_movement.sql` adds append-only `sw_police.field_activity_movement_event` records. A checkpoint records the previous and next existing location references, sequence number, effective world tick, verified officer actor, BP08-derived authority, reason, source and idempotency key. It creates no coordinates, GPS stream, duplicate location, road segment or route geometry.

The SECURITY DEFINER writer accepts checkpoints only while the activity is `en_route`, the simulation is running and player-present, and the effective tick is not earlier than the committed world clock or departure. The supplied origin must equal the recorded start location or the preceding checkpoint destination; the actor must be an active assigned BP08 crew member with explicit `present` BP10 attendance. The activity row is locked while the next sequence is allocated. Conflicting idempotency replay, discontinuous movement and backward ticks are rejected. Movement history is immutable, and game roles cannot directly SELECT the event table; only the trusted command role can execute the writer.

A second guard requires an arrival location to match the last recorded movement destination when checkpoints exist. The disposable acceptance fixture now tests checkpoint creation, idempotent replay, rejection of a discontinuous origin, sequential history and arrival at the final checkpoint. The movement proposal and ACL checks are wired into disposable PostgreSQL CI. The Python command port, officer-authorised service and trusted dispatcher-console operation are also added, with regression tests registered. Verification is pending; BP10 remains PARTIAL and production Neon remains unchanged.


### Authorised movement history projection (2026-11-30)

Proposal `0077_bp10_field_movement_read_model.sql` adds the bounded SECURITY DEFINER function `current_field_activity_movements(activity_id, limit)`. It returns the selected activity's movement checkpoints in descending sequence order, with a maximum of 100 rows. The immutable movement table remains inaccessible directly to game roles; only the bounded projection is executable by the read/command roles.

The Python movement-history port validates UUID identity, event IDs, sequence, tick, field types and ordering. Its BP42 wrapper requires the separate officer grant `bp10.field_activity.movement.read` and independently authorises each disclosed field using `bp10.field_activity.movement.read_field`. The dispatcher application now composes this reader and exposes it through the trusted dispatcher console. Disposable PostgreSQL ACL acceptance and Python tests are registered. Verification remains pending; BP10 stays PARTIAL and production Neon is unchanged.


### Field observations (2026-11-30)

Proposal `0078_bp10_field_activity_observations.sql` adds an append-only observation record tied to an existing BP10 field activity. The writer accepts observations only while the activity is on scene and the simulation is running/player-present. The actor must be an active member of the linked BP08 deployment, recorded present in BP10 roll-call, and authorised through the BP42 officer service. Each observation stores a controlled category, narrative, optional opaque subject reference, location (defaulting to the recorded arrival location), effective tick, actor, BP08-derived authority, reason, source and idempotency key. It creates no duplicate subject or geography records. Direct game-role access to the observation table is revoked; the trusted command role alone can execute the writer.

The Python PostgreSQL port, officer-authorised service and trusted dispatcher-console method are connected. SQL acceptance checks persistence, default location, actor/source provenance, idempotent replay and conflicting replay rejection. Table and writer-function ACL checks are registered in disposable PostgreSQL CI. Verification remains pending; no production Neon migration has been applied and BP10 remains PARTIAL.


### Authorised observation history (2026-11-30)

Proposal `0079_bp10_field_observation_read_model.sql` exposes a bounded history projection for a single field activity, ordered newest first and capped at 100 records. The Python PostgreSQL port reads only that function, validates event and activity identities, category, source event, provenance fields and ordering. The BP42 wrapper requires officer-level `bp10.field_activity.observation.read` and independently redacts every field under `bp10.field_activity.observation.read_field` scoped to the exact observation. Denied or unknown fields are omitted. The reader is wired into the trusted dispatcher console and composition root.

Tests cover bounded function usage, cross-activity rejection, per-field denial and default-deny before database access. Disposable PostgreSQL acceptance verifies that a newly recorded observation appears in the projection with its actor and location provenance, and verifies execute grants/no PUBLIC access. The BP10 lifecycle, BP12 arrival bridge, observation projection and ACL checks passed in disposable PostgreSQL run 46325757065; the workflow is still completing the later BP04 20,000-name acceptance. No production Neon migration has been applied; BP10 remains PARTIAL.


### Integrated patrol activity review (2026-11-30)

The dispatcher console exposes `review_field_activity(field_activity_id, history_limit=50)`. The workflow requires the target to appear exactly once on the authorised current BP10 activity board, then gathers the current redacted activity projection, movement checkpoints and observation history. All three reads retain their own officer-level authorization and field-level redaction boundaries; history records are checked against the requested activity identity. The application composition root wires the current-state reader into the console. Tests cover successful assembly and rejection of an activity absent from the active board. The full Python regression passed in run 46325786245. The disposable PostgreSQL BP10 acceptance steps passed in run 46325757065; its later BP04 acceptance remains in progress. BP10 remains PARTIAL.


The dispatch board's current-activity section now includes each disclosed activity UUID so an officer can select the activity for review. `render_field_activity_review(review)` presents the authorised current activity, movement checkpoint sequence and field observations as a text-first patrol review. The renderer consumes already-redacted reader output and does not perform independent database access or bypass authorization.


### Single-activity review, including completed patrols (2026-11-30)

Proposal `0080_bp10_field_activity_review_read_model.sql` adds the bounded, UUID-scoped `sw_police.field_activity_review(activity_id)` SECURITY DEFINER projection. Unlike the active board feed, it returns one selected activity in any supported terminal or active state, including `completed`, and includes the completion tick plus canonical BP08 deployment/unit identity. It exposes no direct table grants; game roles receive execute only on the projection.

The BP10 PostgreSQL read port validates the requested activity identity, row shape, state and tick values. Its BP42 wrapper requires the separate officer-level `bp10.field_activity.review.read` grant and independently redacts each returned field. The dispatcher review now uses this single-activity reader rather than requiring the record to remain on the active board, while movement and observation histories retain their own independent authorization. The text renderer includes the completion tick. SQL acceptance verifies a completed activity can be retrieved with matching BP08 identity and the expected execute ACLs; these BP10 checks passed in disposable PostgreSQL run `46326687506`. The Python regression, including completed/unknown/cross-activity cases and officer default-deny/field-redaction checks, passed in run `46326992884`. The full disposable workflow is still processing the independent BP04 20,000-name acceptance. BP10 remains PARTIAL pending broader patrol workflows and final end-to-end acceptance. Production Neon remains unchanged.

### Authenticated officer command entry (2026-11-30)

Added `runtime/officer_command_runtime.py`, a separate officer-facing command boundary rather than reusing the player command gateway. Each invocation verifies the trusted session, requires `PrincipalKind.OFFICER`, a UUID principal and a positive active person ID, then composes the trusted dispatcher application. The supported read-only grammar is:

- `help` — show the officer command subset.
- `dispatch` — render the authorised dispatch board.
- `patrol review <activity-uuid>` — retrieve and render an authorised active or completed BP10 activity review.

The command text cannot supply credentials, principal identity or actor identity. The existing BP10 review, movement-history and observation-history readers retain their separate officer grants and field-level redaction. Player sessions, invalid identifiers, unknown commands and malformed shell quoting fail closed. Eight focused tests are registered in the main Python regression workflow.

This is a command-entry integration slice, not a complete patrol command grammar: departure, attendance, movement, observation, arrival and completion are still exposed through the trusted console/service methods and need a complete officer workflow. BP10 remains PARTIAL. No production Neon changes.

### Authenticated officer patrol operations (2026-11-30)

The officer command runtime now exposes the complete implemented BP10 field-activity service surface:

- `patrol start` — create a field activity against an existing BP08 deployment.
- `patrol attendance` — record present/absent/excused crew roll-call against an existing BP08 membership.
- `patrol move` — append a continuous location-reference movement checkpoint.
- `patrol observe` — record a controlled-category field observation.
- `patrol arrive` — record actual on-scene arrival.
- `patrol complete` — complete an on-scene field activity.
- `patrol review activity_id=<uuid>` — read an active or completed activity and its separately authorised movement/observation histories.

Commands use strict allowlisted `key=value` arguments, with shell-style quotes for multi-word text. UUIDs and non-negative effective world ticks are converted and validated before the database-backed application is constructed. Unknown, duplicate, missing and extra arguments fail before database access. The trusted session supplies the officer principal; the command line cannot provide credential or actor identity. Each operation delegates to the existing BP42-authorised service and its canonical SQL writer, retaining BP08 crew eligibility, roll-call, monotonic clock, idempotency and BP12 arrival-bridge checks.

The main-branch Python regression now covers all six command routes, typed argument conversion, player-session rejection and malformed input. This is the officer command surface for the currently implemented field-activity lifecycle, not the full BP10 division: patrol beat allocation, coverage planning, shift briefing/handover, supervisor review, distress/assistance, traffic/welfare specialisations and NPC patrol behaviour remain separate work. No production Neon changes.

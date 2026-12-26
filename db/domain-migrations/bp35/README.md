# BP35 shared event-log owner migrations

BP35 owns the append-only shared simulation event log. The contiguous owner chain is:

1. `0001` — BP16 task-overdue event type.
2. `0002` — narrow append/read/reference grants for BP08 (`sw_police_owner`) and BP33 (`sw_hr_owner`) event writers.

The owner runner is `scripts/migrate_bp35.py`, read-only by default. The owner roles are NOLOGIN and may append/read the event log but do not receive UPDATE or DELETE privileges. Production installation requires a separate, explicitly authorised migration operation.


## 0003 BP07 career event type and append-only grants

BP35 `0003` seeds the `CAREER_POST_APPOINTED` event type and grants the BP07 career owner append/read/reference access to the shared event log and identity sequences.


## 0004 BP35-01 durable event-work queue

Migration 0004 installs the previously disposable-validated BP35-01 event-work, prerequisite and attempt ledgers under `sw_runtime_owner`, with deterministic submit/claim/finalise functions and pause-safe guards. BP10 receives only schema USAGE and EXECUTE on `submit_event_work`; queue claim and finalisation remain with the trusted dispatch worker. The BP35 migration runner grants `sw_runtime_owner` USAGE on the BP35 event-log schema and SELECT/REFERENCES on the event log, switches to `sw_runtime_owner` for this migration, then returns to `sw_core_owner` for the BP35 ledger.

## 0005 BP15 case-owner assignment event

BP35 0005 registers CASE_OWNER_ASSIGNED, the canonical causation event required by BP15's atomic owner-assignment and BP41 notification bridge. BP15 remains the owner of the case record and case history; BP35 owns only the shared event-type catalogue and event-work queue.

## 0006 BP35 submit-only event intake for game commands

BP35 0006 changes `sw_runtime.submit_event_work` to a fixed-search-path SECURITY DEFINER function owned by `sw_runtime_owner` and grants EXECUTE to `sw_game_command` (as well as the existing police owner). Callers can enqueue only through the guarded function; they receive no direct INSERT, claim or finalisation privileges on the event-work tables. The BP35 owner runner switches to `sw_runtime_owner` for this migration.

## 0007 BP35 canonical text subject references

BP35 0007 adds nullable `subject_ref` text to `sw_core.simulation_event`, retaining the existing numeric `subject_id` for older event producers. Text-first domain identifiers such as BP15 case IDs are stored without lossy numeric conversion.


## 0008 BP08 deployment-resource event type

Migration 0008 registers `UNIT_DEPLOYMENT_RESOURCE_ASSIGNED`, emitted when BP08 reserves a BP09-managed vehicle/resource against an authorised deployment. BP35 owns the event catalogue; no operational records are seeded.


## 0009 BP11 corrected-route crew acknowledgement event

Migration 0009 registers `DISPATCH_ROUTE_UPDATE_ACKNOWLEDGED` for BP12 incident timeline records emitted when a currently assigned deployment crew member acknowledges a corrected destination route.

# BP35 shared event-log owner migrations

BP35 owns the append-only shared simulation event log. The contiguous owner chain is:

1. `0001` — BP16 task-overdue event type.
2. `0002` — narrow append/read/reference grants for BP08 (`sw_police_owner`) and BP33 (`sw_hr_owner`) event writers.

The owner runner is `scripts/migrate_bp35.py`, read-only by default. The owner roles are NOLOGIN and may append/read the event log but do not receive UPDATE or DELETE privileges. Production installation requires a separate, explicitly authorised migration operation.


## 0003 BP07 career event type and append-only grants

BP35 `0003` seeds the `CAREER_POST_APPOINTED` event type and grants the BP07 career owner append/read/reference access to the shared event log and identity sequences.


## 0004 BP35-01 durable event-work queue

Migration 0004 installs the previously disposable-validated BP35-01 event-work, prerequisite and attempt ledgers under `sw_runtime_owner`, with deterministic submit/claim/finalise functions and pause-safe guards. BP10 receives only schema USAGE and EXECUTE on `submit_event_work`; queue claim and finalisation remain with the trusted dispatch worker. The BP35 migration runner grants `sw_runtime_owner` USAGE on the BP35 event-log schema and SELECT/REFERENCES on the event log, switches to `sw_runtime_owner` for this migration, then returns to `sw_core_owner` for the BP35 ledger.


## 0005 BP08 deployment-resource event type

Migration 0005 registers `UNIT_DEPLOYMENT_RESOURCE_ASSIGNED`, the event emitted when BP08 reserves a BP09-managed vehicle/resource against an authorised deployment. The event catalogue remains BP35-owned; BP08 does not write event-type metadata itself. No operational event or deployment records are seeded.

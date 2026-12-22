# BP35 shared event-log owner migrations

BP35 owns the append-only shared simulation event log. The contiguous owner chain is:

1. `0001` — BP16 task-overdue event type.
2. `0002` — narrow append/read/reference grants for BP08 (`sw_police_owner`) and BP33 (`sw_hr_owner`) event writers.

The owner runner is `scripts/migrate_bp35.py`, read-only by default. The owner roles are NOLOGIN and may append/read the event log but do not receive UPDATE or DELETE privileges. Production installation requires a separate, explicitly authorised migration operation.

-- BP15 case-owner assignment is a first-class BP35 event.
-- This registers the event code only; the application writer creates the
-- canonical causation event and durable work item atomically with BP15 history.
BEGIN;

INSERT INTO sw_core.event_type(event_code, description)
VALUES (
  'CASE_OWNER_ASSIGNED',
  'A BP15 case owner assignment was committed to the authoritative case ledger'
)
ON CONFLICT (event_code) DO NOTHING;

COMMIT;

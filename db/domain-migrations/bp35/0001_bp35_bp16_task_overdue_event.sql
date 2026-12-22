-- BP35-owned registration of the BP16 simulation-tick overdue event.
-- Re-homed from the legacy global migration into the BP35 event-type owner stream.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'BP16_TASK_OVERDUE',
  'An open BP16 investigative task passed its simulation-tick deadline'
)
ON CONFLICT (event_code) DO NOTHING;

DO $verify$
DECLARE event_description text;
BEGIN
  SELECT description INTO event_description
  FROM sw_core.event_type WHERE event_code='BP16_TASK_OVERDUE';
  IF event_description IS DISTINCT FROM
     'An open BP16 investigative task passed its simulation-tick deadline' THEN
    RAISE EXCEPTION 'BP16 overdue event type conflicts with the BP35 event catalogue';
  END IF;
END
$verify$;

COMMIT;

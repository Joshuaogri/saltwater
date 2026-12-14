-- Register the authoritative BP16 overdue-task event consumed by BP35/BP41.
BEGIN;
INSERT INTO sw_core.event_type(event_code, description)
VALUES (
  'BP16_TASK_OVERDUE',
  'An open BP16 investigative task passed its simulation-tick deadline'
)
ON CONFLICT (event_code) DO NOTHING;
COMMIT;

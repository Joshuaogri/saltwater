-- BP37/runtime owner grants the BP07 career writer narrow state read/lock access.
BEGIN;
SET LOCAL ROLE sw_runtime_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_career_owner') IS NULL OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP07 career owner and canonical runtime state must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_runtime TO sw_police_career_owner;
GRANT SELECT ON TABLE sw_runtime.state TO sw_police_career_owner;
GRANT UPDATE(singleton,last_event_id) ON TABLE sw_runtime.state TO sw_police_career_owner;
RESET ROLE;
COMMIT;

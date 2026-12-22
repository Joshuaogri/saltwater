-- BP37/runtime owner grants BP33 and BP08 only the state read/lock columns they require.
BEGIN;
SET LOCAL ROLE sw_runtime_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_hr_owner') IS NULL
     OR to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP33/BP08 owner roles and canonical runtime state must exist first';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_runtime' AND table_name='state'
      AND column_name IN ('singleton','world_tick','last_event_id')
    GROUP BY table_schema,table_name HAVING count(*)=3
  ) THEN
    RAISE EXCEPTION 'runtime state lock/event columns are incomplete';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_runtime TO sw_hr_owner,sw_police_owner;
GRANT SELECT ON TABLE sw_runtime.state TO sw_hr_owner,sw_police_owner;
GRANT UPDATE(singleton,last_event_id) ON TABLE sw_runtime.state TO sw_hr_owner,sw_police_owner;
RESET ROLE;
COMMIT;

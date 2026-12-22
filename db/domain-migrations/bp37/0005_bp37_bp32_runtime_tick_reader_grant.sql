-- BP37/runtime owner grants BP32 read-only access to the canonical simulation tick.
BEGIN;
SET LOCAL ROLE sw_runtime_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_training_owner') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP37 runtime state and BP32 owner role must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_runtime TO sw_training_owner;
GRANT SELECT ON TABLE sw_runtime.state TO sw_training_owner;
RESET ROLE;
COMMIT;

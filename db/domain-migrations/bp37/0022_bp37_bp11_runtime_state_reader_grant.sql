-- BP37-owned read-only runtime-state interface for BP11 communications.
-- BP11 reads the authoritative clock/player-presence state; it does not own or advance it.
BEGIN;
SET LOCAL ROLE sw_runtime_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_comms_owner') IS NULL OR to_regclass('sw_runtime.state') IS NULL THEN
    RAISE EXCEPTION 'BP11 communications owner and BP37 runtime state must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_runtime TO sw_comms_owner;
GRANT SELECT ON sw_runtime.state TO sw_comms_owner;
RESET ROLE;
COMMIT;

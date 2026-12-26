-- BP10 owner-side read grant for BP11 restart reconciliation.
-- BP08 owns deployment state; BP11 may only read the canonical deployment projection.
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_comms_owner') IS NULL
     OR to_regclass('sw_police.unit_deployment') IS NULL THEN
    RAISE EXCEPTION 'BP11 owner role and canonical BP08 deployment relation must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_comms_owner;
GRANT SELECT ON sw_police.unit_deployment TO sw_comms_owner;
RESET ROLE;
COMMIT;

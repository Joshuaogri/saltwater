-- BP05-owned schema visibility required by the BP32 qualification owner.
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_training_owner') IS NULL THEN
    RAISE EXCEPTION 'sw_training_owner must be provisioned before the BP05/BP32 interface grant';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_police')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_police_owner') THEN
    RAISE EXCEPTION 'sw_police schema owner mismatch';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_training_owner;
RESET ROLE;
COMMIT;

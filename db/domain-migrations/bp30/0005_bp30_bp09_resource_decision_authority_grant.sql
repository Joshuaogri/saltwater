-- BP30 owner contract: permit the BP09 owner to evaluate resource-management decisions.
BEGIN;
DO $preflight$
BEGIN
  IF to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL
     OR to_regrole('sw_police_owner') IS NULL THEN
    RAISE EXCEPTION 'BP30 BP09 authority grant prerequisites are missing';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_governance TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_police_owner;
COMMIT;

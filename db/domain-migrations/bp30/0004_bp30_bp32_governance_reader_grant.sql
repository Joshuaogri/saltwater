-- BP30-owned execute-only governance decision contract for BP32.
BEGIN;
SET LOCAL ROLE sw_governance_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_training_owner') IS NULL
     OR to_regclass('sw_governance.governance_decision') IS NULL
     OR to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP30 governance records/reader and BP32 owner role must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_governance TO sw_training_owner;
GRANT REFERENCES ON TABLE sw_governance.governance_decision TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner;
RESET ROLE;
COMMIT;

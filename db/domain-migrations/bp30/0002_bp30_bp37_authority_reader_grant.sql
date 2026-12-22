-- BP30 grants BP37 runtime the narrow, read-only authority decision interface.
BEGIN;

RESET ROLE;
SET ROLE sw_governance_owner;
GRANT USAGE ON SCHEMA sw_governance TO sw_runtime_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_runtime_owner;
RESET ROLE;
SET ROLE sw_governance_owner;

COMMIT;

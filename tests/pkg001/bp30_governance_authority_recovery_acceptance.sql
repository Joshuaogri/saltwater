\set ON_ERROR_STOP on
-- Run in a new psql process after the writer transaction committed. This proves
-- BP30 authority records and their resolver survive connection/process restart.
DO $bp30_recovery$
DECLARE
  v_ok boolean;
  v_grants integer;
  v_events integer;
  v_decisions integer;
BEGIN
  SELECT count(*) INTO v_grants
  FROM sw_governance.authority_grant
  WHERE authority_grant_id='TEST-BP30-REORG-GRANT';
  SELECT count(*) INTO v_events
  FROM sw_governance.authority_grant_event
  WHERE authority_grant_id='TEST-BP30-REORG-GRANT';
  SELECT count(*) INTO v_decisions
  FROM sw_governance.governance_decision
  WHERE decision_id IN ('TEST-BP30-REORG-DECISION','TEST-BP30-EXPIRED-DECISION');
  IF v_grants<>1 OR v_events<>4 OR v_decisions<>2 THEN
    RAISE EXCEPTION 'BP30 committed records were not recovered: grants %, events %, decisions %',
      v_grants,v_events,v_decisions;
  END IF;

  SELECT sw_governance.decision_authorises(
    'TEST-BP30-REORG-DECISION','TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',7
  ) INTO v_ok;
  IF NOT v_ok THEN
    RAISE EXCEPTION 'BP30 authority resolver failed after a new database connection';
  END IF;

  SELECT sw_governance.decision_authorises(
    'TEST-BP30-REORG-DECISION','TEST-APPROVER','organisation_reorganisation',
    'police_service','SWPS-DEP-001',8
  ) INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'revoked BP30 grant recovered as active'; END IF;
END
$bp30_recovery$;

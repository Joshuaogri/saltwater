\set ON_ERROR_STOP on
BEGIN;
DO $bp12_handover_timeline_test$
DECLARE
  v_def text;
  v_row_count bigint;
BEGIN
  IF to_regprocedure('sw_incident.operational_timeline(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP12 operational timeline reader is missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_incident.operational_timeline(integer)'::regprocedure
  ) INTO v_def;
  IF position('field_activity_handover' IN v_def)=0
     OR position('receiving_deployment_id' IN v_def)=0
     OR position('deployment_type' IN v_def)=0
     OR position('incident_ref' IN v_def)=0
     OR position('FIELD_ACTIVITY_HANDED_OVER' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP12 timeline does not project accepted BP10 handovers through incident deployment linkage';
  END IF;
  IF position('UNION ALL' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP12 timeline must retain its existing dispatch/arrival events while adding handovers';
  END IF;
  IF to_regclass('sw_police.field_activity_handover') IS NULL THEN
    RAISE EXCEPTION 'BP10 authoritative handover ledger is missing';
  END IF;
  -- Execute the actual read model, not just inspect its stored definition.
  -- An empty result is valid; this verifies the complete UNION/JOIN contract compiles.
  SELECT count(*) INTO v_row_count
  FROM sw_incident.operational_timeline(-2147483648);
END
$bp12_handover_timeline_test$;
ROLLBACK;

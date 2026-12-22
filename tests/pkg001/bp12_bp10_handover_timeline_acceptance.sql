\set ON_ERROR_STOP on
BEGIN;
DO $bp12_handover_timeline_test$
DECLARE
  v_def text;
  v_row_count bigint;
  v_handover_code_occurrences integer;
  v_unique_field_activity boolean;
  v_unique_source_event boolean;
BEGIN
  IF to_regprocedure('sw_incident.operational_timeline(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP12 operational timeline reader is missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_incident.operational_timeline(integer)'::regprocedure
  ) INTO v_def;

  -- Preserve the pre-existing BP12 event stream and add only the BP10 source
  -- event through the receiving deployment's canonical incident task_ref.
  IF position('field_activity_handover' IN v_def)=0
     OR position('receiving_deployment_id' IN v_def)=0
     OR position('deployment_type' IN v_def)=0
     OR position('incident_ref' IN v_def)=0
     OR position('FIELD_ACTIVITY_HANDED_OVER' IN v_def)=0
     OR position('UNION ALL' IN v_def)=0
     OR position('DISPATCH_ACKNOWLEDGED' IN v_def)=0
     OR position('UNIT_ARRIVED' IN v_def)=0
     OR position('se.event_id=h.source_event_id' IN v_def)=0
     OR position('i.incident_ref=d.task_ref' IN v_def)=0
     OR position('d.deployment_type=''incident''' IN v_def)=0
     OR position('d.deployment_id=h.receiving_deployment_id' IN v_def)=0
     OR position('JOIN sw_core.simulation_event se ON se.event_id=h.source_event_id' IN v_def)=0
     OR position('JOIN sw_incident.incident i ON i.incident_ref=d.task_ref' IN v_def)=0
     OR position('et.event_code=''FIELD_ACTIVITY_HANDED_OVER''' IN v_def)=0
     OR position('i.incident_id=p_incident_id' IN v_def)=0
     OR position('INSERT INTO sw_incident' IN upper(v_def))>0 THEN
    RAISE EXCEPTION 'BP12 timeline does not preserve existing events and project the original BP10 handover event through the receiving incident deployment';
  END IF;

  -- The projection must expose the authoritative handover ledger details,
  -- including both NPC actors and both deployments, without a BP12 copy.
  IF position('handover_id' IN v_def)=0
     OR position('field_activity_id' IN v_def)=0
     OR position('releasing_deployment_id' IN v_def)=0
     OR position('accepting_actor_ref' IN v_def)=0
     OR position('releasing_actor_ref' IN v_def)=0
     OR position('location_ref' IN v_def)=0
     OR position('reason' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP12 handover projection omits required source ledger details';
  END IF;

  IF to_regclass('sw_police.field_activity_handover') IS NULL THEN
    RAISE EXCEPTION 'BP10 authoritative handover ledger is missing';
  END IF;

  -- A single authoritative BP10 handover can be projected at most once:
  -- both the activity and source event are unique in the ledger.
  SELECT count(*)=1 INTO v_unique_field_activity
  FROM pg_constraint
  WHERE conrelid='sw_police.field_activity_handover'::regclass
    AND contype='u'
    AND conkey=ARRAY[
      (SELECT attnum FROM pg_attribute
       WHERE attrelid='sw_police.field_activity_handover'::regclass
         AND attname='field_activity_id')
    ]::smallint[];
  SELECT count(*)=1 INTO v_unique_source_event
  FROM pg_constraint
  WHERE conrelid='sw_police.field_activity_handover'::regclass
    AND contype='u'
    AND conkey=ARRAY[
      (SELECT attnum FROM pg_attribute
       WHERE attrelid='sw_police.field_activity_handover'::regclass
         AND attname='source_event_id')
    ]::smallint[];
  IF NOT v_unique_field_activity OR NOT v_unique_source_event THEN
    RAISE EXCEPTION 'BP10 handover ledger must enforce one handover per activity and one projection source event';
  END IF;

  -- Exactly one projection branch may emit the handover event code.
  SELECT (length(v_def)-length(replace(v_def,'FIELD_ACTIVITY_HANDED_OVER','')))
         / length('FIELD_ACTIVITY_HANDED_OVER')
    INTO v_handover_code_occurrences;
  IF v_handover_code_occurrences<>1 THEN
    RAISE EXCEPTION 'BP12 timeline must project each BP10 handover through exactly one source-event branch';
  END IF;

  -- Execute the actual read model to compile its complete UNION/JOIN contract.
  -- This structural check is not a substitute for seeded positive E2E coverage.
  SELECT count(*) INTO v_row_count
  FROM sw_incident.operational_timeline(-2147483648);
END
$bp12_handover_timeline_test$;
ROLLBACK;

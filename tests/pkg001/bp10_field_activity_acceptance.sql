\set ON_ERROR_STOP on
BEGIN;
DO $bp10$
DECLARE
  v_incident_id integer;
  v_unit_id text;
  v_deployment_id uuid:=gen_random_uuid();
  v_activity_id uuid:=gen_random_uuid();
  v_source_event_id bigint;
  v_start_event_id bigint;
  v_start_replay_id bigint;
  v_arrival_event_id bigint;
  v_arrival_replay_id bigint;
  v_incident_event_id bigint;
  v_incident_replay_id bigint;
  v_completion_event_id bigint;
  v_completion_replay_id bigint;
  v_error text;
  v_status text;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true
  WHERE singleton=1 AND state=1;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present) THEN
    RAISE EXCEPTION 'BP10 acceptance requires running player-present runtime';
  END IF;

  v_incident_id:=sw_incident.create_incident(
    'system','BP10-ACCEPTANCE-INCIDENT-001',
    'Fictional incident for BP10 field activity acceptance.',
    'test:bp10','BP10-ACCEPTANCE-INCIDENT-CREATE-001',
    NULL,'unknown','unclassified',3::smallint,'moderate',
    'Fictional test location','SWPS-BP10-TEST-LOCATION','raw','unknown',NULL
  );
  SELECT unit_id INTO v_unit_id FROM sw_police.unit_profile
  WHERE dispatchable ORDER BY unit_id LIMIT 1;
  IF v_unit_id IS NULL THEN RAISE EXCEPTION 'BP10 acceptance requires a dispatchable unit fixture'; END IF;

  v_source_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),0,
    'BP10-ACCEPTANCE-DEPLOYMENT-SOURCE-001','officer-person:1','bp08',
    'test:bp10:deployment-source',NULL,v_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,objective,authority_ref,
    start_tick,status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_deployment_id,v_unit_id,'incident',
    (SELECT incident_ref FROM sw_incident.incident WHERE incident_id=v_incident_id),
    'Fictional BP10 field response','bp10-test-authority',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
    'active',3,v_source_event_id,'BP10-ACCEPTANCE-DEPLOYMENT-001',
    'test:bp10:deployment'
  );

  SELECT event_id INTO v_start_event_id
  FROM sw_police.start_field_activity(
    v_activity_id,v_deployment_id,'incident_response','officer-person:1',
    'SWGEO-TEST-STATION','Begin response movement',
    'test:bp10:departure','BP10-ACCEPTANCE-START-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_start_replay_id
  FROM sw_police.start_field_activity(
    v_activity_id,v_deployment_id,'incident_response','officer-person:1',
    'SWGEO-TEST-STATION','Begin response movement',
    'test:bp10:departure','BP10-ACCEPTANCE-START-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_start_event_id<>v_start_replay_id
     OR (SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id)<>'en_route' THEN
    RAISE EXCEPTION 'BP10 departure persistence/idempotency failed';
  END IF;

  SELECT event_id,incident_event_id INTO v_arrival_event_id,v_incident_event_id
  FROM sw_police.record_field_activity_arrival(
    v_activity_id,'officer-person:1','SWGEO-TEST-INCIDENT-SITE',
    'Arrived at the recorded incident access point',
    'test:bp10:arrival','BP10-ACCEPTANCE-ARRIVAL-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id,incident_event_id INTO v_arrival_replay_id,v_incident_replay_id
  FROM sw_police.record_field_activity_arrival(
    v_activity_id,'officer-person:1','SWGEO-TEST-INCIDENT-SITE',
    'Arrived at the recorded incident access point',
    'test:bp10:arrival','BP10-ACCEPTANCE-ARRIVAL-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_arrival_event_id<>v_arrival_replay_id
     OR v_incident_event_id<>v_incident_replay_id
     OR v_incident_event_id IS NULL
     OR (SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id)<>'on_scene'
     OR (SELECT count(*) FROM sw_incident.operational_timeline(v_incident_id)
         WHERE event_code='UNIT_ARRIVED')<>1
     OR NOT EXISTS (
       SELECT 1 FROM sw_incident.operational_timeline(v_incident_id)
       WHERE event_id=v_incident_event_id
         AND attributes->>'field_activity_ref'=v_activity_id::text
         AND attributes->>'assignment_ref'=v_deployment_id::text
         AND attributes->>'unit_ref'=v_unit_id
         AND attributes->>'actor_ref'='officer-person:1'
         AND attributes->>'source_ref'='test:bp10:arrival'
     ) THEN
    RAISE EXCEPTION 'BP10 arrival did not atomically mirror correct provenance into BP12';
  END IF;

  SELECT event_id INTO v_completion_event_id
  FROM sw_police.complete_field_activity(
    v_activity_id,'officer-person:1','Incident attendance task completed',
    'test:bp10:completion','BP10-ACCEPTANCE-COMPLETE-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT event_id INTO v_completion_replay_id
  FROM sw_police.complete_field_activity(
    v_activity_id,'officer-person:1','Incident attendance task completed',
    'test:bp10:completion','BP10-ACCEPTANCE-COMPLETE-001',
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  SELECT status INTO v_status FROM sw_police.field_activity WHERE field_activity_id=v_activity_id;
  IF v_completion_event_id<>v_completion_replay_id OR v_status<>'completed'
     OR (SELECT count(*) FROM sw_police.field_activity_event
         WHERE field_activity_id=v_activity_id)<>3 THEN
    RAISE EXCEPTION 'BP10 field activity completion/history/idempotency failed';
  END IF;

  BEGIN
    PERFORM sw_police.record_field_activity_arrival(
      v_activity_id,'officer-person:1','SWGEO-DIFFERENT',
      'Conflicting arrival replay','test:bp10:arrival',
      'BP10-ACCEPTANCE-ARRIVAL-CONFLICT-001',
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    );
    RAISE EXCEPTION 'BP10 conflicting arrival replay was accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    IF v_error<>'field activity arrival already recorded with different details' THEN RAISE; END IF;
  END;
END
$bp10$;
ROLLBACK;
SELECT 'BP10 field activity lifecycle and BP12 arrival bridge acceptance passed' AS result;

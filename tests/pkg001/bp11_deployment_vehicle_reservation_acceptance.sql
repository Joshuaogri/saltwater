\set ON_ERROR_STOP on
BEGIN;
DO $bp11_vehicle$
DECLARE
  v_tick bigint;
  v_asset_id text;
  v_first_deployment uuid:=gen_random_uuid();
  v_second_deployment uuid:=gen_random_uuid();
  v_source_event bigint;
  v_transition_event bigint;
  v_assignment_id uuid;
  v_assignment_event bigint;
  v_replay_assignment_id uuid;
  v_replay_event bigint;
  v_reuse_assignment_id uuid;
  v_reuse_event bigint;
  v_incident_id integer;
  v_incident_event bigint;
  v_route_assessment_id uuid;
  v_route_replay_id uuid;
  v_route_total bigint;
  v_route_replayed boolean;
  v_route_evidence jsonb;
  v_blocked boolean;
  v_actor text:='officer-person:1';
  v_error text;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_ref,
    source_ref,attributes,idempotency_key
  )
  SELECT event_type_id,clock_timestamp(),v_tick,'incident','SWI-TEST-BP11-ROUTE-001',
    'test:bp11:route:incident',
    jsonb_build_object('fixture','BP11 route assessment acceptance'),
    'test:bp11:route:incident'
  FROM sw_core.event_type WHERE event_code='INCIDENT_CREATED'
  RETURNING event_id INTO v_incident_event;

  INSERT INTO sw_incident.incident(
    incident_ref,status,source_type,source_record_id,caller_identity_state,
    original_report_text,category_code,priority,severity_code,priority_rationale,
    received_tick,created_tick,updated_tick,created_by_ref,created_event_id,
    last_event_id,idempotency_key
  ) VALUES (
    'SWI-TEST-BP11-ROUTE-001','ASSESSED','system','test:bp11:route:incident',
    'not_applicable','Disposable route assessment fixture','traffic',2,'moderate',
    'Controlled route evidence acceptance fixture',v_tick,v_tick,v_tick,
    v_actor,v_incident_event,v_incident_event,'test:bp11:route:incident'
  ) RETURNING incident_id INTO v_incident_id;

  INSERT INTO sw_incident.incident_location(
    incident_id,location_role,location_type,location_ref,raw_description,
    confidence,effective_tick,source_event_id,source_ref
  ) VALUES (
    v_incident_id,'primary','raw','bp02:location:route-test',
    'Disposable BP11 route assessment fixture','high',v_tick,
    v_incident_event,'test:bp11:route:incident-location'
  );


  SELECT a.asset_id INTO STRICT v_asset_id
  FROM sw_police.resource_asset a
  JOIN sw_police.resource_model rm USING(resource_model_id)
  JOIN sw_police.resource_allocation ra USING(asset_id)
  WHERE ra.unit_id='SWPS-UNIT-PATROL' AND ra.status='active'
    AND ra.effective_to_tick IS NULL AND a.lifecycle_state='allocated'
    AND a.serviceability_state='serviceable' AND rm.category_code='vehicle'
  ORDER BY a.asset_id LIMIT 1;

  -- BP09 vehicle reservation gate now requires a complete, current fleet profile
  -- and passing inspection. Establish only this disposable fixture vehicle.
  INSERT INTO sw_police.vehicle_profile(
    vehicle_asset_id,fleet_number,registration_mark,vehicle_type,make_model,
    ownership_kind,ownership_ref,home_base_ref,assigned_unit_id,energy_kind,
    energy_capacity,minimum_dispatch_energy,odometer_value,current_energy,
    roadworthiness_state,source_ref
  ) VALUES (
    v_asset_id,'TEST-FLEET-BP11-001','TEST-REG-BP11-001','patrol',
    'Disposable BP11 readiness fixture','owned','test:bp11:vehicle-owner',
    'SWPS-UNIT-POOL:SWPS-UNIT-PATROL','SWPS-UNIT-PATROL','petrol',
    60,15,0,30,'roadworthy','test:bp11:vehicle-profile'
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,
    source_ref,attributes,idempotency_key
  )
  SELECT event_type_id,transaction_timestamp(),v_tick,'resource_asset',NULL,v_asset_id,
    'test:bp11:vehicle-inspection-event',
    jsonb_build_object('fixture','BP11 vehicle reservation acceptance','asset_id',v_asset_id),
    'test:bp11:vehicle-inspection-event'
  FROM sw_core.event_type WHERE event_code='RESOURCE_ASSET_INSPECTED'
  RETURNING event_id INTO v_source_event;

  INSERT INTO sw_police.resource_asset_inspection(
    inspection_id,asset_id,inspection_kind,outcome,checklist_version,findings,
    inspected_tick,next_due_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES (
    'TEST-BP11-VEHICLE-INSPECTION',v_asset_id,'pre_use','passed',
    'BP11-VEHICLE-FIXTURE-V1','Disposable fixture vehicle inspection passed.',
    v_tick,v_tick+1000,v_actor,'bp11-vehicle-test-authority',
    'Create a valid vehicle-readiness fixture for the deployment reservation test.',
    'test:bp11:vehicle-inspection',v_source_event
  );

  v_source_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    v_tick,0,'BP11-VEHICLE-FIRST-SOURCE',v_actor,'bp08',
    'test:bp11:vehicle:first',NULL,v_first_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,objective,
    authority_ref,start_tick,status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_first_deployment,'SWPS-UNIT-PATROL','incident','SWI-TEST-BP11-ROUTE-001',
    'bp02:location:route-test','BP11 vehicle reservation test',
    'bp11-vehicle-test-authority',v_tick,'authorised',3,v_source_event,
    'BP11-VEHICLE-FIRST-DEPLOYMENT','test:bp11:vehicle:first'
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_first_deployment,v_source_event,'authorised','awaiting_approval','authorised',
    v_tick,v_actor,'bp11-vehicle-test-authority',
    'Authorise disposable BP11 route assessment deployment',
    'test:bp11:route:deployment-authorised'
  );

  v_route_evidence:=jsonb_build_object(
    'release_id','bp02-release:test-v1',
    'graph_version','bp02-graph:test-v1',
    'policy_ref','bp10-route-policy:test-v1',
    'policy_version',1,
    'mode','motor_vehicle',
    'origin_node_ref','bp02:node:unit-patrol',
    'destination_node_ref','bp02:node:incident',
    'route_edge_refs',jsonb_build_array('bp02:edge:test-1'),
    'route_leg_ticks',jsonb_build_array(3),
    'total_ticks',3,
    'world_tick',v_tick,
    'feasible',true
  );

  SELECT assessment_id,total_ticks,replayed
  INTO STRICT v_route_assessment_id,v_route_total,v_route_replayed
  FROM sw_police.record_dispatch_route_assessment(
    v_first_deployment,v_incident_id,'SWPS-UNIT-PATROL',v_actor,v_tick,
    v_route_evidence,'test:bp11:route:assessment'
  );
  IF v_route_replayed OR v_route_total<>3 THEN
    RAISE EXCEPTION 'BP11 route assessment did not persist its initial tick-bound evidence';
  END IF;

  SELECT assessment_id,total_ticks,replayed
  INTO STRICT v_route_replay_id,v_route_total,v_route_replayed
  FROM sw_police.record_dispatch_route_assessment(
    v_first_deployment,v_incident_id,'SWPS-UNIT-PATROL',v_actor,v_tick,
    v_route_evidence,'test:bp11:route:assessment'
  );
  IF NOT v_route_replayed OR v_route_replay_id<>v_route_assessment_id
     OR v_route_total<>3 THEN
    RAISE EXCEPTION 'BP11 route assessment exact replay was not idempotent';
  END IF;

  v_blocked:=false;
  BEGIN
    UPDATE sw_police.dispatch_route_assessment
    SET total_ticks=99 WHERE assessment_id=v_route_assessment_id;
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 route assessment evidence was mutable';
  END IF;

  SELECT deployment_resource_id,event_id
  INTO STRICT v_assignment_id,v_assignment_event
  FROM sw_police.assign_unit_deployment_vehicle(
    v_first_deployment,v_asset_id,'primary_vehicle',v_actor,
    'bp11-vehicle-test-authority','Reserve the Patrol vehicle for this deployment',
    'test:bp11:vehicle:first-assignment','BP11-VEHICLE-FIRST-ASSIGNMENT',v_tick
  );
  SELECT deployment_resource_id,event_id
  INTO STRICT v_replay_assignment_id,v_replay_event
  FROM sw_police.assign_unit_deployment_vehicle(
    v_first_deployment,v_asset_id,'primary_vehicle',v_actor,
    'bp11-vehicle-test-authority','Reserve the Patrol vehicle for this deployment',
    'test:bp11:vehicle:first-assignment','BP11-VEHICLE-FIRST-ASSIGNMENT',v_tick
  );
  IF v_assignment_id<>v_replay_assignment_id OR v_assignment_event<>v_replay_event
     OR (SELECT count(*) FROM sw_police.unit_deployment_resource_event
         WHERE deployment_resource_id=v_assignment_id AND event_kind='assigned')<>1 THEN
    RAISE EXCEPTION 'BP11 vehicle assignment exact replay/provenance failed';
  END IF;

  v_source_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    v_tick,0,'BP11-VEHICLE-SECOND-SOURCE',v_actor,'bp08',
    'test:bp11:vehicle:second',NULL,v_second_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,objective,authority_ref,start_tick,
    status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_second_deployment,'SWPS-UNIT-PATROL','incident','BP11 competing vehicle test',
    'bp11-vehicle-test-authority',v_tick,'authorised',3,v_source_event,
    'BP11-VEHICLE-SECOND-DEPLOYMENT','test:bp11:vehicle:second'
  );

  BEGIN
    PERFORM * FROM sw_police.assign_unit_deployment_vehicle(
      v_second_deployment,v_asset_id,'primary_vehicle',v_actor,
      'bp11-vehicle-test-authority','Attempt to double-book the Patrol vehicle',
      'test:bp11:vehicle:second-assignment','BP11-VEHICLE-SECOND-ASSIGNMENT',v_tick
    );
    RAISE EXCEPTION 'BP11 allowed one vehicle to be reserved by two deployments';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  UPDATE sw_police.unit_deployment SET status='active'
  WHERE deployment_id=v_first_deployment;
  UPDATE sw_police.unit_deployment SET status='completed',actual_end_tick=v_tick
  WHERE deployment_id=v_first_deployment;
  v_transition_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_COMPLETED','police','bp08:deployment:transition',1,1,
    v_tick,0,'BP11-VEHICLE-FIRST-COMPLETED',v_actor,'bp08',
    'test:bp11:vehicle:first-completed',NULL,v_first_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_first_deployment,v_transition_event,'completed','active','completed',
    v_tick,v_actor,'bp11-vehicle-test-authority',
    'Vehicle deployment completed and resource returned to unit pool',
    'test:bp11:vehicle:first-completed'
  );

  IF (SELECT released_tick FROM sw_police.unit_deployment_resource
      WHERE deployment_resource_id=v_assignment_id) IS DISTINCT FROM v_tick
     OR (SELECT count(*) FROM sw_police.unit_deployment_resource_event
         WHERE deployment_resource_id=v_assignment_id AND event_kind='released')<>1 THEN
    RAISE EXCEPTION 'BP11 terminal deployment event did not release the reserved vehicle';
  END IF;

  SELECT deployment_resource_id,event_id
  INTO STRICT v_reuse_assignment_id,v_reuse_event
  FROM sw_police.assign_unit_deployment_vehicle(
    v_second_deployment,v_asset_id,'primary_vehicle',v_actor,
    'bp11-vehicle-test-authority','Reuse returned Patrol vehicle on next deployment',
    'test:bp11:vehicle:reuse','BP11-VEHICLE-REUSE-ASSIGNMENT',v_tick
  );
  IF v_reuse_assignment_id=v_assignment_id
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.unit_deployment_resource
       WHERE deployment_resource_id=v_reuse_assignment_id
         AND deployment_id=v_second_deployment AND released_tick IS NULL
     ) THEN
    RAISE EXCEPTION 'BP11 released vehicle was not reusable by a subsequent deployment';
  END IF;
END
$bp11_vehicle$;
ROLLBACK;
SELECT 'BP11 exclusive deployment vehicle reservation and terminal release acceptance passed' AS result;

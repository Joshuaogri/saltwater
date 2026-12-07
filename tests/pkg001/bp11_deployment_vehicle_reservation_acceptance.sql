\set ON_ERROR_STOP on
BEGIN;
DO $bp11_vehicle$
DECLARE
  v_tick bigint;
  v_asset_id text;
  v_first_deployment uuid:=gen_random_uuid();
  v_second_deployment uuid:=gen_random_uuid();
  v_third_deployment uuid:=gen_random_uuid();
  v_source_event bigint;
  v_transition_event bigint;
  v_position_event bigint;
  v_transition_status text;
  v_last_position text;
  v_handover_id uuid;
  v_handover_replayed boolean;
  v_replacement_event bigint;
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
  v_creation_writer text;
  v_crew_membership_id uuid;
  v_crew_person_id integer;
  v_route_ack_id uuid;
  v_route_ack_replay_id uuid;
  v_route_ack_replayed boolean;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_creation_writer
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='sw_police'
    AND p.proname='create_authorised_unit_deployment'
  ORDER BY p.oid DESC
  LIMIT 1;
  IF v_creation_writer IS NULL
     OR position('FROM sw_runtime.state WHERE singleton=1 FOR UPDATE' IN v_creation_writer)=0
     OR position('unit already has an active deployment' IN v_creation_writer)=0
     OR position('unit already has an active deployment' IN v_creation_writer)
        > position('Crew must hold a live membership' IN v_creation_writer)
     OR position('FOR UPDATE' IN v_creation_writer)=0 THEN
    RAISE EXCEPTION 'BP11 concurrent dispatch allocation must serialize on the runtime row and recheck active unit commitment';
  END IF;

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

  -- Bind one real current NPC crew membership to the deployment before
  -- acknowledgement; the crew member, not the dispatcher, records receipt.
  SELECT m.membership_id,person.person_id
  INTO STRICT v_crew_membership_id,v_crew_person_id
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current ps USING(personnel_id)
  JOIN sw_police.personnel personnel USING(personnel_id)
  JOIN sw_people.person person ON person.person_id=personnel.person_id
  WHERE m.unit_id='SWPS-UNIT-PATROL'
    AND m.effective_from_tick<=v_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=v_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=v_tick)
    AND ps.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1 FROM sw_player.identity_binding b
      WHERE b.person_id=person.person_id
    )
  ORDER BY m.membership_id
  LIMIT 1;
  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  ) VALUES (
    v_first_deployment,v_crew_membership_id,v_tick,'incident_response',
    'test:bp11:route-update:crew'
  );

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

  -- Advance the disposable world clock: the replacement route must be
  -- assessed after the deployment began, not artificially at its start tick.
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  -- A destination correction appends a new feasible route assessment under the
  -- trusted NPC Director identity; the original route remains unchanged.
  v_route_evidence:=jsonb_build_object(
    'release_id','bp02-release:test-v1',
    'graph_version','bp02-graph:test-v1',
    'policy_ref','bp10-route-policy:test-v1',
    'policy_version',1,
    'mode','motor_vehicle',
    'origin_node_ref','bp02:node:unit-patrol',
    'destination_node_ref','bp02:node:incident-corrected',
    'route_edge_refs',jsonb_build_array('bp02:edge:test-corrected'),
    'route_leg_ticks',jsonb_build_array(4),
    'total_ticks',4,
    'world_tick',v_tick,
    'feasible',true
  );
  SELECT assessment_id,total_ticks,replayed
  INTO STRICT v_route_replay_id,v_route_total,v_route_replayed
  FROM sw_police.record_dispatch_route_assessment(
    v_first_deployment,v_incident_id,'SWPS-UNIT-PATROL',
    'npc-director:00000000-0000-0000-0000-000000000001',v_tick,
    v_route_evidence,'test:bp11:route:corrected-destination'
  );
  IF v_route_replayed OR v_route_total<>4
     OR (SELECT count(*) FROM sw_police.dispatch_route_assessment
         WHERE deployment_id=v_first_deployment)<>2
     OR (SELECT destination_node_ref FROM sw_police.dispatch_route_assessment
         WHERE assessment_id=v_route_assessment_id)<>'bp02:node:incident' THEN
    RAISE EXCEPTION 'BP11 corrected destination did not append a new route while preserving the original';
  END IF;

  -- The corrected route is a pending dispatch-board task update until a
  -- current member of the assigned NPC crew acknowledges receipt.
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.dispatch_route_update_queue
    WHERE assessment_id=v_route_replay_id
      AND deployment_id=v_first_deployment
      AND destination_node_ref='bp02:node:incident-corrected'
  ) THEN
    RAISE EXCEPTION 'BP11 corrected route was not exposed as a pending crew task update';
  END IF;
  v_blocked:=false;
  BEGIN
    PERFORM * FROM sw_police.acknowledge_dispatch_route_update(
      v_route_replay_id,'officer-person:999999',
      'test:bp11:route-update:not-assigned','BP11-ROUTE-UPDATE-ACK-INVALID',v_tick
    );
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 allowed a non-crew officer to acknowledge the corrected route';
  END IF;
  SELECT acknowledgement_id,replayed
  INTO STRICT v_route_ack_id,v_route_ack_replayed
  FROM sw_police.acknowledge_dispatch_route_update(
    v_route_replay_id,'officer-person:'||v_crew_person_id::text,
    'test:bp11:route-update:crew','BP11-ROUTE-UPDATE-ACK-VALID',v_tick
  );
  IF v_route_ack_replayed
     OR EXISTS (
       SELECT 1 FROM sw_police.dispatch_route_update_queue
       WHERE assessment_id=v_route_replay_id
     ) THEN
    RAISE EXCEPTION 'BP11 crew acknowledgement did not clear the pending route update';
  END IF;
  SELECT acknowledgement_id,replayed
  INTO STRICT v_route_ack_replay_id,v_route_ack_replayed
  FROM sw_police.acknowledge_dispatch_route_update(
    v_route_replay_id,'officer-person:'||v_crew_person_id::text,
    'test:bp11:route-update:crew','BP11-ROUTE-UPDATE-ACK-VALID',v_tick
  );
  IF v_route_ack_replay_id<>v_route_ack_id OR NOT v_route_ack_replayed THEN
    RAISE EXCEPTION 'BP11 route update acknowledgement exact replay failed';
  END IF;

  -- Demonstrate that dispatch sent and unit acknowledgement are separate
  -- durable lifecycle events; do not mutate the deployment status directly.
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_first_deployment,'authorised','issued','issued',v_actor,
    'Dispatch order sent to assigned unit','test:bp11:dispatch:issued',
    'BP11-VEHICLE-FIRST-ISSUED',v_tick
  );
  IF v_transition_status<>'issued' OR NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event
    WHERE deployment_id=v_first_deployment
      AND event_kind='issued' AND resulting_status='issued'
  ) THEN
    RAISE EXCEPTION 'BP11 dispatch sent event was not recorded separately';
  END IF;
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_first_deployment,'issued','acknowledged','acknowledged',
    'officer-person:'||v_crew_person_id::text,
    'Assigned unit acknowledged receipt','test:bp11:dispatch:acknowledged',
    'BP11-VEHICLE-FIRST-ACKNOWLEDGED',v_tick
  );
  IF v_transition_status<>'acknowledged' OR NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event
    WHERE deployment_id=v_first_deployment
      AND event_kind='acknowledged' AND resulting_status='acknowledged'
      AND actor_ref='officer-person:'||v_crew_person_id::text
  ) THEN
    RAISE EXCEPTION 'BP11 unit acknowledgement event was not recorded';
  END IF;

  v_source_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    v_tick,0,'BP11-VEHICLE-SECOND-SOURCE',v_actor,'bp08',
    'test:bp11:vehicle:second',NULL,v_second_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,objective,authority_ref,start_tick,
    status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_second_deployment,'SWPS-UNIT-PATROL','incident','SWI-TEST-BP11-ROUTE-001',
    'BP11 competing vehicle test','bp11-vehicle-test-authority',v_tick,
    'authorised',3,v_source_event,'BP11-VEHICLE-SECOND-DEPLOYMENT',
    'test:bp11:vehicle:second'
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_second_deployment,v_source_event,'authorised',NULL,'authorised',
    v_tick,v_actor,'bp11-vehicle-test-authority','Authorise replacement candidate',
    'test:bp11:vehicle:second-authorised'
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

  -- Progress through the canonical lifecycle writer to a departed unit,
  -- then record the actual last-known position. Cancellation must retain it.
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_first_deployment,'acknowledged','mobilising','mobilising',v_actor,
    'Assigned unit begins mobilisation','test:bp11:dispatch:mobilising',
    'BP11-VEHICLE-FIRST-MOBILISING',v_tick
  );
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_first_deployment,'mobilising','active','started',v_actor,
    'Assigned unit reports departure','test:bp11:dispatch:started',
    'BP11-VEHICLE-FIRST-STARTED',v_tick
  );
  IF v_transition_status<>'active' THEN
    RAISE EXCEPTION 'BP11 canonical departure lifecycle did not activate the unit';
  END IF;
  v_position_event:=sw_runtime.submit_event_work(
    'UNIT_STATUS_CHANGED','police','bp08:unit-status:fixture',1,1,
    v_tick,0,'BP11-FIRST-DEPARTED-LOCATION',v_actor,'bp08',
    'test:bp11:vehicle:first-last-position',NULL,NULL,'police_operational',5
  );
  INSERT INTO sw_police.unit_status_event(
    unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES (
    'SWPS-UNIT-PATROL','deployed',v_tick,v_position_event,v_actor,
    'Disposable fixture: unit departed and reported its last known position',
    'bp02:location:unit-last-known-before-cancel','test:bp11:vehicle:first-last-position'
  );
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_first_deployment,'active','cancelled','cancelled',v_actor,
    'Cancel after departure; preserve last known unit position',
    'test:bp11:vehicle:first-cancelled','BP11-FIRST-CANCEL-AFTER-DEPARTURE',v_tick
  );
  IF v_transition_status<>'cancelled'
     OR (SELECT status FROM sw_police.unit_deployment WHERE deployment_id=v_first_deployment)<>'cancelled' THEN
    RAISE EXCEPTION 'BP11 cancellation after departure did not reach cancelled state';
  END IF;
  SELECT location_ref INTO v_last_position
  FROM sw_police.unit_status_event
  WHERE unit_id='SWPS-UNIT-PATROL'
  ORDER BY effective_tick DESC,unit_status_event_id DESC LIMIT 1;
  IF v_last_position IS DISTINCT FROM 'bp02:location:unit-last-known-before-cancel' THEN
    RAISE EXCEPTION 'BP11 cancellation after departure replaced the last known unit position';
  END IF;
  IF (SELECT operational_status FROM sw_police.unit_current_status
      WHERE unit_id='SWPS-UNIT-PATROL')<>'committed' THEN
    RAISE EXCEPTION 'BP11 cancellation after departure did not retain the separate second deployment commitment';
  END IF;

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

  -- Reassignment after departure follows the same position-preservation rule.
  UPDATE sw_police.unit_deployment SET status='active'
  WHERE deployment_id=v_second_deployment;
  v_position_event:=sw_runtime.submit_event_work(
    'UNIT_STATUS_CHANGED','police','bp08:unit-status:fixture',1,1,
    v_tick,0,'BP11-SECOND-DEPARTED-LOCATION',v_actor,'bp08',
    'test:bp11:vehicle:second-last-position',NULL,NULL,'police_operational',5
  );
  INSERT INTO sw_police.unit_status_event(
    unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES (
    'SWPS-UNIT-PATROL','deployed',v_tick,v_position_event,v_actor,
    'Disposable fixture: second unit departure position',
    'bp02:location:unit-last-known-before-reassignment','test:bp11:vehicle:second-last-position'
  );
  SELECT status,event_id INTO STRICT v_transition_status,v_transition_event
  FROM sw_police.transition_unit_deployment(
    v_second_deployment,'active','reassigned','reassigned',v_actor,
    'Reassign after departure; preserve last known unit position',
    'test:bp11:vehicle:second-reassigned','BP11-SECOND-REASSIGN-AFTER-DEPARTURE',v_tick
  );
  SELECT location_ref INTO v_last_position
  FROM sw_police.unit_status_event
  WHERE unit_id='SWPS-UNIT-PATROL'
  ORDER BY effective_tick DESC,unit_status_event_id DESC LIMIT 1;
  IF v_transition_status<>'reassigned'
     OR v_last_position IS DISTINCT FROM 'bp02:location:unit-last-known-before-reassignment' THEN
    RAISE EXCEPTION 'BP11 reassignment after departure failed to preserve last known unit position';
  END IF;

  -- Register a distinct replacement unit for the same incident and require its
  -- acknowledgement before linking the old and new deployment histories.
  v_source_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    v_tick,0,'BP11-THIRD-DEPLOYMENT-AUTHORISED',v_actor,'bp08',
    'test:bp11:vehicle:third-authorised',NULL,v_third_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,objective,authority_ref,start_tick,
    status,priority,source_event_id,idempotency_key,source_ref
  ) VALUES (
    v_third_deployment,'SWPS-UNIT-TRAFFIC','incident','SWI-TEST-BP11-ROUTE-001',
    'Replacement traffic unit for same incident','bp11-vehicle-test-authority',v_tick,
    'acknowledged',3,v_source_event,'BP11-VEHICLE-THIRD-DEPLOYMENT',
    'test:bp11:vehicle:third'
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_third_deployment,v_source_event,'authorised',NULL,'authorised',
    v_tick,v_actor,'bp11-vehicle-test-authority','Authorise replacement traffic unit',
    'test:bp11:vehicle:third-authorised'
  );
  v_replacement_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_ISSUED','police','bp08:deployment:transition',1,1,
    v_tick,0,'BP11-THIRD-DEPLOYMENT-ISSUED',v_actor,'bp08',
    'test:bp11:vehicle:third-issued',NULL,v_third_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_third_deployment,v_replacement_event,'issued','authorised','issued',
    v_tick,v_actor,'bp11-vehicle-test-authority','Issue replacement assignment',
    'test:bp11:vehicle:third-issued'
  );
  v_replacement_event:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_ACKNOWLEDGED','police','bp08:deployment:transition',1,1,
    v_tick,0,'BP11-THIRD-DEPLOYMENT-ACKNOWLEDGED',v_actor,'bp08',
    'test:bp11:vehicle:third-acknowledged',NULL,v_third_deployment,'police_operational',5
  );
  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_third_deployment,v_replacement_event,'acknowledged','issued','acknowledged',
    v_tick,v_actor,'bp11-vehicle-test-authority','Replacement NPC crew acknowledges assignment',
    'test:bp11:vehicle:third-acknowledged'
  );

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police'
      AND p.proname='record_dispatch_reassignment_handover'
      AND p.prosecdef=true
  ) OR NOT has_function_privilege(
    'sw_game_command',
    'sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)',
    'EXECUTE'
  ) OR has_function_privilege(
    'sw_game_readonly',
    'sw_police.record_dispatch_reassignment_handover(uuid,uuid,text,text,text,text,bigint)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'BP11 reassignment handover writer must be controlled and command-only';
  END IF;

  SELECT handover_id,replayed INTO STRICT v_handover_id,v_handover_replayed
  FROM sw_police.record_dispatch_reassignment_handover(
    v_second_deployment,v_third_deployment,v_actor,
    'Replacement unit acknowledged the same incident after prior unit reassignment',
    'test:bp11:vehicle:handover','BP11-SECOND-TO-THIRD-HANDOVER',v_tick
  );
  IF v_handover_replayed OR NOT EXISTS (
    SELECT 1 FROM sw_police.dispatch_reassignment_handover
    WHERE handover_id=v_handover_id
      AND prior_deployment_id=v_second_deployment
      AND replacement_deployment_id=v_third_deployment
      AND incident_ref='SWI-TEST-BP11-ROUTE-001'
      AND prior_unit_id='SWPS-UNIT-PATROL'
      AND replacement_unit_id='SWPS-UNIT-TRAFFIC'
  ) THEN
    RAISE EXCEPTION 'BP11 old/new reassignment handover link was not recorded';
  END IF;
  SELECT handover_id,replayed INTO STRICT v_reuse_assignment_id,v_handover_replayed
  FROM sw_police.record_dispatch_reassignment_handover(
    v_second_deployment,v_third_deployment,v_actor,
    'Replacement unit acknowledged the same incident after prior unit reassignment',
    'test:bp11:vehicle:handover','BP11-SECOND-TO-THIRD-HANDOVER',v_tick
  );
  IF v_reuse_assignment_id<>v_handover_id OR NOT v_handover_replayed THEN
    RAISE EXCEPTION 'BP11 reassignment handover exact replay was not idempotent';
  END IF;
  v_blocked:=false;
  BEGIN
    UPDATE sw_police.dispatch_reassignment_handover
    SET reason='mutated' WHERE handover_id=v_handover_id;
  EXCEPTION WHEN OTHERS THEN
    v_blocked:=true;
  END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'BP11 reassignment handover history was mutable';
  END IF;
END
$bp11_vehicle$;
ROLLBACK;
SELECT 'BP11 exclusive deployment vehicle reservation and terminal release acceptance passed' AS result;

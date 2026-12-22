\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE IF NOT EXISTS sw_test.bp11_dispatch_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  incident_id integer,
  unit_id text,
  membership_ids uuid[],
  capability_code text,
  effective_tick bigint NOT NULL,
  fixture_status text NOT NULL CHECK(fixture_status IN ('ready','skipped_no_authoritative_unit'))
);

DO $fixture$
DECLARE
  v_tick bigint;
  v_incident_event bigint;
  v_status_event bigint;
  v_status_event_type smallint;
  v_bp07_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_retry_appointment sw_police.career_post_appointment%ROWTYPE;
  v_reappointment_post text;
  v_reappointment uuid;
  v_patrol_members integer:=0;
  v_resources_ready boolean:=false;
  v_active_coverage integer:=0;
  v_active_deployments integer:=0;
  v_current_status text;
  v_incident_id integer;
  v_unit_id text;
  v_capability_code text;
  v_membership_ids uuid[];
BEGIN
  UPDATE sw_runtime.state
  SET state=2,player_present=true,bootstrap_open=false
  WHERE singleton=1 AND state IN (0,1,2,4,5);
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  -- BP07's disposable lifecycle acceptance deliberately vacates the retry NPC
  -- and transfers the competing winner. Reuse that same already-created NPC
  -- and the now-vacant authorised post to restore a two-person Patrol crew for
  -- BP11's separate concurrency test; do not create another person or post.
  SELECT * INTO STRICT v_bp07_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT * INTO STRICT v_retry_appointment
  FROM sw_police.career_post_appointment
  WHERE idempotency_key='bp07-npc-post-concurrency-retry-0001'
    AND personnel_id=v_bp07_fixture.retry_personnel_id;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.career_current_post
    WHERE career_id=v_retry_appointment.career_id
  ) THEN
    SELECT ap.post_id INTO STRICT v_reappointment_post
    FROM sw_police.authorised_post ap
    WHERE ap.position_id='SWPS-POS-PATROL'
      AND ap.component_id='SWPS-UNIT-PATROL'
      AND ap.post_status='vacant'
      AND ap.authorised_tick<=v_tick
      AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick,NULL)='vacant'
    ORDER BY ap.post_id
    LIMIT 1;
    v_reappointment:=sw_police.appoint_npc_to_authorised_post(
      v_bp07_fixture.retry_personnel_id,v_reappointment_post,
      'substantive',v_tick,
      'test:bp11-dispatch-concurrency-recrew',
      'test:bp11-dispatch-concurrency-recrew-authority',
      'Restore existing disposable NPC to a vacant Patrol post for BP11 race acceptance',
      'BP11:DISPATCH-CONCURRENCY:RECREW',
      'bp11-dispatch-concurrency-recrew-0001'
    );
  END IF;

  SELECT count(*)::integer INTO v_patrol_members
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current ps USING(personnel_id)
  WHERE m.unit_id='SWPS-UNIT-PATROL'
    AND m.effective_from_tick<=v_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=v_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=v_tick)
    AND ps.service_state IN ('active','probationary')
    AND sw_police.authorised_post_component_owner_at(m.post_id,v_tick)='SWPS-UNIT-PATROL';
  SELECT resources_ready INTO v_resources_ready
  FROM sw_police.unit_resource_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  SELECT count(*)::integer INTO v_active_coverage
  FROM sw_police.patrol_coverage_plan p
  JOIN sw_police.unit_deployment d USING(deployment_id)
  WHERE d.unit_id='SWPS-UNIT-PATROL' AND p.plan_state='active'
    AND p.effective_from_tick<=v_tick
    AND (p.effective_to_tick IS NULL OR p.effective_to_tick>=v_tick);
  SELECT count(*)::integer INTO v_active_deployments
  FROM sw_police.unit_deployment
  WHERE unit_id='SWPS-UNIT-PATROL'
    AND status IN ('authorised','issued','acknowledged','mobilising','active','paused');
  SELECT operational_status INTO v_current_status
  FROM sw_police.unit_current_status WHERE unit_id='SWPS-UNIT-PATROL';
  RAISE NOTICE 'BP11 race fixture diagnostics: patrol_members=%, resources_ready=%, active_coverage=%, active_deployments=%, current_status=%, reappointment_created=%',
    v_patrol_members,v_resources_ready,v_active_coverage,v_active_deployments,
    v_current_status,(v_reappointment IS NOT NULL);

  SELECT p.unit_id,p.capability_codes[1],
         array_agg(m.membership_id ORDER BY m.membership_id)
  INTO v_unit_id,v_capability_code,v_membership_ids
  FROM sw_police.unit_profile p
  JOIN sw_police.unit_resource_readiness r USING(unit_id)
  JOIN sw_police.unit_readiness readiness USING(unit_id)
  JOIN sw_police.unit_membership m ON m.unit_id=p.unit_id
  JOIN sw_police.personnel_service_current ps USING(personnel_id)
  WHERE p.lifecycle_state='active' AND p.dispatchable
    AND r.resources_ready IS TRUE
    AND readiness.capability_qualification_readiness='verified'
    AND readiness.supervision_eligible IS TRUE
    AND p.capability_codes IS NOT NULL
    AND cardinality(p.capability_codes)>0
    AND EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p.unit_id
        AND req.capability_code=p.capability_codes[1]
        AND req.effective_from_tick<=v_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=v_tick)
    )
    AND m.effective_from_tick<=v_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=v_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=v_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,v_tick)=p.unit_id
    AND ps.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.unit_deployment_member dm
      JOIN sw_police.unit_deployment d USING(deployment_id)
      WHERE dm.membership_id=m.membership_id
        AND dm.released_tick IS NULL
        AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
    )
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.unit_deployment d
      WHERE d.unit_id=p.unit_id
        AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
    )
    AND NOT EXISTS (
      SELECT 1
      FROM sw_police.patrol_coverage_plan active_coverage
      JOIN sw_police.unit_deployment coverage_deployment
        ON coverage_deployment.deployment_id=active_coverage.deployment_id
      WHERE coverage_deployment.unit_id=p.unit_id
        AND active_coverage.plan_state='active'
        AND active_coverage.effective_from_tick<=v_tick
        AND (active_coverage.effective_to_tick IS NULL OR active_coverage.effective_to_tick>=v_tick)
    )
  GROUP BY p.unit_id,p.minimum_crew_size,p.capability_codes
  HAVING count(*)>=p.minimum_crew_size
  ORDER BY p.unit_id
  LIMIT 1;

  IF v_unit_id IS NULL OR v_capability_code IS NULL OR cardinality(v_membership_ids)=0 THEN
    INSERT INTO sw_test.bp11_dispatch_concurrency_fixture(
      fixture_id,incident_id,unit_id,membership_ids,capability_code,effective_tick,fixture_status
    ) VALUES (
      'BP11-DISPATCH-ALLOCATION-RACE',NULL,NULL,NULL,NULL,v_tick,'skipped_no_authoritative_unit'
    );
    RETURN;
  END IF;

  -- The base unit register intentionally starts unavailable. Give the selected,
  -- genuinely staffed and resource-ready canonical unit a test-only availability
  -- event in this disposable database; do not create synthetic personnel/assets.
  SELECT event_type_id INTO STRICT v_status_event_type
  FROM sw_core.event_type WHERE event_code='UNIT_STATUS_CHANGED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_ref,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_status_event_type,clock_timestamp(),v_tick,'unit',v_unit_id,
    'test:bp11:concurrency:unit-status',
    jsonb_build_object('status','available','location_ref',NULL),
    'test:bp11:concurrency:unit-status'
  ) RETURNING event_id INTO v_status_event;
  INSERT INTO sw_police.unit_status_event(
    unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES (
    v_unit_id,'available',v_tick,v_status_event,
    'npc-director:00000000-0000-0000-0000-000000000001',
    'Disposable BP11 two-session allocation race readiness',
    NULL,
    'test:bp11:concurrency:unit-status'
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_ref,
    source_ref,attributes,idempotency_key
  )
  SELECT event_type_id,clock_timestamp(),v_tick,'incident','SWI-TEST-BP11-CONCURRENCY-001',
    'test:bp11:concurrency:incident',
    jsonb_build_object('fixture','BP11 two-session dispatch allocation race'),
    'test:bp11:concurrency:incident'
  FROM sw_core.event_type WHERE event_code='INCIDENT_CREATED'
  RETURNING event_id INTO v_incident_event;

  INSERT INTO sw_incident.incident(
    incident_ref,status,source_type,source_record_id,caller_identity_state,
    original_report_text,category_code,priority,severity_code,priority_rationale,
    received_tick,created_tick,updated_tick,created_by_ref,created_event_id,
    last_event_id,idempotency_key
  ) VALUES (
    'SWI-TEST-BP11-CONCURRENCY-001','ASSESSED','system','test:bp11:concurrency:incident',
    'not_applicable','Disposable two-session allocation race fixture','traffic',2,'moderate',
    'Controlled concurrent allocation acceptance fixture',v_tick,v_tick,v_tick,
    'officer-person:1',v_incident_event,v_incident_event,'test:bp11:concurrency:incident'
  ) RETURNING incident_id INTO v_incident_id;

  INSERT INTO sw_incident.incident_location(
    incident_id,location_role,location_type,location_ref,raw_description,
    confidence,effective_tick,source_event_id,source_ref
  ) VALUES (
    v_incident_id,'primary','raw','bp02:location:bp11-concurrency-test',
    'Disposable BP11 concurrent allocation fixture','high',v_tick,
    v_incident_event,'test:bp11:concurrency:incident-location'
  );

  INSERT INTO sw_test.bp11_dispatch_concurrency_fixture(
    fixture_id,incident_id,unit_id,membership_ids,effective_tick,fixture_status
  ) VALUES (
    'BP11-DISPATCH-ALLOCATION-RACE',v_incident_id,v_unit_id,v_membership_ids,v_tick,'ready'
  );
END
$fixture$;

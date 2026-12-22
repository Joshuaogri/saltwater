\set ON_ERROR_STOP on
-- Runs after NPC rank transition, post-vacating, transfer and negative readiness.
-- Promotes no live person: the existing disposable retry NPC already holds the
-- next substantive rank (Sergeant) from the preceding rank-transition fixture.
DO $bp07_positive_patrol$
DECLARE
  v_fixture sw_test.bp07_npc_post_concurrency_fixture%ROWTYPE;
  v_tick bigint;
  v_person_id integer;
  v_career_id uuid;
  v_rank text;
  v_post_id text;
  v_appointment_id uuid;
  v_event_id bigint;
  v_patrol record;
  v_traffic record;
BEGIN
  SELECT * INTO STRICT v_fixture
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY';
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;

  -- Disposable Sergeant-supervisor fixture only: the command position's rank
  -- requirement is tested separately; no additional BP32 award is required
  -- for this synthetic post in this transaction-scoped acceptance.
  INSERT INTO sw_police.position_qualification_policy(
    position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
  ) VALUES(
    'SWPS-POS-UNITSUP','not_required',0,'BP07:DISPOSABLE-PATROL-SUPERVISOR',
    'BP07:TEST:PATROL-SUPERVISOR:QUALIFICATION-POLICY',
    'Synthetic Patrol supervision fixture; Sergeant rank and BP05 command authority remain independently enforced.'
  ) ON CONFLICT DO NOTHING;

  SELECT p.person_id,ce.career_id,cr.rank_code
    INTO STRICT v_person_id,v_career_id,v_rank
  FROM sw_police.personnel p
  JOIN sw_police.career_episode ce ON ce.personnel_id=p.personnel_id
    AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.career_current_rank cr ON cr.career_id=ce.career_id
  WHERE p.personnel_id=v_fixture.retry_personnel_id;

  IF v_rank<>'SERGEANT'
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.rank_definition
       WHERE rank_code=v_rank AND rank_group IN ('supervisory','management','executive')
     ) THEN
    RAISE EXCEPTION 'positive Patrol fixture requires the retry NPC to hold the established Sergeant rank; found %',v_rank;
  END IF;

  SELECT ap.post_id INTO STRICT v_post_id
  FROM sw_police.authorised_post ap
  WHERE ap.position_id='SWPS-POS-UNITSUP'
    AND ap.component_id='SWPS-UNIT-PATROL'
    AND ap.authorised_tick<=v_tick
    AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,v_tick,NULL)='vacant'
  ORDER BY ap.post_id
  LIMIT 1;

  v_appointment_id:=sw_police.appoint_npc_to_authorised_post(
    v_fixture.retry_personnel_id,v_post_id,'substantive',v_tick,
    'test:bp07-positive-patrol','test:bp07-positive-patrol-authority',
    'Disposable acceptance: establish one Sergeant supervisor in Patrol',
    'BP07:POSITIVE-PATROL:SUPERVISOR',
    'bp07-positive-patrol-supervisor-0001'
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    (SELECT event_type_id FROM sw_core.event_type WHERE event_code='UNIT_STATUS_CHANGED'),
    clock_timestamp(),v_tick,'unit',NULL,
    'BP07:POSITIVE-PATROL:AVAILABLE',
    jsonb_build_object('unit_id','SWPS-UNIT-PATROL','status','available',
      'fixture',true,'reason','Disposable positive readiness acceptance'),
    'bp07-positive-patrol-available-0001'
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.unit_status_event(
    unit_id,status,effective_tick,source_event_id,actor_ref,reason,location_ref,source_ref
  ) VALUES (
    'SWPS-UNIT-PATROL','available',v_tick,v_event_id,
    'test:bp07-positive-patrol','Disposable positive readiness acceptance',
    'SWPS-CENTRAL-PATROL-BASE','BP07:POSITIVE-PATROL:AVAILABLE'
  );

  SELECT * INTO STRICT v_patrol
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-PATROL';
  SELECT * INTO STRICT v_traffic
  FROM sw_police.unit_readiness WHERE unit_id='SWPS-UNIT-TRAFFIC';

  IF (SELECT count(*) FROM sw_police.unit_membership
      WHERE position_appointment_id=v_appointment_id
        AND personnel_id=v_fixture.retry_personnel_id
        AND unit_id='SWPS-UNIT-PATROL'
        AND effective_from_tick=v_tick
        AND actual_end_tick IS NULL)<>1 THEN
    RAISE EXCEPTION 'Sergeant appointment must create exactly one effective BP08 Patrol membership';
  END IF;

  IF v_patrol.active_members<>2
     OR v_patrol.supervisory_members<>1
     OR NOT v_patrol.staffing_eligible
     OR NOT v_patrol.supervision_eligible
     OR NOT v_patrol.resources_ready
     OR v_patrol.dispatch_eligible
     OR v_patrol.readiness_reason<>'capability_qualification_unknown'
     OR v_patrol.operational_status<>'available'
     OR v_patrol.readiness_tick<>v_tick THEN
    RAISE EXCEPTION 'Patrol must have positive staffing, Sergeant supervision, verified availability and ready resources while remaining non-dispatchable until approved capability qualifications exist; got members %, supervisors %, staffing %, supervision %, resources %, dispatch %, reason %',
      v_patrol.active_members,v_patrol.supervisory_members,v_patrol.staffing_eligible,
      v_patrol.supervision_eligible,v_patrol.resources_ready,v_patrol.dispatch_eligible,
      v_patrol.readiness_reason;
  END IF;

  IF v_traffic.active_members<>1
     OR v_traffic.supervisory_members<>0
     OR v_traffic.dispatch_eligible
     OR v_traffic.readiness_reason<>'unit_not_verified_available' THEN
    RAISE EXCEPTION 'Traffic must remain unavailable and non-dispatchable without a supervisor and availability event';
  END IF;

  IF has_function_privilege(
       'sw_game_readonly',
       'sw_police.appoint_npc_to_authorised_post(uuid,text,text,bigint,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege(
       'sw_game_command',
       'sw_police.appoint_npc_to_authorised_post(uuid,text,text,bigint,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'NPC post appointment writer privileges are incorrectly scoped';
  END IF;
END
$bp07_positive_patrol$;
SELECT 'BP07 Patrol staffing, Sergeant supervision, availability and resource readiness passed; dispatch correctly remains blocked pending approved qualification policy' AS result;

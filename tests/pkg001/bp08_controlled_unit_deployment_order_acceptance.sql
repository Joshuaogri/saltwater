-- Full BP08 disposable acceptance includes this integrated deployment-order contract.
\set ON_ERROR_STOP on
DO $bp08_deployment_orders$
DECLARE
 v_tick bigint;
 v_runtime_state smallint;
 v_player_present boolean;
 v_bootstrap_open boolean;
 v_create_definition text;
 v_transition_definition text;
BEGIN
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF to_regprocedure('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)') IS NULL
 OR to_regprocedure('sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP08 controlled non-incident deployment order writers missing';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns
   WHERE table_schema='sw_police' AND table_name='unit_deployment'
    AND column_name='bp08_request_fingerprint') THEN
  RAISE EXCEPTION 'BP08 deployment request fingerprint missing';
 END IF;
 IF (SELECT count(*) FROM sw_police.unit_deployment)<>0
 OR (SELECT count(*) FROM sw_police.unit_deployment_event)<>0
 OR (SELECT count(*) FROM sw_police.unit_deployment_member)<>0 THEN
  RAISE EXCEPTION 'empty opening fixture must not invent deployment orders or crews';
 END IF;

 -- UNIT-017: an unfilled command post must not imply a commander or authority.
 IF EXISTS(
   SELECT 1 FROM sw_police.unit_command_roles_at_tick(v_tick) r
   WHERE r.unit_id='SWPS-UNIT-PATROL'
     AND (r.substantive_holder_personnel_id IS NOT NULL
       OR r.acting_command_holder_personnel_id IS NOT NULL)
 ) THEN
  RAISE EXCEPTION 'empty opening Patrol fixture unexpectedly has a substantive or acting commander';
 END IF;
 SELECT pg_get_functiondef('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)'::regprocedure)
 INTO v_create_definition;
 IF position('bp08_command_authority_matches_unit' IN v_create_definition)=0
 OR position('unit_capability_qualification_requirement' IN v_create_definition)=0
 OR position('personnel_qualification_current' IN v_create_definition)=0
 OR position('authorised_post_component_owner_at' IN v_create_definition)=0
 OR position('unit_geographic_responsibility_at_tick' IN v_create_definition)=0
 OR position('unit_readiness' IN v_create_definition)=0
 OR position('resources_ready=true' IN v_create_definition)=0
 OR position('bp08_request_fingerprint' IN v_create_definition)=0 THEN
  RAISE EXCEPTION 'BP08 deployment proposal must enforce command authority, qualification, post ownership, beat coverage and idempotency';
 END IF;
 SELECT pg_get_functiondef('sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)'::regprocedure)
 INTO v_transition_definition;
 IF position('invalid BP08 deployment order state transition' IN v_transition_definition)=0
 OR position('unit_deployment_event' IN v_transition_definition)=0
 OR position('released_tick' IN v_transition_definition)=0
 OR position('BP11/BP12' IN v_transition_definition)=0 THEN
  RAISE EXCEPTION 'BP08 deployment transition must enforce legal states, append history, release crew and preserve BP11/BP12 ownership';
 END IF;

 -- UNIT-022/023: competing proposals and transitions serialize on the unit/order
 -- row and advisory idempotency key; stale concurrent transitions cannot both win.
 IF position('FOR UPDATE' IN v_create_definition)=0
 OR position('pg_advisory_xact_lock' IN v_create_definition)=0
 OR position('BP08:UNIT:' IN v_create_definition)=0
 OR position('unit already has an active deployment order' IN v_create_definition)=0
 OR position('FOR UPDATE' IN v_transition_definition)=0
 OR position('pg_advisory_xact_lock' IN v_transition_definition)=0
 OR position('BP08:DEPLOYMENT-TRANSITION:' IN v_transition_definition)=0
 OR position('deployment status conflict' IN v_transition_definition)=0 THEN
  RAISE EXCEPTION 'BP08 competing proposals and stale transitions must be serialised, deduplicated and conflict-checked';
 END IF;
 -- UNIT-028: beat orders retain immutable BP02 boundary snapshots and pause on
 -- boundary invalidation until a new version is recorded and command-reapproved.
 IF to_regclass('sw_police.unit_deployment_geography_event') IS NULL
 OR to_regprocedure('sw_police.handle_bp08_beat_deployment_geography_change()') IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_trigger
   WHERE tgname='bp08_beat_deployment_geography_change' AND NOT tgisinternal)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger
   WHERE tgname='unit_deployment_geography_event_immutable' AND NOT tgisinternal)
 OR position('beat deployment requires current BP02 boundary handover and command reapproval' IN v_transition_definition)=0 THEN
  RAISE EXCEPTION 'BP08 live beat geography changes must pause, preserve immutable versions and require command reapproval';
 END IF;
 IF has_function_privilege('sw_game_readonly',
  'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'read-only role must not execute BP08 deployment writers';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'command role must have only the controlled BP08 deployment writer entry points';
 END IF;
 BEGIN
  PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
   gen_random_uuid(),'proposed','active','officer-person:1','authority',
   'invalid transition test','bp08-test','bp08-test:invalid',v_tick
  );
  RAISE EXCEPTION 'nonexistent deployment order was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'deployment order not found' THEN RAISE; END IF;
 END;
 SELECT state,player_present,bootstrap_open
 INTO v_runtime_state,v_player_present,v_bootstrap_open
 FROM sw_runtime.state WHERE singleton=1;
 UPDATE sw_runtime.state SET state=3,player_present=false,bootstrap_open=false WHERE singleton=1;
 BEGIN
  PERFORM * FROM sw_police.propose_unit_deployment_order(
   gen_random_uuid(),'SWPS-UNIT-PATROL','beat','BP08-PAUSED-RUNTIME-TEST',
   NULL,'Paused runtime deployment test',3::smallint,
   ARRAY[gen_random_uuid()]::uuid[],ARRAY['patrol']::text[],
   'officer-person:999999','BP08-TEST-NO-COMMAND-AUTHORITY',
   v_tick,v_tick+60,'BP08:TEST:PAUSED-DEPLOYMENT',
   'BP08:TEST:PAUSED-DEPLOYMENT:'||v_tick::text
  );
  RAISE EXCEPTION 'deployment was accepted while simulation was not running';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'unit deployment requires running simulation and current effective tick' THEN RAISE; END IF;
 END;
 UPDATE sw_runtime.state
 SET state=v_runtime_state,player_present=v_player_present,bootstrap_open=v_bootstrap_open
 WHERE singleton=1;
 BEGIN
  PERFORM * FROM sw_police.propose_unit_deployment_order(
   gen_random_uuid(),'SWPS-UNIT-PATROL','beat','BP08-UNAUTHORISED-TEST',
   NULL,'Unauthorised deployment authority test',3::smallint,
   ARRAY[gen_random_uuid()]::uuid[],ARRAY['patrol']::text[],
   'officer-person:999999','BP08-TEST-NO-COMMAND-AUTHORITY',
   v_tick,v_tick+60,'BP08:TEST:UNAUTHORISED-DEPLOYMENT',
   'BP08:TEST:UNAUTHORISED-DEPLOYMENT:'||v_tick::text
  );
  RAISE EXCEPTION 'unauthorised unit deployment was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM<>'actor does not hold BP05 command authority for this unit' THEN RAISE; END IF;
 END;
 IF (SELECT count(*) FROM sw_police.unit_deployment)<>0
 OR (SELECT count(*) FROM sw_police.unit_deployment_event)<>0
 OR (SELECT count(*) FROM sw_police.unit_deployment_member)<>0 THEN
  RAISE EXCEPTION 'rejected unauthorised deployment left persistent order, event or crew records';
 END IF;
END
$bp08_deployment_orders$;
SELECT 'BP08 controlled deployment order acceptance passed' AS result;

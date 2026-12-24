\set ON_ERROR_STOP on

DO $bp08_deployment_writer_contract$
DECLARE
  v_tick bigint;
  v_create text;
  v_transition text;
  v_rejected boolean:=false;
BEGIN
  IF to_regprocedure('sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)') IS NULL
     OR to_regprocedure('sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 controlled deployment writers are missing';
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT pg_get_functiondef('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)'::regprocedure)
    INTO v_create;
  SELECT pg_get_functiondef('sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)'::regprocedure)
    INTO v_transition;

  IF position('bp08_command_authority_matches_unit' IN v_create)=0
     OR position('unit_capability_qualification_requirement' IN v_create)=0
     OR position('personnel_qualification_reference' IN v_create)=0
     OR position('unit_readiness' IN v_create)=0
     OR position('resources_ready=true' IN v_create)=0
     OR position('bp08_request_fingerprint' IN v_create)=0
     OR position('unit already has an active deployment order' IN v_create)=0 THEN
    RAISE EXCEPTION 'BP08 deployment proposal is missing authority, crew, qualification, readiness or idempotency controls';
  END IF;

  IF position('invalid BP08 deployment order state transition' IN v_transition)=0
     OR position('unit_deployment_event' IN v_transition)=0
     OR position('released_tick' IN v_transition)=0
     OR position('deployment status conflict' IN v_transition)=0
     OR position('recorded_event.event_id' IN v_transition)=0
     OR position('simulation_event AS inserted_event' IN v_transition)=0
     OR position('inserted_event.event_id' IN v_transition)=0 THEN
    RAISE EXCEPTION 'BP08 deployment lifecycle is missing state, history, crew-release or concurrency controls';
  END IF;

  IF NOT has_function_privilege('sw_game_command',
       'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_police.unit_deployment','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.unit_deployment','UPDATE') THEN
    RAISE EXCEPTION 'BP08 deployment command ACL is not restricted to controlled writers';
  END IF;

  IF (SELECT count(*) FROM sw_police.unit_deployment)<>0
     OR (SELECT count(*) FROM sw_police.unit_deployment_event)<>0
     OR (SELECT count(*) FROM sw_police.unit_deployment_member)<>0 THEN
    RAISE EXCEPTION 'deployment contract test must start with no fabricated deployment orders or crews';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.propose_unit_deployment_order(
      gen_random_uuid(),'SWPS-UNIT-PATROL','beat','BP08-UNSUPPORTED-BEAT',
      NULL,'Beat deployment is blocked until BP02 geographic responsibility is installed',
      3::smallint,ARRAY[gen_random_uuid()]::uuid[],ARRAY[]::text[],
      'officer-person:999999','BP08-TEST-NO-COMMAND-AUTHORITY',
      v_tick,v_tick+60,'BP08:TEST:UNSUPPORTED-BEAT','BP08:TEST:UNSUPPORTED-BEAT'
    );
    RAISE EXCEPTION 'BP08 accepted a beat deployment without the BP02 geographic owner interface';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'invalid BP08 non-incident deployment order%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM * FROM sw_police.transition_bp08_unit_deployment_order(
      gen_random_uuid(),'proposed','active','officer-person:999999',
      'BP08:TEST:NO-AUTHORITY','Nonexistent deployment test',
      'BP08:TEST:NONEXISTENT','BP08:TEST:NONEXISTENT',v_tick
    );
    RAISE EXCEPTION 'BP08 accepted a transition for a nonexistent deployment';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'deployment order not found' THEN RAISE; END IF;
  END;

  IF (SELECT count(*) FROM sw_police.unit_deployment)<>0
     OR (SELECT count(*) FROM sw_police.unit_deployment_event)<>0
     OR (SELECT count(*) FROM sw_police.unit_deployment_member)<>0 THEN
    RAISE EXCEPTION 'rejected deployment requests left persistent order, event or crew rows';
  END IF;
END
$bp08_deployment_writer_contract$;

SELECT 'BP08 controlled non-incident deployment writer contract acceptance passed' AS result;

\set ON_ERROR_STOP on
DO $bp08_unit_lifecycle$
DECLARE
 v_status_def text; v_lifecycle_def text;
BEGIN
 IF to_regclass('sw_police.unit_lifecycle_event') IS NULL
 OR to_regprocedure('sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP08 unit status or lifecycle control is missing';
 END IF;
 IF (SELECT count(*) FROM sw_police.unit_profile WHERE lifecycle_state='active')<>31
 OR (SELECT count(*) FROM sw_police.unit_profile WHERE lifecycle_state<>'active')<>0
 OR (SELECT count(*) FROM sw_police.unit_lifecycle_event)<>0 THEN
  RAISE EXCEPTION 'opening unit catalogue must remain 31 active units with no fabricated lifecycle changes';
 END IF;
 IF (SELECT count(*) FROM sw_police.unit_current_status WHERE operational_status='unavailable')<>31 THEN
  RAISE EXCEPTION 'opening units without verified availability must remain unavailable';
 END IF;
 SELECT pg_get_functiondef('sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint)'::regprocedure)
 INTO v_status_def;
 IF position('bp08_command_authority_matches_unit' IN v_status_def)=0
 OR position('unit_status_event' IN v_status_def)=0
 OR position('UNIT_STATUS_CHANGED' IN v_status_def)=0 THEN
  RAISE EXCEPTION 'unit status writer must use current BP05 command authority and append-only status history';
 END IF;
 SELECT pg_get_functiondef('sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)'::regprocedure)
 INTO v_lifecycle_def;
 IF position('unit cannot suspend while unresolved deployments remain' IN v_lifecycle_def)=0
 OR position('p_new_state=''suspended''' IN v_lifecycle_def)=0
 OR position('unit_deployment' IN v_lifecycle_def)=0
 OR position('unit_temporary_attachment' IN v_lifecycle_def)=0
 OR position('unit_geographic_responsibility' IN v_lifecycle_def)=0
 OR position('authorised_post_occupancy_at_tick' IN v_lifecycle_def)=0
 OR position('duty_roster_plan' IN v_lifecycle_def)=0 THEN
  RAISE EXCEPTION 'unit dissolution must be blocked by active deployments, attachments, coverage, filled posts and authorised rosters';
 END IF;
 IF to_regprocedure('sw_police.bp08_parent_command_authority_matches_unit(text,text,text,bigint)') IS NULL
 OR position('bp08_parent_command_authority_matches_unit' IN v_lifecycle_def)=0 THEN
  RAISE EXCEPTION 'final unit dissolution must permit the parent division commander after all unit dependencies are cleared';
 END IF;
 IF has_function_privilege('sw_game_readonly',
  'sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'read-only role must not execute unit status or lifecycle writers';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.set_unit_operational_status(text,text,text,text,text,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.change_unit_lifecycle_state(text,text,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'command role must execute the controlled unit status and lifecycle functions';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='unit_lifecycle_event_immutable' AND NOT tgisinternal) THEN
  RAISE EXCEPTION 'unit lifecycle history must be append-only';
 END IF;
END
$bp08_unit_lifecycle$;
SELECT 'BP08 unit status and dissolution controls acceptance passed' AS result;

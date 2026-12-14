\set ON_ERROR_STOP on
-- BP10 base handover and BP12 timeline are supplied by migrations 0096/0097; do not reapply proposal duplicates 0143/0144.
BEGIN;
DO $bp10_patrol$
DECLARE
 v_def text;
 v_index text;
BEGIN
 IF to_regclass('sw_police.field_activity_handover') IS NULL
 OR to_regclass('sw_police.field_activity_handover_offer') IS NULL
 OR to_regclass('sw_police.field_activity_handover_offer_event') IS NULL THEN
  RAISE EXCEPTION 'BP10 canonical and offered handover ledgers must coexist without collision';
 END IF;
 IF to_regclass('sw_police.field_activity_handover_offer_offer_event') IS NOT NULL THEN
  RAISE EXCEPTION 'BP10 handover offer event table name is malformed';
 END IF;
 IF to_regprocedure('sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.offer_field_activity_handover(uuid,uuid,uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.pause_field_activity(uuid,uuid,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.resume_field_activity(uuid,text,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP10 terminal, handover or pause/resume command is missing';
 END IF;
 SELECT pg_get_functiondef(
  'sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)'::regprocedure
 ) INTO v_def;
 IF position('ho.handover_id=p_handover_id' IN v_def)=0
    OR position('UPDATE sw_police.field_activity_handover_offer AS ho' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 handover resolver must qualify its output identifiers';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
    'sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
    'sw_police.offer_field_activity_handover(uuid,uuid,uuid,text,text,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
    'sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
    'sw_police.terminate_field_activity(uuid,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'BP10 command writer grants are incorrect';
 END IF;
 SELECT pg_get_indexdef(indexrelid) INTO v_index
 FROM pg_index WHERE indexrelid='sw_police.field_activity_one_open_per_deployment'::regclass;
 IF v_index NOT LIKE '%paused%' THEN
  RAISE EXCEPTION 'paused activity is not protected by one-open-activity-per-deployment index';
 END IF;
 SELECT pg_get_functiondef('sw_police.current_field_activities(integer)'::regprocedure) INTO v_def;
 IF position('paused' IN v_def)=0 OR position('paused_tick' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 current activity projection does not expose paused status and tick';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM pg_constraint
  WHERE conrelid='sw_police.field_activity'::regclass
    AND contype='c' AND pg_get_constraintdef(oid) LIKE '%paused%'
 ) THEN
  RAISE EXCEPTION 'BP10 field activity status constraint omits paused';
 END IF;
 IF to_regclass('sw_police.patrol_beat') IS NULL
 OR to_regclass('sw_police.patrol_coverage_plan') IS NULL
 OR to_regclass('sw_police.patrol_coverage_plan_beat') IS NULL
 OR to_regclass('sw_police.patrol_coverage_plan_event') IS NULL THEN
  RAISE EXCEPTION 'BP10 beat/coverage planning schema is incomplete';
 END IF;
 SELECT pg_get_functiondef(
  'sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)'::regprocedure
 ) INTO v_def;
 IF position('cp.plan_id=p_plan_id' IN v_def)=0
    OR position('cp.plan_state=''active''' IN v_def)=0
    OR position('UPDATE sw_police.patrol_coverage_plan AS cp' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 coverage activation must qualify plan identifiers and state against its output contract';
 END IF;
 IF to_regprocedure('sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text)') IS NULL
 OR to_regprocedure('sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint)') IS NULL
 OR to_regprocedure('sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.supersede_patrol_coverage_plan(uuid,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'BP10 beat/coverage command surface is incomplete';
 END IF;
 IF to_regprocedure('sw_police.current_patrol_beats(integer)') IS NULL
 OR to_regprocedure('sw_police.current_patrol_coverage_plans(uuid,integer)') IS NULL
 OR to_regprocedure('sw_police.patrol_coverage_plan_targets(uuid)') IS NULL THEN
  RAISE EXCEPTION 'BP10 beat/coverage read model is incomplete';
 END IF;
 SELECT pg_get_functiondef(
  'sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint)'::regprocedure
 ) INTO v_def;
 IF position('cp.plan_id=p_plan_id' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 coverage cancellation must qualify its plan identifier';
 END IF;
 SELECT pg_get_functiondef(
  'sw_police.supersede_patrol_coverage_plan(uuid,text,text,text,text,bigint)'::regprocedure
 ) INTO v_def;
 IF position('cp.plan_id=p_plan_id' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 coverage supersession must qualify its plan identifier';
 END IF;
 SELECT pg_get_functiondef(
  'sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)'::regprocedure
 ) INTO v_def;
 IF position('b.beat_id=p_beat_id' IN v_def)=0
    OR position('UPDATE sw_police.patrol_beat AS b' IN v_def)=0 THEN
  RAISE EXCEPTION 'BP10 beat retirement must qualify its beat identifier and update target';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM pg_trigger
  WHERE tgname='patrol_coverage_plan_version_guard' AND NOT tgisinternal
 ) THEN
  RAISE EXCEPTION 'BP10 monotonic coverage-plan version guard is missing';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM information_schema.columns
  WHERE table_schema='sw_police' AND table_name='patrol_coverage_plan'
    AND column_name='request_fingerprint' AND is_nullable='NO'
 ) THEN
  RAISE EXCEPTION 'BP10 coverage plan idempotency fingerprint is missing';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM pg_trigger
  WHERE tgname='field_activity_mobile_patrol_vehicle_start' AND NOT tgisinternal
 ) OR NOT EXISTS(
  SELECT 1 FROM pg_trigger
  WHERE tgname='field_activity_mobile_patrol_vehicle_arrival' AND NOT tgisinternal
 ) THEN
  RAISE EXCEPTION 'BP10 mobile-patrol BP09 readiness gates are missing';
 END IF;
 IF to_regclass('sw_police.field_activity_contact') IS NULL
 OR to_regclass('sw_police.field_activity_contact_event') IS NULL
 OR to_regclass('sw_police.field_activity_traffic_event') IS NULL
 OR to_regclass('sw_police.field_activity_traffic_event_history') IS NULL
 OR to_regclass('sw_police.patrol_checkpoint_event') IS NULL
 OR to_regclass('sw_police.field_activity_assistance_request') IS NULL THEN
  RAISE EXCEPTION 'BP10 contact, traffic or checkpoint tables are missing';
 END IF;
 IF to_regprocedure('sw_police.start_field_activity_contact(uuid,uuid,text,text,text,text,text,text,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.end_field_activity_contact(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.start_field_activity_traffic_event(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.end_field_activity_traffic_event(uuid,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.record_patrol_checkpoint(uuid,uuid,uuid,uuid,text,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.request_field_activity_assistance(uuid,uuid,text,text,text,text,text,text,text,bigint)') IS NULL
 OR to_regprocedure('sw_police.field_activity_assistance_history(uuid,integer)') IS NULL
 OR to_regprocedure('sw_police.field_activity_contact_history(uuid,integer)') IS NULL
 OR to_regprocedure('sw_police.field_activity_traffic_history(uuid,integer)') IS NULL
 OR to_regprocedure('sw_police.patrol_checkpoint_history(uuid,integer)') IS NULL THEN
  RAISE EXCEPTION 'BP10 contact, traffic or checkpoint command is missing';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.start_field_activity_contact(uuid,uuid,text,text,text,text,text,text,text,text,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.start_field_activity_traffic_event(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.record_patrol_checkpoint(uuid,uuid,uuid,uuid,text,text,text,text,text,text,bigint)','EXECUTE')
 OR has_table_privilege('sw_game_readonly','sw_police.field_activity_contact','SELECT')
 OR has_table_privilege('sw_game_readonly','sw_police.field_activity_traffic_event','SELECT')
 OR has_table_privilege('sw_game_readonly','sw_police.field_activity_assistance_request','SELECT')
 OR NOT has_function_privilege('sw_game_command',
  'sw_police.request_field_activity_assistance(uuid,uuid,text,text,text,text,text,text,text,bigint)','EXECUTE') THEN
  RAISE EXCEPTION 'BP10 contact/traffic/checkpoint grants are incorrect';
 END IF;
 IF NOT has_function_privilege('sw_game_readonly',
    'sw_police.field_activity_assistance_history(uuid,integer)','EXECUTE')
 OR NOT has_function_privilege('sw_game_readonly',
    'sw_police.field_activity_contact_history(uuid,integer)','EXECUTE')
 OR NOT has_function_privilege('sw_game_readonly',
    'sw_police.field_activity_traffic_history(uuid,integer)','EXECUTE')
 OR NOT has_function_privilege('sw_game_readonly',
    'sw_police.patrol_checkpoint_history(uuid,integer)','EXECUTE') THEN
  RAISE EXCEPTION 'BP10 operations history reader grants are missing';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='field_activity_contact_event_immutable' AND NOT tgisinternal)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='patrol_checkpoint_event_immutable' AND NOT tgisinternal)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='field_activity_open_contact_terminal_guard' AND NOT tgisinternal)
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='field_activity_assistance_immutable' AND NOT tgisinternal) THEN
  RAISE EXCEPTION 'BP10 append-only contact/checkpoint history guards are missing';
 END IF;
 IF (SELECT count(*) FROM sw_police.field_activity_contact)<>0
 OR (SELECT count(*) FROM sw_police.field_activity_traffic_event)<>0
 OR (SELECT count(*) FROM sw_police.patrol_checkpoint_event)<>0
 OR (SELECT count(*) FROM sw_police.field_activity_assistance_request)<>0 THEN
  RAISE EXCEPTION 'BP10 acceptance must not seed fictional contact/traffic/checkpoint records';
 END IF;
 IF (SELECT count(*) FROM sw_police.patrol_beat)<>0
 OR (SELECT count(*) FROM sw_police.patrol_coverage_plan)<>0
 OR (SELECT count(*) FROM sw_police.field_activity_handover_offer)<>0 THEN
  RAISE EXCEPTION 'BP10 schema acceptance must not seed fictional operational records';
 END IF;
END
$bp10_patrol$;
ROLLBACK;
SELECT 'BP10 patrol lifecycle consolidated schema acceptance passed' AS result;

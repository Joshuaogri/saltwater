\set ON_ERROR_STOP on
BEGIN;
DO $bp10_handoff_outbox$
DECLARE writer_def text;
BEGIN
  IF to_regclass('sw_police.field_activity_external_handoff') IS NULL
     OR to_regprocedure('sw_police.request_field_activity_external_handoff(uuid,uuid,text,text,jsonb,text,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.field_activity_external_handoff_history(uuid,integer)') IS NULL
     OR to_regprocedure('sw_police.field_activity_external_handoff_queue(text,integer)') IS NULL THEN
    RAISE EXCEPTION 'BP10 cross-division handoff outbox or bounded readers are missing';
  END IF;
  writer_def:=pg_get_functiondef(
    'sw_police.request_field_activity_external_handoff(uuid,uuid,text,text,jsonb,text,text,text,text,text,bigint)'::regprocedure
  );
  IF position('v_expected_kind' IN writer_def)=0
     OR position('BP22' IN writer_def)=0
     OR position('BP23' IN writer_def)=0
     OR position('BP25' IN writer_def)=0
     OR position('BP26' IN writer_def)=0
     OR position('field_activity_observation' IN writer_def)=0
     OR position('start_source_ref' IN writer_def)=0
     OR position('end_source_ref' IN writer_def)=0
     OR position('field_activity_traffic_event' IN writer_def)=0
     OR position('field_activity_assistance_request' IN writer_def)=0
     OR position('v_activity.actor_ref<>p_actor_ref' IN writer_def)=0
     OR position('authority_ref<>p_authority_ref' IN writer_def)=0
     OR position('idempotency_key=p_idempotency_key' IN writer_def)=0
     OR position('FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED' IN writer_def)=0
     OR position('INSERT INTO sw_police.field_activity_external_handoff' IN writer_def)=0
     OR position('INSERT INTO sw_case.' IN writer_def)>0
     OR position('INSERT INTO sw_evidence.' IN writer_def)>0 THEN
    RAISE EXCEPTION 'BP10 handoff writer lacks owner typing, source-bounded evidence, idempotency or foreign-domain boundary';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_trigger
    WHERE tgname='field_activity_external_handoff_immutable' AND NOT tgisinternal)
     OR has_table_privilege('sw_game_command','sw_police.field_activity_external_handoff','INSERT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_external_handoff','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.request_field_activity_external_handoff(uuid,uuid,text,text,jsonb,text,text,text,text,text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.field_activity_external_handoff_queue(text,integer)','EXECUTE')
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.field_activity_external_handoff_history(uuid,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'BP10 handoff outbox immutability or controlled function grants are incorrect';
  END IF;
END
$bp10_handoff_outbox$;
ROLLBACK;
SELECT 'BP10 cross-division handoff outbox acceptance passed' AS result;

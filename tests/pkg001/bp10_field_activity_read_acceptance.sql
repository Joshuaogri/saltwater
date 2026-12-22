\set ON_ERROR_STOP on
BEGIN;
DO $bp10$
DECLARE v_count integer;
BEGIN
  IF to_regprocedure('sw_police.field_activity_observation_history(uuid,integer)') IS NULL
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.field_activity_observation_history(uuid,integer)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.field_activity_observation_history(uuid,integer)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.field_activity_observation_history(uuid,integer)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 observation history read grants are incorrect';
  END IF;
  IF to_regprocedure('sw_police.current_field_activities(integer)') IS NULL THEN
    RAISE EXCEPTION 'BP10 current field-activity read function is missing';
  END IF;
  IF to_regprocedure('sw_police.field_activity_review(uuid)') IS NULL
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.field_activity_review(uuid)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.field_activity_review(uuid)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.field_activity_review(uuid)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 single-activity review projection grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_readonly','sw_police.field_activity','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_event','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_event','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_attendance','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_attendance','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_attendance_event','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_attendance_event','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_movement_event','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_movement_event','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_police.field_activity_observation','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_observation','SELECT') THEN
    RAISE EXCEPTION 'BP10 field-activity and attendance tables must remain inaccessible to game roles';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_police.record_field_activity_attendance(uuid,uuid,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_field_activity_attendance(uuid,uuid,text,text,text,text,text,bigint)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.record_field_activity_attendance(uuid,uuid,text,text,text,text,text,bigint)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 attendance writer grants are incorrect';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_police.record_field_activity_observation(uuid,uuid,text,text,text,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_field_activity_observation(uuid,uuid,text,text,text,text,text,text,text,text,bigint)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.record_field_activity_observation(uuid,uuid,text,text,text,text,text,text,text,text,bigint)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 observation writer grants are incorrect';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
       'sw_police.record_field_activity_movement(uuid,text,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_field_activity_movement(uuid,text,text,text,text,text,text,bigint)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.record_field_activity_movement(uuid,text,text,text,text,text,text,bigint)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 movement writer grants are incorrect';
  END IF;
  IF NOT has_function_privilege('sw_game_readonly',
       'sw_police.current_field_activities(integer)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.current_field_activities(integer)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.current_field_activities(integer)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 current field-activity reader grants are incorrect';
  END IF;
  IF to_regprocedure('sw_police.current_field_activity_movements(uuid,integer)') IS NULL
     OR NOT has_function_privilege('sw_game_readonly',
       'sw_police.current_field_activity_movements(uuid,integer)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.current_field_activity_movements(uuid,integer)','EXECUTE')
     OR EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) a
                WHERE p.oid='sw_police.current_field_activity_movements(uuid,integer)'::regprocedure
                  AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
    RAISE EXCEPTION 'BP10 movement history read grants are incorrect';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid='sw_police.current_field_activities(integer)'::regprocedure
      AND 'paused_tick'=ANY(p.proargnames)
  ) THEN
    RAISE EXCEPTION 'BP10 current activity read model omits the actual pause tick';
  END IF;
  SELECT count(*) INTO v_count FROM sw_police.current_field_activities(25);
  IF v_count<0 THEN RAISE EXCEPTION 'BP10 read model returned invalid count'; END IF;
END
$bp10$;
ROLLBACK;

\set ON_ERROR_STOP on
BEGIN;
DO $bp10_test$
DECLARE
  v_def text;
BEGIN
  IF to_regclass('sw_police.field_activity_handover') IS NULL THEN
    RAISE EXCEPTION 'BP10 handover ledger was not created';
  END IF;
  IF to_regprocedure('sw_police.accept_field_activity_handover(uuid,uuid,text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP10 handover acceptance writer was not created';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.accept_field_activity_handover(uuid,uuid,text,text,text,text,text,bigint)'::regprocedure
  ) INTO v_def;
  IF position('fa.field_activity_id=p_field_activity_id' IN v_def)=0
     OR position('UPDATE sw_police.field_activity AS fa' IN v_def)=0
     OR position('v_activity.status<>''on_scene''' IN v_def)=0
     OR position('v_from.status<>''active''' IN v_def)=0
     OR position('v_to.status<>''active''' IN v_def)=0
     OR position('v_from.deployment_id=v_to.deployment_id' IN v_def)=0
     OR position('v_from.unit_id=v_to.unit_id' IN v_def)=0
     OR position('v_from.task_ref IS DISTINCT FROM v_to.task_ref' IN v_def)=0
     OR position('v_from.deployment_type<>v_to.deployment_type' IN v_def)=0
     OR position('v_releasing_member' IN v_def)=0
     OR position('v_accepting_member' IN v_def)=0
     OR position('v_existing' IN v_def)=0
     OR position('idempotency_key=p_idempotency_key' IN v_def)=0
     OR position('status=''handed_over''' IN v_def)=0
     OR position('FIELD_ACTIVITY_HANDED_OVER' IN v_def)=0
     OR position('INSERT INTO sw_police.field_activity_handover' IN v_def)=0
     OR position('UPDATE sw_police.field_activity' IN v_def)=0
     OR position('INSERT INTO sw_police.field_activity_event' IN v_def)=0
     OR position('UPDATE sw_police.unit_deployment' IN v_def)>0
     OR position('UPDATE sw_police.unit_deployment_member' IN v_def)>0
     OR position('UPDATE sw_police.unit_membership' IN v_def)>0
     OR position('UPDATE sw_police.roster_assignment' IN v_def)>0
     OR position('UPDATE sw_police.field_activity_attendance' IN v_def)>0 THEN
    RAISE EXCEPTION 'BP10 handover writer is missing a required transfer/idempotency gate or mutates an unrelated authoritative deployment, roster, membership or attendance record';
  END IF;
  IF to_regprocedure('sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP10 two-sided handover resolver was not created';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)'::regprocedure
  ) INTO v_def;
  IF position('ho.handover_id=p_handover_id' IN v_def)=0
     OR position('UPDATE sw_police.field_activity_handover_offer AS ho' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP10 handover resolver must qualify its output identifiers';
  END IF;
  IF EXISTS (
       SELECT 1
       FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_police.accept_field_activity_handover(uuid,uuid,text,text,text,text,text,bigint)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     )
     OR has_function_privilege('sw_game_readonly',
      'sw_police.accept_field_activity_handover(uuid,uuid,text,text,text,text,text,bigint)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
      'sw_police.accept_field_activity_handover(uuid,uuid,text,text,text,text,text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP10 handover writer grants are incorrect';
  END IF;
  IF NOT has_table_privilege('sw_game_readonly','sw_police.field_activity_handover','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.field_activity_handover','INSERT') THEN
    RAISE EXCEPTION 'BP10 handover ledger access is incorrect';
  END IF;
END
$bp10_test$;
ROLLBACK;

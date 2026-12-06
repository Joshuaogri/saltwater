\set ON_ERROR_STOP on
BEGIN;
DO $bp10_director_handover$
DECLARE v_def text;
BEGIN
 IF to_regprocedure('sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)') IS NULL THEN
   RAISE EXCEPTION 'Single-call BP10 Director handover writer missing';
 END IF;
 v_def:=pg_get_functiondef('sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)'::regprocedure);
 IF position('unit_deployment_member' IN v_def)=0
 OR position('personnel_service_current' IN v_def)=0
 OR position('ORDER BY p.person_id LIMIT 1' IN v_def)=0
 OR position('fa.field_activity_id=p_field_activity_id' IN v_def)=0
 OR position('offer_field_activity_handover' IN v_def)=0
 OR position('resolve_field_activity_handover' IN v_def)=0
 OR position('v_existing' IN v_def)=0
 OR position('idempotency_key=p_idempotency_key' IN v_def)=0
 OR position('v_releasing_actor_ref' IN v_def)=0
 OR position('v_accepting_actor_ref' IN v_def)=0 THEN
   RAISE EXCEPTION 'Director writer does not automatically select active NPC crew on both deployments';
 END IF;
 IF pg_get_function_result('sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)'::regprocedure)
    <> 'TABLE(handover_id uuid, field_activity_id uuid, status text, event_id bigint)' THEN
   RAISE EXCEPTION 'BP10 Director handover result contract is incorrect';
 END IF;
 IF NOT has_function_privilege('sw_game_command',
 'sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)','EXECUTE')
 OR EXISTS (
   SELECT 1
   FROM pg_proc p
   CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
   WHERE p.oid='sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)'::regprocedure
     AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
 )
 OR has_function_privilege('sw_game_readonly',
 'sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)','EXECUTE') THEN
   RAISE EXCEPTION 'BP10 Director handover grants are incorrect';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.field_activity_handover) THEN
   RAISE EXCEPTION 'Acceptance test must not seed fictional handovers';
 END IF;
END
$bp10_director_handover$;
ROLLBACK;
SELECT 'BP10 Director handover acceptance passed' AS result;

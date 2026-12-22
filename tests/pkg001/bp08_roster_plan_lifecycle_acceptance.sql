\set ON_ERROR_STOP on
DO $bp08_roster_plan_lifecycle$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)') IS NULL
     OR to_regclass('sw_police.duty_roster_plan_event') IS NULL THEN
    RAISE EXCEPTION 'BP08 roster plan lifecycle objects missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)'::regprocedure
  ) INTO v_def;
  IF position('roster_slot_eligibility_at_tick' IN v_def)=0
     OR position('work_rest_policy_version' IN v_def)=0
     OR position('unit_command_roles_at_tick' IN v_def)=0
     OR position('every roster coverage slot must be fully staffed' IN v_def)=0
     OR position('player-bound or non-NPC identities' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 roster plan lifecycle missing required gates';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) privilege
       WHERE p.oid='sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)'::regprocedure
         AND privilege.grantee=0 AND privilege.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 roster plan lifecycle grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.duty_roster_plan','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_plan_event','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_plan_event','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_plan_event','DELETE') THEN
    RAISE EXCEPTION 'game command role has direct roster plan lifecycle mutation privileges';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.duty_roster_plan
    WHERE (lifecycle_state IN ('authorised','published') AND
       (work_rest_policy_ref IS NULL OR work_rest_policy_version IS NULL OR approval_ref IS NULL))
       OR (lifecycle_state='authorised' AND authorised_tick IS NULL)
       OR (lifecycle_state='published' AND published_tick IS NULL)
  ) THEN
    RAISE EXCEPTION 'BP08 roster plan lifecycle metadata is inconsistent';
  END IF;
END
$bp08_roster_plan_lifecycle$;
SELECT 'BP08 roster plan lifecycle acceptance passed' AS result;

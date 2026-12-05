\set ON_ERROR_STOP on
DO $bp08_controlled_roster_assignment$
DECLARE v_def text;
BEGIN
  IF to_regclass('sw_police.duty_roster_assignment') IS NULL THEN
    RAISE EXCEPTION 'BP08 individual roster assignment ledger missing';
  END IF;
  IF to_regprocedure('sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP08 controlled NPC roster assignment writer missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)'::regprocedure
  ) INTO v_def;
  IF position('roster_slot_eligibility_at_tick' IN v_def)=0
     OR position('unit_command_roles_at_tick' IN v_def)=0
     OR position('player-bound or non-NPC identities' IN v_def)=0
     OR position('overlapping assigned duty interval' IN v_def)=0
     OR position('already fully assigned' IN v_def)=0
     OR position('POLICE_ROSTER_NPC_ASSIGNED' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 roster assignment writer is missing mandatory gates';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE')
     OR EXISTS (
       SELECT 1
       FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(
         coalesce(p.proacl,acldefault('f',p.proowner))
       ) privilege
       WHERE p.oid='sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)'::regprocedure
         AND privilege.grantee=0
         AND privilege.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 roster assignment writer grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.duty_roster_assignment','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_assignment','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_assignment','DELETE') THEN
    RAISE EXCEPTION 'game command role has direct roster assignment table mutation privileges';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.duty_roster_assignment) THEN
    RAISE EXCEPTION 'BP08 opening acceptance fixture must not fabricate roster assignments';
  END IF;
END
$bp08_controlled_roster_assignment$;
SELECT 'BP08 controlled NPC roster assignment acceptance passed' AS result;

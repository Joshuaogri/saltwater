\\set ON_ERROR_STOP on
DO $bp08_assignment_lifecycle$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP08 controlled assignment release/cancellation writer missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)'::regprocedure
  ) INTO v_def;
  IF position('unit_command_roles_at_tick' IN v_def)=0
     OR position('player-bound or non-NPC identities' IN v_def)=0
     OR position('future assignment cancellation is only permitted before the shift starts' IN v_def)=0
     OR position('POLICE_ROSTER_NPC_ASSIGNMENT_RELEASED' IN v_def)=0
     OR position('POLICE_ROSTER_NPC_ASSIGNMENT_CANCELLED' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 assignment lifecycle writer is missing required controls';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)','EXECUTE')
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) privilege
       WHERE p.oid='sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)'::regprocedure
         AND privilege.grantee=0 AND privilege.privilege_type='EXECUTE'
     ) THEN
    RAISE EXCEPTION 'BP08 assignment lifecycle writer grants are incorrect';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.duty_roster_assignment','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.duty_roster_assignment','DELETE') THEN
    RAISE EXCEPTION 'game command role has direct assignment lifecycle mutation privileges';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.duty_roster_assignment
    WHERE assignment_state NOT IN ('assigned','released','cancelled')
       OR (assignment_state='assigned' AND (closed_tick IS NOT NULL OR closure_event_id IS NOT NULL))
       OR (assignment_state IN ('released','cancelled') AND
           (closed_tick IS NULL OR closed_by_personnel_id IS NULL OR closure_event_id IS NULL))
  ) THEN
    RAISE EXCEPTION 'BP08 assignment lifecycle ledger contains inconsistent terminal state';
  END IF;
END
$bp08_assignment_lifecycle$;
SELECT 'BP08 controlled NPC roster assignment lifecycle acceptance passed' AS result;

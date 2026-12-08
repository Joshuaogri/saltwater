\set ON_ERROR_STOP on
DO $bp08_opening_delegation$
DECLARE
  v_definition text;
  v_constraint_count integer;
BEGIN
  IF to_regclass('sw_police.bp08_opening_command_delegation') IS NULL
     OR to_regclass('sw_police.bp08_opening_command_delegation_event') IS NULL
     OR to_regprocedure('sw_police.record_bp08_opening_command_delegation(uuid,text,uuid,uuid,text,text,text,text,text)') IS NULL
     OR to_regprocedure('sw_police.bp08_opening_command_authority_at_tick(text,uuid,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.end_bp08_opening_command_delegation(uuid,uuid,text,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP08 opening delegation ledger, writer or authority reader is missing';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.record_bp08_opening_command_delegation(uuid,text,uuid,uuid,text,text,text,text,text)'::regprocedure
  ) INTO v_definition;
  IF position('v_tick<>0 OR v_player_present' IN v_definition)=0
     OR position('rank_order=1' IN v_definition)=0
     OR position('chief_term' IN v_definition)=0
     OR position('identity_binding' IN v_definition)=0 THEN
    RAISE EXCEPTION 'opening delegation writer must enforce tick zero, no player entry, Constable rank, valid Chief term and NPC-only identity';
  END IF;

  SELECT count(*) INTO v_constraint_count
  FROM pg_constraint c
  WHERE c.conrelid='sw_police.bp08_opening_command_delegation'::regclass
    AND pg_get_constraintdef(c.oid) LIKE '%roster_submit%'
    AND pg_get_constraintdef(c.oid) LIKE '%geographic_responsibility_assign%';
  IF v_constraint_count=0 THEN
    RAISE EXCEPTION 'opening delegation authority allow-list is missing or incomplete';
  END IF;

  SELECT pg_get_functiondef('sw_runtime.guard_event_insert()'::regprocedure)
    INTO v_definition;
  IF position('BP05:chief-opening-initialisation:v1' IN v_definition)=0
     OR position('opening_initialisation' IN v_definition)=0
     OR position('runtime_state IN (1,3)' IN v_definition)=0 THEN
    RAISE EXCEPTION 'event guard must permit only the validated tick-zero opening Chief appointment before player entry';
  END IF;

  SELECT pg_get_functiondef('sw_police.unit_command_roles_at_tick(bigint)'::regprocedure)
    INTO v_definition;
  IF position('OPENING_DELEGATION' IN v_definition)=0
     OR position('BP08-OPENING:' IN v_definition)=0
     OR position('bp08_opening_command_authority_at_tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'existing BP08 command-role reader does not expose the scoped opening delegation projection';
  END IF;

  IF sw_police.bp08_opening_command_authority_at_tick(
       'not-a-unit',gen_random_uuid(),'ordinary_unit_command',0
     ) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'opening delegation reader must reject ordinary command authority';
  END IF;
  IF sw_police.bp08_opening_command_authority_at_tick(
       'not-a-unit',gen_random_uuid(),'roster_publish',1
     ) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'opening delegation reader must reject use after tick zero';
  END IF;

  IF has_table_privilege('sw_game_command','sw_police.bp08_opening_command_delegation','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.bp08_opening_command_delegation','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.bp08_opening_command_delegation','DELETE') THEN
    RAISE EXCEPTION 'game command role must not bypass the controlled opening delegation writer';
  END IF;
END
$bp08_opening_delegation$;
SELECT 'BP08 opening command delegation structural acceptance passed' AS result;

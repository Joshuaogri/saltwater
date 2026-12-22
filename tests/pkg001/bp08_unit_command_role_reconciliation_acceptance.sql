\set ON_ERROR_STOP on
DO $bp08_command_roles$
DECLARE
  v_count integer;
  v_branch_heads integer;
  v_supervisors integer;
  v_unfilled integer;
  v_bad_player_rows integer;
  v_reader_definition text;
BEGIN
  IF to_regprocedure('sw_police.unit_command_roles_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 unit command-role reconciliation reader is missing';
  END IF;

  SELECT pg_get_functiondef('sw_police.unit_command_roles_at_tick(bigint)'::regprocedure)
    INTO v_reader_definition;
  IF position('personnel_service_engagement' IN v_reader_definition)=0
     OR position('effective_from_tick' IN v_reader_definition)=0
     OR position('personnel_service_current' IN v_reader_definition)>0 THEN
    RAISE EXCEPTION 'BP08 command-role history must resolve primary service engagement at the requested effective tick, not current service state';
  END IF;

  SELECT count(*),
         count(*) FILTER(WHERE command_role_code='BRANCH_HEAD'),
         count(*) FILTER(WHERE command_role_code='UNIT_SUPERVISOR'),
         count(*) FILTER(WHERE substantive_holder_personnel_id IS NULL),
         count(*) FILTER(WHERE substantive_holder_personnel_id IS NOT NULL
                           AND NOT EXISTS (
                             SELECT 1 FROM sw_police.career_episode ce
                             WHERE ce.personnel_id=substantive_holder_personnel_id
                               AND ce.player_id IS NULL
                           ))
    INTO v_count,v_branch_heads,v_supervisors,v_unfilled,v_bad_player_rows
  FROM sw_police.unit_command_roles_at_tick(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );

  IF v_count<>65 OR v_branch_heads<>20 OR v_supervisors<>45 THEN
    RAISE EXCEPTION 'BP08 role projection must reconcile the existing 20 Branch Head and 45 Unit Supervisor posts; got %, %, %',
      v_count,v_branch_heads,v_supervisors;
  END IF;
  IF v_bad_player_rows<>0 THEN
    RAISE EXCEPTION 'BP08 command-role projection exposed a player-bound or non-NPC substantive holder';
  END IF;
  IF v_unfilled<>v_count THEN
    RAISE EXCEPTION 'empty opening fixture must preserve all command-role posts as vacant/unfilled, not invent incumbents';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_police.unit_command_roles_at_tick(
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    )
    WHERE acting_command_holder_personnel_id IS NOT NULL
      AND (acting_command_appointment_id IS NULL
           OR acting_command_scope_ref IS NULL
           OR acting_command_authority_ref IS NULL)
  ) THEN
    RAISE EXCEPTION 'acting command holder must retain its BP05 appointment, scope and authority references';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.unit_command_roles_at_tick(-1);
    RAISE EXCEPTION 'negative simulation tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 command-role projection requires a non-negative simulation tick' THEN
      RAISE;
    END IF;
  END;
END
$bp08_command_roles$;
SELECT 'BP08 unit command-role reconciliation acceptance passed' AS result;

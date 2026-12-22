\set ON_ERROR_STOP on
DO $bp11$
DECLARE
  v_definition text;
BEGIN
  IF to_regprocedure('sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,smallint,text,text,text,text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP11 authorised deployment creation function missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='sw_police' AND p.proname='create_authorised_unit_deployment'
      AND p.prosecdef=false
  ) THEN RAISE EXCEPTION 'deployment creation must not be SECURITY DEFINER'; END IF;

  SELECT pg_get_functiondef('sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,smallint,text,text,text,text,bigint)'::regprocedure)
    INTO v_definition;
  IF position('npc-director:' IN v_definition)=0
     OR position('officer-person:' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment creation must support separately attributed officer and NPC Director actors';
  END IF;
  IF position('issuing_personnel_id' IN v_definition)=0
     OR position('ELSE NULL END' IN v_definition)=0 THEN
    RAISE EXCEPTION 'NPC Director deployments must not be impersonated as personnel';
  END IF;
  IF position('task_capability_code' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment creation must persist the explicit task capability';
  END IF;
  IF position('m.effective_from_tick <= p_effective_tick' IN v_definition)=0
     AND position('m.effective_from_tick<=p_effective_tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment crew validation must reject memberships that start after the effective tick';
  END IF;
  IF position('m.planned_end_tick' IN v_definition)=0
     OR position('m.actual_end_tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment crew validation must enforce planned and actual membership end ticks';
  END IF;
  IF position('authorised_post_component_owner_at' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment crew validation must confirm effective BP05 post ownership';
  END IF;
  IF position('unit_deployment_member' IN v_definition)=0
     OR position('released_tick' IN v_definition)=0 THEN
    RAISE EXCEPTION 'deployment crew validation must prevent concurrent assignment of a membership';
  END IF;

  IF position('FROM sw_runtime.state' IN v_definition)=0
     OR position('FOR UPDATE' IN v_definition)=0
     OR position('unit already has an active deployment' IN v_definition)=0
     OR position('active deployment' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP11 deployment creation must serialize against the runtime tick and reject an already committed unit';
  END IF;
END
$bp11$;
SELECT 'BP11 authorised deployment creation acceptance passed' AS result;

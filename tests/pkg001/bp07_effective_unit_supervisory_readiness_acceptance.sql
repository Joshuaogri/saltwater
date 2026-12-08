\set ON_ERROR_STOP on
DO $bp07_readiness$
DECLARE
  v_definition text;
  v_patrol record;
  v_traffic record;
BEGIN
  IF to_regclass('sw_police.unit_readiness') IS NULL THEN
    RAISE EXCEPTION 'BP07 unit readiness projection is missing';
  END IF;

  SELECT pg_get_viewdef('sw_police.unit_readiness'::regclass,true)
    INTO v_definition;
  IF position('effective_from_tick' IN v_definition)=0
     OR position('planned_end_tick' IN v_definition)=0
     OR position('actual_end_tick' IN v_definition)=0
     OR position('authorised_post_component_owner_at' IN v_definition)=0
     OR position('career_current_rank' IN v_definition)=0
     OR position('supervisory_members' IN v_definition)=0 THEN
    RAISE EXCEPTION 'unit readiness must use effective membership, current post ownership and substantive rank supervision';
  END IF;

  SELECT * INTO STRICT v_patrol FROM sw_police.unit_readiness
  WHERE unit_id='SWPS-UNIT-PATROL';
  SELECT * INTO STRICT v_traffic FROM sw_police.unit_readiness
  WHERE unit_id='SWPS-UNIT-TRAFFIC';

  IF v_patrol.readiness_tick<>(SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
     OR v_traffic.readiness_tick<>v_patrol.readiness_tick THEN
    RAISE EXCEPTION 'unit readiness must be evaluated at the current simulation tick';
  END IF;

  -- Both units must remain below their own minimum crew and without a verified
  -- substantive supervisor. Do not assume a fixed headcount or one exact reason:
  -- other accepted NPC fixture scenarios may add legitimate command personnel.
  IF v_patrol.active_members<1 OR v_traffic.active_members<1
     OR v_patrol.active_members>=v_patrol.minimum_crew_size
     OR v_traffic.active_members>=v_traffic.minimum_crew_size
     OR v_patrol.supervisory_members<>0 OR v_traffic.supervisory_members<>0
     OR v_patrol.supervision_eligible OR v_traffic.supervision_eligible
     OR v_patrol.dispatch_eligible OR v_traffic.dispatch_eligible
     OR v_patrol.staffing_eligible OR v_traffic.staffing_eligible THEN
    RAISE EXCEPTION 'BP08 readiness diagnostic: Patrol members=% min=% supervisors=% supervision=% dispatch=% staffing=% reason=%; Traffic members=% min=% supervisors=% supervision=% dispatch=% staffing=% reason=%', v_patrol.active_members,v_patrol.minimum_crew_size,v_patrol.supervisory_members,v_patrol.supervision_eligible,v_patrol.dispatch_eligible,v_patrol.staffing_eligible,v_patrol.readiness_reason,v_traffic.active_members,v_traffic.minimum_crew_size,v_traffic.supervisory_members,v_traffic.supervision_eligible,v_traffic.dispatch_eligible,v_traffic.staffing_eligible,v_traffic.readiness_reason;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_readiness
    WHERE dispatch_eligible IS DISTINCT FROM false
      AND dispatchable=true
  ) THEN
    RAISE EXCEPTION 'no dispatch unit may become eligible without minimum crew, supervisor, current availability and resources';
  END IF;
END
$bp07_readiness$;
SELECT 'BP07 effective-tick unit staffing and supervisory readiness acceptance passed' AS result;

\set ON_ERROR_STOP on
DO $bp07_readiness$
DECLARE
  v_definition text;
  v_patrol record;
  v_traffic record;
  v_expected_members integer;
  v_expected_supervisors integer;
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

  -- Reconcile the view against its authoritative effective-dated membership/rank sources.
  -- The fixture may contain a promoted competing NPC, so do not assume a fixed rank or headcount.
  SELECT count(DISTINCT um.membership_id)::integer,
         count(DISTINCT um.membership_id) FILTER (
           WHERE rd.rank_order>=2 AND rd.rank_group IN ('supervisory','management','executive')
         )::integer
  INTO v_expected_members,v_expected_supervisors
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  LEFT JOIN sw_police.career_episode ce
    ON ce.personnel_id=um.personnel_id AND ce.career_status='active'
  LEFT JOIN sw_police.career_current_rank cr
    ON cr.career_id=ce.career_id AND cr.personnel_id=um.personnel_id
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=cr.rank_code
  WHERE um.unit_id='SWPS-UNIT-PATROL'
    AND um.membership_type IN ('primary','attachment','temporary_task_group')
    AND um.effective_from_tick<=v_patrol.readiness_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=v_patrol.readiness_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=v_patrol.readiness_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,v_patrol.readiness_tick)='SWPS-UNIT-PATROL'
    AND p.service_state IN ('active','probationary');
  IF v_patrol.active_members<>v_expected_members
     OR v_patrol.supervisory_members<>v_expected_supervisors
     OR v_patrol.supervision_eligible IS DISTINCT FROM (NOT v_patrol.dispatchable OR v_expected_supervisors>=1)
     OR v_patrol.dispatch_eligible
     OR v_traffic.dispatch_eligible THEN
    RAISE EXCEPTION 'BP08 effective unit readiness must reconcile source membership/rank and fail closed on missing resource/qualification readiness';
  END IF;

  SELECT count(DISTINCT um.membership_id)::integer,
         count(DISTINCT um.membership_id) FILTER (
           WHERE rd.rank_order>=2 AND rd.rank_group IN ('supervisory','management','executive')
         )::integer
  INTO v_expected_members,v_expected_supervisors
  FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  LEFT JOIN sw_police.career_episode ce
    ON ce.personnel_id=um.personnel_id AND ce.career_status='active'
  LEFT JOIN sw_police.career_current_rank cr
    ON cr.career_id=ce.career_id AND cr.personnel_id=um.personnel_id
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=cr.rank_code
  WHERE um.unit_id='SWPS-UNIT-TRAFFIC'
    AND um.membership_type IN ('primary','attachment','temporary_task_group')
    AND um.effective_from_tick<=v_traffic.readiness_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=v_traffic.readiness_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=v_traffic.readiness_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,v_traffic.readiness_tick)='SWPS-UNIT-TRAFFIC'
    AND p.service_state IN ('active','probationary');
  IF v_traffic.active_members<>v_expected_members
     OR v_traffic.supervisory_members<>v_expected_supervisors
     OR v_traffic.supervision_eligible IS DISTINCT FROM (NOT v_traffic.dispatchable OR v_expected_supervisors>=1) THEN
    RAISE EXCEPTION 'BP08 Traffic readiness must reconcile source membership/rank at the effective tick';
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

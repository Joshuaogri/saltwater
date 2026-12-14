\set ON_ERROR_STOP on
DO $bp08_roster_candidate$
DECLARE
  v_def text;
  v_count integer;
BEGIN
  IF to_regprocedure('sw_police.roster_slot_npc_candidates_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 roster slot candidate reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_npc_candidates_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('unit_vacancy_qualification_candidates_at_tick' IN v_def)=0
     OR position('unit_membership' IN v_def)=0
     OR position('rank_qualification_membership_availability_fit_only' IN v_def)=0
     OR position('qualification_not_verified' IN v_def)=0
     OR position('no_effective_unit_membership' IN v_def)=0
     OR position('employment_id' IN v_def)=0
     OR position('employment_availability_state' IN v_def)=0
     OR position('employment_availability_unverified' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 roster candidate reader missing readiness distinctions';
  END IF;
  SELECT count(*) INTO v_count
  FROM sw_police.roster_slot_npc_candidates_at_tick(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'opening roster fixture must not fabricate candidate assignments';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.roster_slot_npc_candidates_at_tick(-1);
    RAISE EXCEPTION 'negative tick accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 roster candidate reader requires a non-negative simulation tick' THEN RAISE; END IF;
  END;
END
$bp08_roster_candidate$;
SELECT 'BP08 roster slot candidate acceptance passed' AS result;

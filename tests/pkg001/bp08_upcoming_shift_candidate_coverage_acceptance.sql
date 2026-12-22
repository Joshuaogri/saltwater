\set ON_ERROR_STOP on
DO $bp08_upcoming_shift_candidates$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('sw_police.roster_slot_npc_candidates_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 roster candidate reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_npc_candidates_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('shift.end_tick>p_tick' IN v_def)=0
     OR position('shift.start_tick<=p_tick AND p_tick<shift.end_tick' IN v_def)>0
     OR position('unit_vacancy_qualification_candidates_at_tick(shift.start_tick)' IN v_def)=0
     OR position('authorised_post_component_owner_at(post.post_id,shift.start_tick)' IN v_def)=0
     OR position('employment_availability_at_tick(shift.start_tick)' IN v_def)=0
     OR position('m.planned_end_tick>=shift.end_tick' IN v_def)=0
     OR position('m.actual_end_tick>=shift.end_tick' IN v_def)=0
     OR position('attendance.recorded_tick<=p_tick' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 candidate reader does not include upcoming shifts with full-shift temporal checks';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.roster_slot_npc_candidates_at_tick(-1);
    RAISE EXCEPTION 'negative tick accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 roster candidate reader requires a non-negative simulation tick' THEN RAISE; END IF;
  END;
END
$bp08_upcoming_shift_candidates$;
SELECT 'BP08 active and upcoming shift candidate acceptance passed' AS result;

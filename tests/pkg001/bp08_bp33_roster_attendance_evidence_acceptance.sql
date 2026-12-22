\set ON_ERROR_STOP on
DO $bp08_bp33_attendance$
DECLARE v_def text; v_count integer;
BEGIN
  IF to_regprocedure('sw_police.roster_slot_npc_candidates_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 roster slot candidate reader missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.roster_slot_npc_candidates_at_tick(bigint)'::regprocedure)
    INTO v_def;
  IF position('actual_attendance_reference' IN v_def)=0
     OR position('planned_shift_ref' IN v_def)=0
     OR position('attendance_evidence_state' IN v_def)=0
     OR position('not_yet_recorded' IN v_def)=0
     OR position('reported_unverified' IN v_def)=0
     OR position('disputed' IN v_def)=0
     OR position('verified_absent' IN v_def)=0
     OR position('recorded_tick<=p_tick' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 reader is missing BP33 attendance evidence states or effective-tick guard';
  END IF;
  IF position('attendance.employment_id=availability.employment_id' IN v_def)=0
     OR position('attendance.planned_shift_ref=shift.shift_ref' IN v_def)=0 THEN
    RAISE EXCEPTION 'BP08 attendance evidence is not joined by canonical employment and planned shift';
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
$bp08_bp33_attendance$;
SELECT 'BP08 BP33 attendance evidence acceptance passed' AS result;

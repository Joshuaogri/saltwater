\set ON_ERROR_STOP on
DO $bp08_qualification_candidates$
DECLARE
  v_definition text;
  v_count integer;
BEGIN
  IF to_regprocedure('sw_police.unit_vacancy_qualification_candidates_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 vacancy qualification candidate projection is missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.unit_vacancy_qualification_candidates_at_tick(bigint)'::regprocedure)
    INTO v_definition;
  IF position('position_qualification_requirement' IN v_definition)=0
     OR position('personnel_qualification_reference' IN v_definition)=0
     OR position('effective_from_tick<=p_tick' IN v_definition)=0
     OR position('verification_status=''verified''' IN v_definition)=0
     OR position('not_configured' IN v_definition)=0
     OR position('qualification_gap' IN v_definition)=0 THEN
    RAISE EXCEPTION 'BP08 qualification projection must use effective post requirements and authoritative personnel outcomes';
  END IF;
  SELECT count(*) INTO v_count
  FROM sw_police.unit_vacancy_qualification_candidates_at_tick(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'empty opening staffing fixture must not fabricate vacancy candidates; found %',v_count;
  END IF;
  BEGIN
    PERFORM * FROM sw_police.unit_vacancy_qualification_candidates_at_tick(-1);
    RAISE EXCEPTION 'negative simulation tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 vacancy qualification projection requires a non-negative simulation tick' THEN
      RAISE;
    END IF;
  END;
END
$bp08_qualification_candidates$;
SELECT 'BP08 vacancy qualification candidate acceptance passed' AS result;

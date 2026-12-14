\set ON_ERROR_STOP on
DO $bp08_rank_fit$
DECLARE
  v_count integer;
  v_definition text;
BEGIN
  IF to_regprocedure('sw_police.unit_vacancy_rank_fit_candidates_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 vacancy rank-fit candidate projection is missing';
  END IF;
  SELECT pg_get_functiondef('sw_police.unit_vacancy_rank_fit_candidates_at_tick(bigint)'::regprocedure)
    INTO v_definition;
  IF position('career_rank_assignment' IN v_definition)=0
     OR position('personnel_service_engagement' IN v_definition)=0
     OR position('minimum_rank_order' IN v_definition)=0
     OR position('maximum_rank_order' IN v_definition)=0
     OR position('player_id IS NULL' IN v_definition)=0
     OR position('rank_fit_match' IN v_definition)>0 THEN
    RAISE EXCEPTION 'BP08 candidate projection must use effective substantive rank, active NPC service and authorised post rank range';
  END IF;
  SELECT count(*) INTO v_count
  FROM sw_police.unit_vacancy_rank_fit_candidates_at_tick(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );
  IF v_count<>0 THEN
    RAISE EXCEPTION 'empty opening staffing fixture must not fabricate rank-fit candidates; found %',v_count;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_vacancy_rank_fit_candidates_at_tick(
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    ) c
    JOIN sw_player.identity_binding b
      ON b.person_id=(SELECT p.person_id FROM sw_police.personnel p
                      WHERE p.personnel_id=c.personnel_id)
  ) THEN
    RAISE EXCEPTION 'BP08 candidate projection included a player-bound identity';
  END IF;
  BEGIN
    PERFORM * FROM sw_police.unit_vacancy_rank_fit_candidates_at_tick(-1);
    RAISE EXCEPTION 'negative simulation tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 vacancy candidate projection requires a non-negative simulation tick' THEN
      RAISE;
    END IF;
  END;
END
$bp08_rank_fit$;
SELECT 'BP08 vacancy rank-fit candidate acceptance passed' AS result;

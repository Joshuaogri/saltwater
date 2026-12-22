\set ON_ERROR_STOP on
DO $test$
DECLARE
  v_definition text;
  v_occupancy_definition text;
BEGIN
  IF to_regprocedure('sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP07 coordinated retirement writer is missing';
  END IF;
  IF to_regclass('sw_runtime.active_temporal_configuration') IS NULL THEN
    RAISE EXCEPTION 'BP37 active temporal configuration registry is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.event_type WHERE event_code='CAREER_ENDED'
  ) THEN
    RAISE EXCEPTION 'CAREER_ENDED simulation event type is missing';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.retire_career_at_tick(uuid,bigint,text,integer,text,text)'::regprocedure
  ) INTO v_definition;
  IF position('transition_personnel_service_engagement' IN v_definition)=0
     OR position('career_post_appointment' IN v_definition)=0
     OR position('exact committed 35-year anniversary tick' IN v_definition)=0
     OR position('active authorised post must have its end tick scheduled' IN v_definition)>0 THEN
    RAISE EXCEPTION 'BP07 retirement writer is missing a required BP06/BP07 boundary guard';
  END IF;
  SELECT pg_get_functiondef(
    'sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)'::regprocedure
  ) INTO v_occupancy_definition;
  IF position('career_ended' IN v_occupancy_definition)=0 THEN
    RAISE EXCEPTION 'immutable BP07 career-end event does not close authorised-post occupancy';
  END IF;
END
$test$;

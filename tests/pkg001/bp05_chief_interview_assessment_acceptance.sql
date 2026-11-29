\set ON_ERROR_STOP on
DO $test$
DECLARE
  valid_metrics jsonb := '{
    "leadership_and_command": 80,
    "operational_performance": 80,
    "integrity_and_professional_conduct": 80,
    "decision_making": 80,
    "staff_development_and_welfare": 80,
    "strategic_and_administrative_performance": 80
  }'::jsonb;
BEGIN
  IF NOT sw_police.valid_chief_interview_metrics(valid_metrics) THEN
    RAISE EXCEPTION 'valid six-dimension interview profile was rejected';
  END IF;
  IF sw_police.valid_chief_interview_metrics(valid_metrics || '{"extra_dimension": 1}'::jsonb) THEN
    RAISE EXCEPTION 'unexpected interview dimension was accepted';
  END IF;
  IF sw_police.valid_chief_interview_metrics(valid_metrics || '{"decision_making": 101}'::jsonb) THEN
    RAISE EXCEPTION 'score above 100 was accepted';
  END IF;
  IF sw_police.valid_chief_interview_metrics(valid_metrics || '{"decision_making": -1}'::jsonb) THEN
    RAISE EXCEPTION 'score below 0 was accepted';
  END IF;
  IF sw_police.valid_chief_interview_metrics(valid_metrics || '{"decision_making": "excellent"}'::jsonb) THEN
    RAISE EXCEPTION 'non-numeric interview score was accepted';
  END IF;
  IF sw_police.valid_chief_interview_metrics(valid_metrics - 'staff_development_and_welfare') THEN
    RAISE EXCEPTION 'incomplete interview profile was accepted';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='sw_police.chief_interview_assessment'::regclass
      AND tgname='chief_interview_assessment_immutable'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'append-only interview assessment trigger is missing';
  END IF;
END
$test$;

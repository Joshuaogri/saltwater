-- BP05 persistent NPC Chief interview assessments.
-- Assessments are append-only game records scoped to one selection cycle.
BEGIN;

CREATE FUNCTION sw_police.valid_chief_interview_metrics(p_metrics jsonb)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
STRICT
AS $function$
DECLARE
  v_key text;
  v_value jsonb;
  v_required text[] := ARRAY[
    'leadership_and_command',
    'operational_performance',
    'integrity_and_professional_conduct',
    'decision_making',
    'staff_development_and_welfare',
    'strategic_and_administrative_performance'
  ];
BEGIN
  IF jsonb_typeof(p_metrics) <> 'object'
     OR NOT (p_metrics ?& v_required)
     OR (p_metrics - v_required) <> '{}'::jsonb THEN
    RETURN false;
  END IF;

  FOR v_key, v_value IN SELECT key, value FROM jsonb_each(p_metrics)
  LOOP
    IF jsonb_typeof(v_value) <> 'number'
       OR (v_value #>> '{}')::numeric < 0
       OR (v_value #>> '{}')::numeric > 100 THEN
      RETURN false;
    END IF;
  END LOOP;
  RETURN true;
EXCEPTION WHEN others THEN
  RETURN false;
END
$function$;

CREATE TABLE sw_police.chief_interview_assessment (
  assessment_id uuid PRIMARY KEY,
  selection_cycle_id uuid NOT NULL,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  assessed_tick bigint NOT NULL CHECK (assessed_tick >= 0),
  assessor_ref text NOT NULL CHECK (length(btrim(assessor_ref)) BETWEEN 1 AND 200),
  metrics jsonb NOT NULL CHECK (sw_police.valid_chief_interview_metrics(metrics)),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 240),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (selection_cycle_id, personnel_id)
);

CREATE INDEX chief_interview_cycle_idx
  ON sw_police.chief_interview_assessment(selection_cycle_id, personnel_id);

CREATE FUNCTION sw_police.reject_chief_interview_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  RAISE EXCEPTION 'Chief interview assessments are append-only; record a new selection cycle';
END
$function$;

CREATE TRIGGER chief_interview_assessment_immutable
BEFORE UPDATE OR DELETE ON sw_police.chief_interview_assessment
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_chief_interview_mutation();

COMMENT ON TABLE sw_police.chief_interview_assessment IS
  'Append-only fictional NPC Chief interview assessments. Each cycle stores exactly six BP05 scoring dimensions, each from 0 to 100.';
COMMENT ON COLUMN sw_police.chief_interview_assessment.selection_cycle_id IS
  'Stable UUID identifying one Chief selection exercise; a new cycle is used for a re-assessment.';
COMMENT ON COLUMN sw_police.chief_interview_assessment.metrics IS
  'Exactly six BP05 interview dimensions: leadership_and_command, operational_performance, integrity_and_professional_conduct, decision_making, staff_development_and_welfare, strategic_and_administrative_performance.';

COMMIT;

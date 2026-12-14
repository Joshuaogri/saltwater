-- BP08 roster planning foundation: versioned plans, tick-based shifts and coverage slots (migration 0080).
-- No NPC assignments or policy defaults are created; BP37 owns calendar execution.
BEGIN;

CREATE TABLE sw_police.duty_roster_plan (
  roster_plan_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_ref text NOT NULL UNIQUE CHECK(length(btrim(plan_ref)) BETWEEN 3 AND 120),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  plan_version integer NOT NULL CHECK(plan_version>0),
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN
    ('draft','validation_failed','awaiting_authorisation','authorised','published','superseded','withdrawn','archived')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 3 AND 200),
  approval_ref text,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(unit_id,plan_ref,plan_version),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(lifecycle_state NOT IN ('authorised','published') OR approval_ref IS NOT NULL)
);

CREATE TABLE sw_police.duty_shift_instance (
  shift_instance_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  roster_plan_id uuid NOT NULL REFERENCES sw_police.duty_roster_plan(roster_plan_id),
  shift_ref text NOT NULL UNIQUE CHECK(length(btrim(shift_ref)) BETWEEN 3 AND 120),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  end_tick bigint NOT NULL CHECK(end_tick>start_tick),
  shift_state text NOT NULL CHECK(shift_state IN
    ('planned','cancelled','completed')),
  calendar_occurrence_ref text NOT NULL CHECK(length(btrim(calendar_occurrence_ref)) BETWEEN 3 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  CHECK(start_tick<end_tick)
);

CREATE INDEX duty_shift_unit_interval_idx
  ON sw_police.duty_shift_instance(unit_id,start_tick,end_tick);

CREATE TABLE sw_police.duty_roster_coverage_slot (
  coverage_slot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  shift_instance_id uuid NOT NULL REFERENCES sw_police.duty_shift_instance(shift_instance_id),
  slot_ref text NOT NULL UNIQUE CHECK(length(btrim(slot_ref)) BETWEEN 3 AND 120),
  duty_function_code text NOT NULL CHECK(length(btrim(duty_function_code)) BETWEEN 2 AND 80),
  position_id text REFERENCES sw_police.position_definition(position_id),
  required_count smallint NOT NULL CHECK(required_count>0),
  capability_code text,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  UNIQUE(shift_instance_id,duty_function_code,slot_ref)
);

CREATE FUNCTION sw_police.guard_duty_shift_instance()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
DECLARE
  v_plan sw_police.duty_roster_plan%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_plan FROM sw_police.duty_roster_plan
    WHERE roster_plan_id=NEW.roster_plan_id;
  IF NEW.unit_id<>v_plan.unit_id
     OR NEW.start_tick<v_plan.effective_from_tick
     OR (v_plan.effective_to_tick IS NOT NULL AND NEW.end_tick>v_plan.effective_to_tick) THEN
    RAISE EXCEPTION 'shift interval and unit must fit its owning roster plan';
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE TRIGGER duty_shift_instance_guard
BEFORE INSERT OR UPDATE ON sw_police.duty_shift_instance
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_duty_shift_instance();

CREATE FUNCTION sw_police.guard_duty_roster_coverage_slot()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.duty_shift_instance s
    WHERE s.shift_instance_id=NEW.shift_instance_id
      AND s.shift_state='planned'
  ) THEN
    RAISE EXCEPTION 'coverage slots can only be added to a planned shift';
  END IF;
  RETURN NEW;
END
$bp08$;

CREATE TRIGGER duty_roster_coverage_slot_guard
BEFORE INSERT OR UPDATE ON sw_police.duty_roster_coverage_slot
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_duty_roster_coverage_slot();

COMMENT ON TABLE sw_police.duty_roster_plan IS
  'Versioned BP08 police roster plan. Calendar recurrence/execution belongs to BP37; approval and publication require authoritative policy and NPC authority.';
COMMENT ON TABLE sw_police.duty_shift_instance IS
  'One concrete BP37-calendar-referenced shift interval in simulation ticks. No timezone or recurrence arithmetic is duplicated here.';
COMMENT ON TABLE sw_police.duty_roster_coverage_slot IS
  'Required role/capability coverage for a shift. A requirement is not a person assignment or evidence of staffing.';

REVOKE ALL ON sw_police.duty_roster_plan,sw_police.duty_shift_instance,
  sw_police.duty_roster_coverage_slot FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.duty_roster_plan,sw_police.duty_shift_instance,
  sw_police.duty_roster_coverage_slot TO sw_game_readonly,sw_game_command;

COMMIT;

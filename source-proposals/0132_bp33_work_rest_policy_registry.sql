-- BP33 versioned work/rest policy registry.
-- No policy values are seeded: thresholds require an explicit approved fictional policy.
BEGIN;

CREATE TABLE sw_hr.work_rest_policy_version (
  work_rest_policy_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 3 AND 160),
  policy_version integer NOT NULL CHECK(policy_version>0),
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN ('draft','approved','retired')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  maximum_consecutive_work_ticks bigint NOT NULL CHECK(maximum_consecutive_work_ticks>0),
  minimum_rest_between_shifts_ticks bigint NOT NULL CHECK(minimum_rest_between_shifts_ticks>0),
  rolling_window_ticks bigint NOT NULL CHECK(rolling_window_ticks>0),
  maximum_work_in_rolling_window_ticks bigint NOT NULL CHECK(maximum_work_in_rolling_window_ticks>0),
  approval_ref text,
  approved_by_person_id integer REFERENCES sw_people.person(person_id),
  approved_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(policy_ref,policy_version),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(maximum_work_in_rolling_window_ticks<=rolling_window_ticks),
  CHECK(
    (lifecycle_state='approved' AND approval_ref IS NOT NULL
      AND approved_by_person_id IS NOT NULL AND approved_tick IS NOT NULL
      AND approved_tick>=0)
    OR lifecycle_state<>'approved'
  )
);

CREATE INDEX work_rest_policy_effective_idx
  ON sw_hr.work_rest_policy_version(policy_ref,lifecycle_state,effective_from_tick,effective_to_tick);

CREATE TRIGGER work_rest_policy_immutable
BEFORE UPDATE OR DELETE ON sw_hr.work_rest_policy_version
FOR EACH ROW EXECUTE FUNCTION sw_hr.reject_hr_history_mutation();

CREATE TRIGGER work_rest_policy_no_truncate
BEFORE TRUNCATE ON sw_hr.work_rest_policy_version
FOR EACH STATEMENT EXECUTE FUNCTION sw_hr.reject_hr_history_truncate();

REVOKE ALL ON TABLE sw_hr.work_rest_policy_version
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_hr.work_rest_policy_version TO sw_game_readonly;

COMMENT ON TABLE sw_hr.work_rest_policy_version IS
  'BP33 append-only versioned work/rest policy registry. Policy thresholds are mandatory per approved version but none are seeded or assumed; BP08 must not roster against an absent or unapproved policy. Durations are BP37 simulation ticks, not wall-clock values.';

COMMIT;

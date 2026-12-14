-- BP08 temporary attachment policy and lifecycle ledger.
-- No policy values or NPC assignments are seeded. Controlled writers follow separately.
BEGIN;

CREATE TABLE sw_police.unit_temporary_attachment_policy_version (
  policy_version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 3 AND 160),
  policy_version integer NOT NULL CHECK(policy_version>0),
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN ('draft','approved','retired')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  maximum_attachment_duration_ticks bigint NOT NULL CHECK(maximum_attachment_duration_ticks>0),
  maximum_renewal_count integer NOT NULL CHECK(maximum_renewal_count>=0),
  review_interval_ticks bigint,
  authorisation_action_code text NOT NULL CHECK(length(btrim(authorisation_action_code))>0),
  authority_scope_kind text NOT NULL CHECK(length(btrim(authority_scope_kind))>0),
  authority_scope_ref text NOT NULL CHECK(length(btrim(authority_scope_ref))>0),
  eligible_authority_codes text[] NOT NULL CHECK(cardinality(eligible_authority_codes)>0),
  emergency_exception_action_code text,
  emergency_exception_scope_kind text,
  emergency_exception_scope_ref text,
  approval_decision_ref text REFERENCES sw_governance.governance_decision(decision_id),
  approved_by_ref text,
  approved_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(policy_ref,policy_version),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(review_interval_ticks IS NULL OR review_interval_ticks>0),
  CHECK(
    (emergency_exception_action_code IS NULL
      AND emergency_exception_scope_kind IS NULL
      AND emergency_exception_scope_ref IS NULL)
    OR
    (length(btrim(emergency_exception_action_code))>0
      AND length(btrim(emergency_exception_scope_kind))>0
      AND length(btrim(emergency_exception_scope_ref))>0)
  ),
  CHECK(
    (lifecycle_state='approved' AND approval_decision_ref IS NOT NULL
      AND approved_by_ref IS NOT NULL AND length(btrim(approved_by_ref))>0
      AND approved_tick IS NOT NULL AND approved_tick>=0)
    OR lifecycle_state<>'approved'
  )
);

CREATE INDEX unit_temporary_attachment_policy_effective_idx
  ON sw_police.unit_temporary_attachment_policy_version
     (policy_ref,lifecycle_state,effective_from_tick,effective_to_tick);

CREATE TABLE sw_police.unit_temporary_attachment (
  attachment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  home_membership_id uuid NOT NULL REFERENCES sw_police.unit_membership(membership_id),
  host_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  purpose_code text NOT NULL CHECK(length(btrim(purpose_code))>0),
  purpose_ref text NOT NULL CHECK(length(btrim(purpose_ref))>0),
  scope_kind text NOT NULL CHECK(length(btrim(scope_kind))>0),
  scope_ref text NOT NULL CHECK(length(btrim(scope_ref))>0),
  authority_decision_ref text NOT NULL
    REFERENCES sw_governance.governance_decision(decision_id),
  host_supervisor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  bp09_equipment_responsibility_ref text NOT NULL
    CHECK(length(btrim(bp09_equipment_responsibility_ref))>0),
  return_condition_ref text NOT NULL CHECK(length(btrim(return_condition_ref))>0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  planned_end_tick bigint NOT NULL,
  actual_end_tick bigint,
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN
    ('proposed','authorised','active','returned','cancelled','expired')),
  policy_ref text NOT NULL,
  policy_version integer NOT NULL,
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key))>=8),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  created_by_ref text NOT NULL CHECK(length(btrim(created_by_ref))>0),
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  FOREIGN KEY(policy_ref,policy_version)
    REFERENCES sw_police.unit_temporary_attachment_policy_version(policy_ref,policy_version),
  CHECK(planned_end_tick>effective_from_tick),
  CHECK(actual_end_tick IS NULL OR actual_end_tick>=effective_from_tick),
  CHECK(
    (lifecycle_state IN ('returned','cancelled','expired') AND actual_end_tick IS NOT NULL)
    OR lifecycle_state NOT IN ('returned','cancelled','expired')
  )
);

CREATE INDEX unit_temporary_attachment_person_history_idx
  ON sw_police.unit_temporary_attachment(personnel_id,effective_from_tick DESC);
CREATE INDEX unit_temporary_attachment_host_history_idx
  ON sw_police.unit_temporary_attachment(host_unit_id,effective_from_tick DESC);
CREATE INDEX unit_temporary_attachment_due_idx
  ON sw_police.unit_temporary_attachment(planned_end_tick,attachment_id)
  WHERE lifecycle_state IN ('authorised','active');

CREATE TABLE sw_police.unit_attachment_event (
  attachment_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  attachment_id uuid NOT NULL
    REFERENCES sw_police.unit_temporary_attachment(attachment_id),
  event_kind text NOT NULL CHECK(event_kind IN
    ('proposed','authorised','commenced','extended','returned','cancelled','expired')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref))>0),
  authority_decision_ref text
    REFERENCES sw_governance.governance_decision(decision_id),
  prior_planned_end_tick bigint,
  new_planned_end_tick bigint,
  reason_ref text NOT NULL CHECK(length(btrim(reason_ref))>0),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key))>=8),
  event_payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(event_payload)='object'),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(new_planned_end_tick IS NULL OR new_planned_end_tick>effective_tick)
);

CREATE INDEX unit_attachment_event_history_idx
  ON sw_police.unit_attachment_event(attachment_id,effective_tick,attachment_event_id);

CREATE FUNCTION sw_police.reject_unit_attachment_history_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp08_attachment$
BEGIN
  RAISE EXCEPTION '% is append-only; record a superseding policy/event instead',TG_TABLE_NAME;
END
$bp08_attachment$;

CREATE TRIGGER unit_temporary_attachment_policy_immutable
BEFORE UPDATE OR DELETE ON sw_police.unit_temporary_attachment_policy_version
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_attachment_history_mutation();

CREATE TRIGGER unit_temporary_attachment_policy_no_truncate
BEFORE TRUNCATE ON sw_police.unit_temporary_attachment_policy_version
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_unit_attachment_history_mutation();

CREATE TRIGGER unit_attachment_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.unit_attachment_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_attachment_history_mutation();

CREATE TRIGGER unit_attachment_event_no_truncate
BEFORE TRUNCATE ON sw_police.unit_attachment_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_unit_attachment_history_mutation();

REVOKE ALL ON TABLE
  sw_police.unit_temporary_attachment_policy_version,
  sw_police.unit_temporary_attachment,
  sw_police.unit_attachment_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.reject_unit_attachment_history_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE
  sw_police.unit_temporary_attachment_policy_version,
  sw_police.unit_temporary_attachment,
  sw_police.unit_attachment_event
  TO sw_game_readonly;

COMMENT ON TABLE sw_police.unit_temporary_attachment_policy_version IS
  'BP08 append-only, versioned temporary attachment policy. No values are seeded; approved duration, renewal, review and authority rules must come from explicit fictional policy.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
  'BP08 temporary host attachment ledger. References existing home membership and host unit; never changes substantive career post or home membership.';
COMMENT ON TABLE sw_police.unit_attachment_event IS
  'BP08 append-only temporary attachment lifecycle events. All effective times are BP37 simulation ticks.';

COMMIT;

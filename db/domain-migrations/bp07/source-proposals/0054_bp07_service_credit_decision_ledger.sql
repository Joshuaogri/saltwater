-- BP07 structured, append-only service-credit decision ledger.
-- This persists explicit adjudications but does not choose or apply service-credit policy.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_SERVICE_CREDIT_DECIDED','Explicit BP07 service-credit decision recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.service_credit_decision (
  decision_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  appointment_id uuid NOT NULL REFERENCES sw_police.personnel_service_engagement(appointment_id),
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  decision_kind text NOT NULL CHECK(decision_kind IN ('credit','exclude','unresolved','reverse')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  credited_service_ticks bigint,
  reverses_decision_id uuid REFERENCES sw_police.service_credit_decision(decision_id),
  policy_ref text NOT NULL CHECK(length(btrim(policy_ref)) BETWEEN 1 AND 160),
  policy_version text NOT NULL CHECK(length(btrim(policy_version)) BETWEEN 1 AND 80),
  decision_ref text NOT NULL CHECK(length(btrim(decision_ref)) BETWEEN 1 AND 160),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 160),
  evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 1 AND 240),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 160),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 180),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(
    (decision_kind='credit' AND credited_service_ticks IS NOT NULL AND credited_service_ticks>=0 AND reverses_decision_id IS NULL)
    OR (decision_kind IN ('exclude','unresolved') AND credited_service_ticks IS NULL AND reverses_decision_id IS NULL)
    OR (decision_kind='reverse' AND credited_service_ticks IS NULL AND reverses_decision_id IS NOT NULL)
  ),
  CHECK(reverses_decision_id IS NULL OR reverses_decision_id<>decision_id)
);
CREATE INDEX service_credit_decision_person_interval_idx
  ON sw_police.service_credit_decision(personnel_id,appointment_id,effective_from_tick,effective_to_tick);
CREATE INDEX service_credit_decision_career_idx
  ON sw_police.service_credit_decision(career_id,recorded_tick,decision_id);

CREATE FUNCTION sw_police.reject_service_credit_decision_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp07$
BEGIN
  RAISE EXCEPTION 'service_credit_decision is append-only; record a reversal or superseding decision';
END
$bp07$;
CREATE TRIGGER service_credit_decision_immutable
BEFORE UPDATE OR DELETE ON sw_police.service_credit_decision
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_service_credit_decision_mutation();

CREATE VIEW sw_police.service_credit_decision_current AS
SELECT d.*
FROM sw_police.service_credit_decision d
WHERE d.decision_kind<>'reverse'
  AND NOT EXISTS (
  SELECT 1 FROM sw_police.service_credit_decision r
  WHERE r.decision_kind='reverse' AND r.reverses_decision_id=d.decision_id
);

CREATE VIEW sw_police.service_credit_decision_conflict AS
SELECT a.personnel_id,a.appointment_id,a.decision_id AS decision_a,
       b.decision_id AS decision_b,a.decision_kind AS kind_a,
       b.decision_kind AS kind_b,a.effective_from_tick AS a_from,
       a.effective_to_tick AS a_to,b.effective_from_tick AS b_from,
       b.effective_to_tick AS b_to
FROM sw_police.service_credit_decision_current a
JOIN sw_police.service_credit_decision_current b
  ON b.personnel_id=a.personnel_id
 AND b.appointment_id=a.appointment_id
 AND b.decision_id>a.decision_id
 AND a.effective_from_tick<coalesce(b.effective_to_tick,9223372036854775807)
 AND b.effective_from_tick<coalesce(a.effective_to_tick,9223372036854775807)
WHERE a.decision_kind<>b.decision_kind
   OR a.credited_service_ticks IS DISTINCT FROM b.credited_service_ticks;

CREATE FUNCTION sw_police.record_service_credit_decision(
  p_decision_id uuid,
  p_personnel_id uuid,
  p_appointment_id uuid,
  p_career_id uuid,
  p_decision_kind text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_credited_service_ticks bigint,
  p_reverses_decision_id uuid,
  p_policy_ref text,
  p_policy_version text,
  p_decision_ref text,
  p_authority_ref text,
  p_evidence_ref text,
  p_source_ref text,
  p_reason text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_tick bigint;
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_police.service_credit_decision%ROWTYPE;
  v_engagement sw_police.personnel_service_engagement%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_target sw_police.service_credit_decision%ROWTYPE;
BEGIN
  IF p_decision_id IS NULL OR p_personnel_id IS NULL OR p_appointment_id IS NULL
     OR p_career_id IS NULL OR p_decision_kind NOT IN ('credit','exclude','unresolved','reverse')
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR p_policy_ref IS NULL OR length(btrim(p_policy_ref)) NOT BETWEEN 1 AND 160
     OR p_policy_version IS NULL OR length(btrim(p_policy_version)) NOT BETWEEN 1 AND 80
     OR p_decision_ref IS NULL OR length(btrim(p_decision_ref)) NOT BETWEEN 1 AND 160
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 160
     OR p_evidence_ref IS NULL OR length(btrim(p_evidence_ref)) NOT BETWEEN 1 AND 240
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 160
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'service-credit decision requires valid identity, interval, policy, authority, evidence and provenance';
  END IF;
  IF (p_decision_kind='credit' AND (p_credited_service_ticks IS NULL OR p_credited_service_ticks<0 OR p_reverses_decision_id IS NOT NULL))
     OR (p_decision_kind IN ('exclude','unresolved') AND (p_credited_service_ticks IS NOT NULL OR p_reverses_decision_id IS NOT NULL))
     OR (p_decision_kind='reverse' AND (p_credited_service_ticks IS NOT NULL OR p_reverses_decision_id IS NULL)) THEN
    RAISE EXCEPTION 'decision outcome and credited amount/reversal target are inconsistent';
  END IF;

  SELECT * INTO v_existing FROM sw_police.service_credit_decision
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.decision_id<>p_decision_id
       OR v_existing.personnel_id<>p_personnel_id
       OR v_existing.appointment_id<>p_appointment_id
       OR v_existing.career_id<>p_career_id
       OR v_existing.decision_kind<>p_decision_kind
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.effective_to_tick IS DISTINCT FROM p_effective_to_tick
       OR v_existing.credited_service_ticks IS DISTINCT FROM p_credited_service_ticks
       OR v_existing.reverses_decision_id IS DISTINCT FROM p_reverses_decision_id
       OR v_existing.policy_ref<>p_policy_ref OR v_existing.policy_version<>p_policy_version
       OR v_existing.decision_ref<>p_decision_ref OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.evidence_ref<>p_evidence_ref OR v_existing.source_ref<>p_source_ref
       OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'service-credit idempotency key is already bound to a different decision';
    END IF;
    RETURN v_existing.decision_id;
  END IF;

  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
  SELECT * INTO STRICT v_engagement
  FROM sw_police.personnel_service_engagement
  WHERE appointment_id=p_appointment_id AND personnel_id=p_personnel_id
    AND personnel_category='sworn_officer';
  SELECT * INTO STRICT v_career
  FROM sw_police.career_episode
  WHERE career_id=p_career_id AND personnel_id=p_personnel_id;
  IF p_effective_from_tick<v_engagement.effective_from_tick
     OR (p_effective_to_tick IS NOT NULL AND v_engagement.effective_to_tick IS NOT NULL
         AND p_effective_to_tick>v_engagement.effective_to_tick) THEN
    RAISE EXCEPTION 'decision interval falls outside the linked sworn-service engagement';
  END IF;

  IF p_decision_kind='reverse' THEN
    SELECT * INTO STRICT v_target
    FROM sw_police.service_credit_decision
    WHERE decision_id=p_reverses_decision_id
      AND personnel_id=p_personnel_id AND appointment_id=p_appointment_id
      AND career_id=p_career_id
      AND decision_kind<>'reverse';
    IF v_target.effective_from_tick<>p_effective_from_tick
       OR v_target.effective_to_tick IS DISTINCT FROM p_effective_to_tick THEN
      RAISE EXCEPTION 'reversal must preserve the original decision interval';
    END IF;
    IF EXISTS(SELECT 1 FROM sw_police.service_credit_decision
              WHERE decision_kind='reverse' AND reverses_decision_id=p_reverses_decision_id) THEN
      RAISE EXCEPTION 'service-credit decision has already been reversed';
    END IF;
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_SERVICE_CREDIT_DECIDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,
    attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_tick,'person',v_person_id,p_source_ref,
    jsonb_build_object(
      'decision_id',p_decision_id,'appointment_id',p_appointment_id,
      'career_id',p_career_id,'decision_kind',p_decision_kind,
      'effective_from_tick',p_effective_from_tick,'effective_to_tick',p_effective_to_tick,
      'credited_service_ticks',p_credited_service_ticks,
      'reverses_decision_id',p_reverses_decision_id,
      'policy_ref',p_policy_ref,'policy_version',p_policy_version,
      'decision_ref',p_decision_ref,'authority_ref',p_authority_ref,
      'evidence_ref',p_evidence_ref,'reason',p_reason
    ),
    'SW-BP07:SERVICE-CREDIT:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.service_credit_decision(
    decision_id,personnel_id,appointment_id,career_id,decision_kind,
    effective_from_tick,effective_to_tick,credited_service_ticks,reverses_decision_id,
    policy_ref,policy_version,decision_ref,authority_ref,evidence_ref,source_ref,
    reason,event_id,idempotency_key,recorded_tick
  ) VALUES (
    p_decision_id,p_personnel_id,p_appointment_id,p_career_id,p_decision_kind,
    p_effective_from_tick,p_effective_to_tick,p_credited_service_ticks,p_reverses_decision_id,
    p_policy_ref,p_policy_version,p_decision_ref,p_authority_ref,p_evidence_ref,p_source_ref,
    p_reason,v_event_id,p_idempotency_key,v_tick
  );

  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,effective_tick,actor_ref,
    authority_ref,source_ref,reason
  ) VALUES (
    v_event_id,p_career_id,p_personnel_id,'service_credit_adjusted',v_tick,
    'system:bp07-service-credit',p_authority_ref,p_source_ref,p_reason
  );
  RETURN p_decision_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.record_service_credit_decision(uuid,uuid,uuid,uuid,text,bigint,bigint,bigint,uuid,text,text,text,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.record_service_credit_decision(uuid,uuid,uuid,uuid,text,bigint,bigint,bigint,uuid,text,text,text,text,text,text,text,text) TO sw_game_command;
REVOKE ALL ON sw_police.service_credit_decision FROM PUBLIC;
REVOKE ALL ON sw_police.service_credit_decision_current FROM PUBLIC;
REVOKE ALL ON sw_police.service_credit_decision_conflict FROM PUBLIC;
GRANT SELECT ON sw_police.service_credit_decision_current TO sw_game_command;
GRANT SELECT ON sw_police.service_credit_decision_conflict TO sw_game_command;

COMMENT ON TABLE sw_police.service_credit_decision IS
  'Append-only BP07 adjudication ledger. Persists explicit outcomes and provenance; does not define or automatically apply service-credit policy.';
COMMENT ON FUNCTION sw_police.record_service_credit_decision(uuid,uuid,uuid,uuid,text,bigint,bigint,bigint,uuid,text,text,text,text,text,text,text,text) IS
  'Records a BP07 service-credit adjudication at the committed simulation tick. Reversals append a linked record. Overlapping contradictions are surfaced for resolution; this function does not choose policy.';

COMMIT;

-- BP03-owned sourced, effective-dated person attribute claims.
-- This restores the historical BP03 claim contract as a current owner migration
-- and exposes a tick-aware, non-superseded read view for BP33 candidate matching.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_core.event_type') IS NULL THEN
    RAISE EXCEPTION 'BP03 attribute claims require canonical people, population, runtime and event interfaces';
  END IF;
  IF to_regclass('sw_people.person_attribute_claim') IS NOT NULL
     OR to_regclass('sw_people.person_attribute_claim_current') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 attribute claim objects already exist; reconcile rather than duplicate';
  END IF;
END
$preflight$;

SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES (
  'PERSON_ATTRIBUTE_CLAIM_RECORDED',
  'A sourced, effective-dated non-sensitive person attribute claim was recorded'
)
ON CONFLICT(event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type TO sw_people_owner;
GRANT INSERT,SELECT,REFERENCES ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;
GRANT SELECT ON sw_runtime.state TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_attribute_claim (
  claim_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  attribute_code text NOT NULL CHECK (attribute_code IN (
    'preferred_name','language','nationality_descriptor','birth_date','birth_place_ref',
    'age_range','occupation_ref','education_ref','skill_ref','routine_preference',
    'residency_descriptor','health_event_ref','care_access_ref','civil_registration_ref'
  )),
  attribute_value jsonb NOT NULL CHECK (attribute_value<>'null'::jsonb),
  claim_status text NOT NULL CHECK (claim_status IN ('confirmed','estimated','reported','disputed')),
  confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick>=0),
  recorded_tick bigint NOT NULL CHECK (recorded_tick>=0),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  supersedes_claim_id bigint REFERENCES sw_people.person_attribute_claim(claim_id) ON DELETE RESTRICT,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (effective_tick<=recorded_tick),
  CHECK (supersedes_claim_id IS NULL OR supersedes_claim_id<>claim_id)
);
CREATE INDEX person_attribute_claim_person_code_idx
  ON sw_people.person_attribute_claim(person_id,attribute_code,effective_tick DESC,claim_id DESC);
CREATE UNIQUE INDEX person_attribute_claim_one_successor_idx
  ON sw_people.person_attribute_claim(supersedes_claim_id)
  WHERE supersedes_claim_id IS NOT NULL;

CREATE FUNCTION sw_people.reject_person_attribute_claim_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 person attribute claims are append-only; record a sourced correction';
END
$guard$;
REVOKE ALL ON FUNCTION sw_people.reject_person_attribute_claim_mutation() FROM PUBLIC;
CREATE TRIGGER person_attribute_claim_immutable
  BEFORE UPDATE OR DELETE ON sw_people.person_attribute_claim
  FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_attribute_claim_mutation();
CREATE TRIGGER person_attribute_claim_no_truncate
  BEFORE TRUNCATE ON sw_people.person_attribute_claim
  FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_attribute_claim_mutation();

CREATE FUNCTION sw_people.record_person_attribute_claim(
  p_person_id integer,
  p_attribute_code text,
  p_attribute_value jsonb,
  p_claim_status text,
  p_confidence numeric,
  p_effective_tick bigint,
  p_source_event_id bigint,
  p_supersedes_claim_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core
AS $claim$
DECLARE
  v_tick bigint;
  v_source_tick bigint;
  v_event_type smallint;
  v_event bigint;
  v_id bigint;
  v_existing sw_people.person_attribute_claim%ROWTYPE;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
     OR p_attribute_code IS NULL OR p_attribute_code NOT IN (
       'preferred_name','language','nationality_descriptor','birth_date','birth_place_ref',
       'age_range','occupation_ref','education_ref','skill_ref','routine_preference',
       'residency_descriptor','health_event_ref','care_access_ref','civil_registration_ref')
     OR p_attribute_value IS NULL OR p_attribute_value='null'::jsonb
     OR p_claim_status IS NULL OR p_claim_status NOT IN ('confirmed','estimated','reported','disputed')
     OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_event_id IS NULL OR p_source_event_id<=0
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'attribute claim, effective time and bounded provenance are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:ATTRIBUTE:'||p_source_ref,0));
  PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'canonical BP03 person does not exist'; END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'attribute effective time cannot be in the future';
  END IF;
  SELECT world_tick INTO v_source_tick
    FROM sw_core.simulation_event WHERE event_id=p_source_event_id;
  IF NOT FOUND OR v_source_tick>v_tick THEN
    RAISE EXCEPTION 'attribute source event is missing or from the future';
  END IF;

  IF p_attribute_code='health_event_ref' AND (
       p_attribute_value ?| ARRAY['diagnosis','diagnoses','treatment','medication','symptom','clinical_finding','clinical_detail']
     ) THEN
    RAISE EXCEPTION 'BP03 stores protected health references only, not clinical detail';
  END IF;
  IF p_attribute_code='civil_registration_ref' AND NOT EXISTS (
    SELECT 1 FROM sw_governance.civil_registration_record registration
    WHERE registration.person_id=p_person_id
      AND registration.registration_ref=p_attribute_value->>'registration_ref'
      AND registration.source_event_id=p_source_event_id
  ) THEN
    RAISE EXCEPTION 'civil registration reference must resolve to the BP30 authoritative registry';
  END IF;

  IF p_supersedes_claim_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_attribute_claim
    WHERE claim_id=p_supersedes_claim_id
      AND person_id=p_person_id
      AND attribute_code=p_attribute_code
  ) THEN
    RAISE EXCEPTION 'superseded claim must belong to the same person and attribute';
  END IF;

  SELECT * INTO v_existing
  FROM sw_people.person_attribute_claim
  WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(
      v_existing.person_id,v_existing.attribute_code,v_existing.attribute_value,
      v_existing.claim_status,v_existing.confidence,v_existing.effective_tick,
      v_existing.source_event_id,v_existing.supersedes_claim_id
    ) IS DISTINCT FROM ROW(
      p_person_id,p_attribute_code,p_attribute_value,p_claim_status,p_confidence,
      p_effective_tick,p_source_event_id,p_supersedes_claim_id
    ) THEN
      RAISE EXCEPTION 'attribute claim source reference replay conflicts with original record';
    END IF;
    RETURN v_existing.claim_id;
  END IF;

  SELECT event_type_id INTO v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_ATTRIBUTE_CLAIM_RECORDED';
  IF NOT FOUND THEN RAISE EXCEPTION 'BP03 person attribute claim event type is missing'; END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object(
      'attribute_code',p_attribute_code,'attribute_value',p_attribute_value,
      'claim_status',p_claim_status,'confidence',p_confidence,
      'effective_tick',p_effective_tick,'source_event_id',p_source_event_id,
      'supersedes_claim_id',p_supersedes_claim_id,'actor_ref',p_actor_ref,'reason',p_reason
    ),
    'bp03:person-attribute:'||p_person_id||':'||md5(p_source_ref)
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_people.person_attribute_claim(
    person_id,attribute_code,attribute_value,claim_status,confidence,
    effective_tick,recorded_tick,source_event_id,supersedes_claim_id,
    source_ref,actor_ref,reason,event_id
  ) VALUES (
    p_person_id,p_attribute_code,p_attribute_value,p_claim_status,p_confidence,
    p_effective_tick,v_tick,p_source_event_id,p_supersedes_claim_id,
    p_source_ref,p_actor_ref,p_reason,v_event
  ) RETURNING claim_id INTO v_id;
  RETURN v_id;
END
$claim$;

CREATE VIEW sw_people.person_attribute_claim_current AS
SELECT claim.claim_id,claim.person_id,claim.attribute_code,claim.attribute_value,
       claim.claim_status,claim.confidence,claim.effective_tick,claim.recorded_tick,
       claim.source_event_id,claim.supersedes_claim_id,claim.source_ref,claim.actor_ref,
       claim.reason,claim.event_id
FROM sw_people.person_attribute_claim claim
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND claim.effective_tick<=runtime.world_tick
  AND claim.recorded_tick<=runtime.world_tick
  AND NOT EXISTS (
    SELECT 1 FROM sw_people.person_attribute_claim successor
    WHERE successor.supersedes_claim_id=claim.claim_id
      AND successor.effective_tick<=runtime.world_tick
      AND successor.recorded_tick<=runtime.world_tick
  );

CREATE VIEW sw_people.person_attribute_claim_summary AS
SELECT person_id,attribute_code,count(*)::bigint AS claim_count,
       count(*) FILTER(WHERE claim_status='disputed')::bigint AS disputed_claim_count,
       max(effective_tick) AS latest_effective_tick
FROM sw_people.person_attribute_claim
GROUP BY person_id,attribute_code;

GRANT USAGE ON SCHEMA sw_people TO sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_people.person_attribute_claim FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_people.person_attribute_claim_current FROM PUBLIC;
REVOKE ALL ON sw_people.person_attribute_claim_summary FROM PUBLIC;
GRANT SELECT ON sw_people.person_attribute_claim,sw_people.person_attribute_claim_current,
  sw_people.person_attribute_claim_summary TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_people.record_person_attribute_claim(
  integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_people.record_person_attribute_claim(
  integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_people.person_attribute_claim IS
  'BP03 append-only sourced claims for a bounded non-sensitive person-attribute catalogue. Conflicting claims remain separate; supersession is explicit.';
COMMENT ON VIEW sw_people.person_attribute_claim_current IS
  'Tick-aware BP03 projection of effective claims that have not been superseded by another effective claim. Independent conflicting claims remain visible.';
COMMENT ON FUNCTION sw_people.record_person_attribute_claim(
  integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text
) IS
  'Records an idempotent sourced person-attribute claim with immutable history and an explicit same-person/same-attribute supersession link.';

DO $verify$
BEGIN
  IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
      WHERE oid='sw_people.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)'::regprocedure)
     <> 'sw_people_owner'
     OR NOT has_table_privilege('sw_game_readonly','sw_people.person_attribute_claim','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_people.person_attribute_claim_current','SELECT')
     OR NOT has_function_privilege('sw_game_command',
       'sw_people.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)','EXECUTE')
     OR has_function_privilege('public',
       'sw_people.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP03 attribute claim ownership or least-privilege verification failed';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;

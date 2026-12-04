-- BP32 minimum academy-entry age gate.
-- Uses BP03's canonical birth_date claim and BP37's historical calendar date reader.
-- This is an admission gate only, not a duplicate person or full training registry.
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_training;

DO $bp32_preflight$
BEGIN
  IF to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_people.person_attribute_claim') IS NULL
     OR to_regprocedure('sw_runtime.world_date_at_tick(bigint)') IS NULL
     OR to_regclass('sw_runtime.temporal_configuration_activation') IS NULL THEN
    RAISE EXCEPTION 'BP32 academy age gate requires BP03 person/birth claims and BP37 historical calendar reader';
  END IF;
  IF to_regclass('sw_training.academy_admission_assessment') IS NOT NULL THEN
    RAISE EXCEPTION 'BP32 academy admission gate already exists; reconcile before proposal 0114';
  END IF;
END
$bp32_preflight$;

GRANT USAGE ON SCHEMA sw_training TO sw_game_command,sw_game_readonly;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('ACADEMY_ADMISSION_AGE_ASSESSED','BP32 assessed NPC/person academy admission age against the canonical calendar')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_training.academy_admission_assessment (
  assessment_ref text PRIMARY KEY CHECK(length(btrim(assessment_ref)) BETWEEN 3 AND 120),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  admission_tick bigint NOT NULL CHECK(admission_tick>=0),
  admission_date jsonb NOT NULL CHECK(jsonb_typeof(admission_date)='object'),
  birth_claim_id bigint REFERENCES sw_people.person_attribute_claim(claim_id),
  birth_date jsonb CHECK(birth_date IS NULL OR jsonb_typeof(birth_date)='object'),
  age_years integer CHECK(age_years IS NULL OR age_years>=0),
  age_limit_years smallint NOT NULL DEFAULT 35 CHECK(age_limit_years=35),
  decision_status text NOT NULL CHECK(decision_status IN
    ('admitted','rejected_age_limit','deferred_birth_date_unverified','deferred_birth_date_invalid')),
  decision_reason text NOT NULL CHECK(length(btrim(decision_reason)) BETWEEN 10 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 3 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 160),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK (
    (decision_status IN ('admitted','rejected_age_limit') AND age_years IS NOT NULL AND birth_claim_id IS NOT NULL)
    OR
    (decision_status IN ('deferred_birth_date_unverified','deferred_birth_date_invalid') AND age_years IS NULL)
  )
);
CREATE INDEX academy_admission_person_tick_idx
  ON sw_training.academy_admission_assessment(person_id,admission_tick DESC,recorded_at DESC);

CREATE FUNCTION sw_training.reject_academy_admission_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_immutable$
BEGIN
  RAISE EXCEPTION 'academy admission assessments are append-only; record a new sourced decision';
END
$bp32_immutable$;
CREATE TRIGGER academy_admission_assessment_immutable
BEFORE UPDATE OR DELETE ON sw_training.academy_admission_assessment
FOR EACH ROW EXECUTE FUNCTION sw_training.reject_academy_admission_mutation();

CREATE FUNCTION sw_training.record_academy_admission_decision(
  p_assessment_ref text,p_person_id integer,p_admission_tick bigint,
  p_source_ref text,p_actor_ref text,p_reason text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_people,sw_runtime,sw_core
AS $bp32_admission$
DECLARE
  v_tick bigint;
  v_person_state sw_people.population_state%ROWTYPE;
  v_claim sw_people.person_attribute_claim%ROWTYPE;
  v_old sw_training.academy_admission_assessment%ROWTYPE;
  v_payload jsonb;
  v_admission_date jsonb;
  v_birth_date jsonb;
  v_calendar jsonb;
  v_month_cycle jsonb;
  v_calendar_id text;
  v_calendar_version integer;
  v_epoch_year integer;
  v_cycle_years integer;
  v_birth_year integer;
  v_birth_month integer;
  v_birth_day integer;
  v_admission_year integer;
  v_admission_month integer;
  v_admission_day integer;
  v_shape jsonb;
  v_month_length integer;
  v_age integer;
  v_status text;
  v_decision_reason text;
  v_event bigint;
BEGIN
  IF p_assessment_ref IS NULL OR length(btrim(p_assessment_ref)) NOT BETWEEN 3 AND 120
     OR p_person_id IS NULL OR p_person_id<1
     OR p_admission_tick IS NULL OR p_admission_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
    RAISE EXCEPTION 'invalid BP32 academy admission assessment request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP32:ACADEMY-ADMISSION:'||p_assessment_ref,0));
  SELECT * INTO v_old FROM sw_training.academy_admission_assessment
    WHERE assessment_ref=p_assessment_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.assessment_ref,v_old.person_id,v_old.admission_tick,
      v_old.source_ref,v_old.actor_ref,v_old.idempotency_key)
     IS DISTINCT FROM
     ROW(p_assessment_ref,p_person_id,p_admission_tick,
      p_source_ref,p_actor_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'BP32 academy admission replay conflicts with original assessment';
    END IF;
    RETURN v_old.decision_status;
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_admission_tick<>v_tick THEN
    RAISE EXCEPTION 'BP32 academy admission must be assessed at the committed current tick';
  END IF;
  SELECT * INTO STRICT v_person_state FROM sw_people.population_state
    WHERE person_id=p_person_id FOR SHARE;
  IF v_person_state.life_status<>1 OR v_person_state.scope_status<>1 THEN
    RAISE EXCEPTION 'BP32 academy candidate must be a living, population-included canonical person';
  END IF;

  v_admission_date:=sw_runtime.world_date_at_tick(p_admission_tick);
  SELECT tc.payload INTO STRICT v_payload
  FROM sw_runtime.temporal_configuration_activation ta
  JOIN sw_runtime.temporal_configuration tc
    ON tc.configuration_id=ta.configuration_id
   AND tc.configuration_version=ta.configuration_version
  WHERE ta.activated_tick<=p_admission_tick
  ORDER BY ta.activated_tick DESC,ta.activation_id DESC
  LIMIT 1;
  v_calendar:=v_payload->'calendar';
  v_month_cycle:=v_calendar->'month_cycle';
  v_calendar_id:=v_calendar->>'calendar_id';
  v_calendar_version:=(v_calendar->>'version')::integer;
  v_epoch_year:=(v_calendar->>'epoch_year')::integer;
  v_cycle_years:=jsonb_array_length(v_month_cycle);
  v_admission_year:=(v_admission_date->>'year')::integer;
  v_admission_month:=(v_admission_date->>'month')::integer;
  v_admission_day:=(v_admission_date->>'day')::integer;

  SELECT * INTO v_claim
  FROM sw_people.person_attribute_claim
  WHERE person_id=p_person_id AND attribute_code='birth_date'
    AND effective_tick<=p_admission_tick
  ORDER BY effective_tick DESC,claim_id DESC
  LIMIT 1;

  IF NOT FOUND OR v_claim.claim_status<>'confirmed' OR v_claim.confidence<0.99 THEN
    v_status:='deferred_birth_date_unverified';
    v_decision_reason:='No confirmed exact canonical birth-date claim is available at the admission tick; age remains unresolved and admission is deferred.';
  ELSE
    v_birth_date:=v_claim.attribute_value;
    IF jsonb_typeof(v_birth_date) IS DISTINCT FROM 'object'
       OR v_birth_date->>'calendar_id' IS DISTINCT FROM v_calendar_id
       OR jsonb_typeof(v_birth_date->'calendar_version') IS DISTINCT FROM 'number'
       OR (v_birth_date->>'calendar_version') IS DISTINCT FROM v_calendar_version::text
       OR jsonb_typeof(v_birth_date->'year') IS DISTINCT FROM 'number'
       OR jsonb_typeof(v_birth_date->'month') IS DISTINCT FROM 'number'
       OR jsonb_typeof(v_birth_date->'day') IS DISTINCT FROM 'number'
       OR (v_birth_date->>'year')::numeric NOT BETWEEN -2147483648 AND 2147483647
       OR trunc((v_birth_date->>'year')::numeric)<>(v_birth_date->>'year')::numeric
       OR (v_birth_date->>'month')::numeric NOT BETWEEN 1 AND 12
       OR trunc((v_birth_date->>'month')::numeric)<>(v_birth_date->>'month')::numeric
       OR (v_birth_date->>'day')::numeric NOT BETWEEN 1 AND 31
       OR trunc((v_birth_date->>'day')::numeric)<>(v_birth_date->>'day')::numeric THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

       OR coalesce(v_birth_date->>'month','') !~ '^[0-9]+$'
       OR coalesce(v_birth_date->>'day','') !~ '^[0-9]+$' THEN
      v_status:='deferred_birth_date_invalid';
      v_decision_reason:='The confirmed birth-date claim is malformed or does not use the calendar version active at admission; admission is deferred rather than inferred.';
    ELSE
      v_birth_year:=(v_birth_date->>'year')::integer;
      v_birth_month:=(v_birth_date->>'month')::integer;
      v_birth_day:=(v_birth_date->>'day')::integer;
      v_shape:=v_month_cycle->(((v_birth_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years);
      IF v_birth_month<1 OR v_birth_month>jsonb_array_length(v_shape) THEN
        v_status:='deferred_birth_date_invalid';
        v_decision_reason:='The confirmed birth-date month is outside the active BP37 calendar; admission is deferred.';
      ELSE
        v_month_length:=((v_shape->(v_birth_month-1))#>>'{}')::integer;
        IF v_birth_day<1 OR v_birth_day>v_month_length
           OR (v_birth_year,v_birth_month,v_birth_day)>(v_admission_year,v_admission_month,v_admission_day) THEN
          v_status:='deferred_birth_date_invalid';
          v_decision_reason:='The confirmed birth date is invalid or later than the admission date; admission is deferred.';
        ELSE
          v_age:=v_admission_year-v_birth_year-
            CASE WHEN (v_admission_month,v_admission_day)<(v_birth_month,v_birth_day) THEN 1 ELSE 0 END;
          IF v_age>35 THEN
            v_status:='rejected_age_limit';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission; the maximum permitted entry age is 35.';
          ELSE
            v_status:='admitted';
            v_decision_reason:='Confirmed BP03 birth-date evidence gives age '||v_age||
              ' at academy admission, within the maximum permitted entry age of 35.';
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('assessment_ref',p_assessment_ref,'admission_tick',p_admission_tick,
      'admission_date',v_admission_date,'birth_claim_id',v_claim.claim_id,
      'birth_date',v_birth_date,'age_years',v_age,'age_limit_years',35,
      'decision_status',v_status,'actor_ref',p_actor_ref,'reason',p_reason),
    'BP32:ACADEMY-ADMISSION:'||p_idempotency_key
  FROM sw_core.event_type WHERE event_code='ACADEMY_ADMISSION_AGE_ASSESSED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP32 academy admission event type is missing'; END IF;

  INSERT INTO sw_training.academy_admission_assessment(
    assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,birth_date,
    age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref,idempotency_key,event_id
  ) VALUES(
    p_assessment_ref,p_person_id,p_admission_tick,v_admission_date,v_claim.claim_id,v_birth_date,
    v_age,35,v_status,v_decision_reason,p_source_ref,p_actor_ref,p_idempotency_key,v_event
  );
  RETURN v_status;
END
$bp32_admission$;

CREATE FUNCTION sw_training.require_admitted_academy_candidate(p_assessment_ref text)
RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_training
AS $bp32_require$
DECLARE v_person integer;
BEGIN
  SELECT person_id INTO v_person
  FROM sw_training.academy_admission_assessment
  WHERE assessment_ref=p_assessment_ref AND decision_status='admitted';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP32 academy admission gate denied: candidate is not admitted';
  END IF;
  RETURN v_person;
END
$bp32_require$;

CREATE VIEW sw_training.academy_admission_assessment_read
WITH (security_barrier=true)
AS
SELECT assessment_ref,person_id,admission_tick,admission_date,birth_claim_id,
  birth_date,age_years,age_limit_years,decision_status,decision_reason,source_ref,actor_ref
FROM sw_training.academy_admission_assessment;

REVOKE ALL ON TABLE sw_training.academy_admission_assessment
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.reject_academy_admission_mutation()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.require_admitted_academy_candidate(text)
  TO sw_game_command;
GRANT SELECT ON sw_training.academy_admission_assessment_read TO sw_game_readonly;

COMMIT;

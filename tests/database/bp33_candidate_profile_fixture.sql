-- Minimal BP03 candidate-evidence source port for the BP33 disposable hiring test.
-- This fixture is test-only; it does not replace BP03 owner migrations or production schema.
BEGIN;
SET ROLE sw_people_owner;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS last_event_id bigint NOT NULL DEFAULT 1;

CREATE TABLE sw_people.population_state (
  person_id integer PRIMARY KEY REFERENCES sw_people.person(person_id),
  life_status smallint NOT NULL CHECK (life_status IN (1,2))
);

CREATE TABLE sw_people.person_attribute_claim (
  claim_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  attribute_code text NOT NULL,
  attribute_value jsonb NOT NULL,
  claim_status text NOT NULL,
  confidence numeric(5,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  source_event_id bigint NOT NULL,
  supersedes_claim_id bigint REFERENCES sw_people.person_attribute_claim(claim_id),
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  reason text NOT NULL
);

CREATE VIEW sw_people.person_attribute_claim_current AS
SELECT c.person_id,c.attribute_code,c.attribute_value,c.claim_status,
       c.confidence,c.effective_tick,c.claim_id
FROM sw_people.person_attribute_claim c;

CREATE FUNCTION sw_people.record_person_attribute_claim(
  p_person_id integer,p_attribute_code text,p_attribute_value jsonb,
  p_claim_status text,p_confidence numeric,p_effective_tick bigint,
  p_source_event_id bigint,p_supersedes_claim_id bigint,p_source_ref text,
  p_actor_ref text,p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $claim$
DECLARE v_id bigint;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM sw_people.person WHERE person_id=p_person_id)
     OR p_attribute_code NOT IN ('occupation_ref','skill_ref')
     OR p_attribute_value IS NULL
     OR p_claim_status NOT IN ('confirmed','reported','estimated','disputed')
     OR p_confidence NOT BETWEEN 0 AND 1
     OR p_effective_tick < 0 OR p_source_event_id <= 0
     OR length(btrim(coalesce(p_source_ref,'')))=0
     OR length(btrim(coalesce(p_actor_ref,'')))=0
     OR length(btrim(coalesce(p_reason,'')))=0 THEN
    RAISE EXCEPTION 'invalid disposable BP03 candidate claim';
  END IF;
  SELECT claim_id INTO v_id FROM sw_people.person_attribute_claim
  WHERE source_ref=p_source_ref;
  IF FOUND THEN RETURN v_id; END IF;
  INSERT INTO sw_people.person_attribute_claim(
    person_id,attribute_code,attribute_value,claim_status,confidence,
    effective_tick,source_event_id,supersedes_claim_id,source_ref,actor_ref,reason
  ) VALUES (
    p_person_id,p_attribute_code,p_attribute_value,p_claim_status,p_confidence,
    p_effective_tick,p_source_event_id,p_supersedes_claim_id,p_source_ref,p_actor_ref,p_reason
  ) RETURNING claim_id INTO v_id;
  RETURN v_id;
END
$claim$;

CREATE FUNCTION sw_people.record_person_death(
  p_person_id integer,p_idempotency_key text,p_actor_ref text,p_reason text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $death$
BEGIN
  UPDATE sw_people.population_state SET life_status=2
  WHERE person_id=p_person_id AND life_status=1;
  RETURN 0;
END
$death$;

GRANT SELECT ON sw_people.population_state,sw_people.person_attribute_claim,
  sw_people.person_attribute_claim_current TO sw_hr_owner,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_attribute_claim(
  integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text
) TO sw_hr_owner,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_death(integer,text,text,text)
  TO sw_hr_owner,sw_game_command;
RESET ROLE;
COMMIT;

-- Test-only BP03 population prerequisites for BP33 hiring integration.
-- BP03 migration 0008 owns the real append-only claim table, writer and current view.
BEGIN;

SET ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('PERSON_CREATED','A canonical BP03 person was created in the disposable fixture')
ON CONFLICT(event_code) DO NOTHING;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type TO sw_people_owner;
GRANT INSERT,SELECT,REFERENCES ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
RESET ROLE;

SET ROLE sw_people_owner;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS last_event_id bigint;

CREATE TABLE sw_people.population_state (
  person_id integer PRIMARY KEY REFERENCES sw_people.person(person_id),
  life_status smallint NOT NULL CHECK (life_status IN (1,2))
);
CREATE TABLE sw_people.person_residence_current (
  person_id integer PRIMARY KEY REFERENCES sw_people.person(person_id),
  allocation_ref text NOT NULL UNIQUE
);

CREATE OR REPLACE FUNCTION sw_people.create_person(
  p_first_name text,p_last_name text,p_idempotency_key text,p_actor_ref text,p_reason text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_core
AS $create$
DECLARE
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  IF length(btrim(coalesce(p_first_name,'')))=0
     OR length(btrim(coalesce(p_last_name,'')))=0
     OR length(btrim(coalesce(p_idempotency_key,'')))<8
     OR length(btrim(coalesce(p_actor_ref,'')))=0
     OR length(btrim(coalesce(p_reason,'')))<10 THEN
    RAISE EXCEPTION 'invalid disposable BP03 person request';
  END IF;
  SELECT person_id INTO v_person_id FROM sw_people.person
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN RETURN v_person_id; END IF;

  SELECT COALESCE(MAX(person_id),1000)+1 INTO v_person_id FROM sw_people.person;
  INSERT INTO sw_people.person(person_id,first_name,last_name,idempotency_key,actor_ref,reason)
  VALUES(v_person_id,p_first_name,p_last_name,p_idempotency_key,p_actor_ref,p_reason);
  INSERT INTO sw_people.population_state(person_id,life_status) VALUES(v_person_id,1);

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),0,'person',v_person_id::text,
    p_idempotency_key,jsonb_build_object('actor_ref',p_actor_ref,'reason',p_reason),
    'bp33:fixture:person:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;
  UPDATE sw_people.person SET last_event_id=v_event_id WHERE person_id=v_person_id;
  RETURN v_person_id;
END
$create$;

CREATE FUNCTION sw_people.record_person_death(
  p_person_id integer,p_idempotency_key text,p_actor_ref text,p_reason text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $death$
DECLARE v_count integer;
BEGIN
  IF p_person_id<=0 OR length(btrim(coalesce(p_idempotency_key,'')))<8
     OR length(btrim(coalesce(p_actor_ref,'')))=0
     OR length(btrim(coalesce(p_reason,'')))<10 THEN
    RAISE EXCEPTION 'invalid disposable BP03 death request';
  END IF;
  UPDATE sw_people.population_state SET life_status=2
  WHERE person_id=p_person_id AND life_status=1;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  RETURN v_count;
END
$death$;

GRANT SELECT ON sw_people.population_state,sw_people.person_residence_current TO sw_hr_owner,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.record_person_death(integer,text,text,text)
  TO sw_hr_owner,sw_game_command;
RESET ROLE;
COMMIT;

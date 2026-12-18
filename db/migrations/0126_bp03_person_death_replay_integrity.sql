-- Saltwater migration 0126: enforce exact idempotency for person-death lifecycle replay.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL
     OR to_regclass('sw_bp03.person_lifecycle') IS NULL
     OR to_regclass('sw_bp03.person_qualification') IS NULL
     OR to_regclass('sw_bp03.population_counter') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL
     OR to_regprocedure('sw_bp03.record_person_death(integer,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP03 death replay hardening requires migration 0124 and shared event contracts';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION sw_bp03.record_person_death(
 p_person_id integer,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE
 x sw_bp03.person_lifecycle%ROWTYPE;
 q sw_bp03.person_qualification%ROWTYPE;
 v_tick bigint;
 v_event bigint;
 v_counter integer;
 v_last_source_ref text;
 v_last_attributes jsonb;
BEGIN
 IF p_person_id IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person and bounded death provenance are required';
 END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:PERSON-LIFECYCLE:'||p_person_id,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;

 SELECT * INTO x FROM sw_bp03.person_lifecycle WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'person lifecycle record missing'; END IF;

 IF x.life_status=2 THEN
  SELECT source_ref,attributes INTO v_last_source_ref,v_last_attributes
  FROM sw_core.simulation_event WHERE event_id=x.last_event_id;
  IF NOT FOUND
    OR v_last_source_ref IS DISTINCT FROM p_source_ref
    OR v_last_attributes->>'operation' IS DISTINCT FROM 'person_deceased'
    OR v_last_attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
    OR v_last_attributes->>'reason' IS DISTINCT FROM p_reason THEN
    RAISE EXCEPTION 'person is already deceased; replay provenance conflicts with the recorded death';
  END IF;
  RETURN (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true);
 END IF;

 SELECT * INTO q FROM sw_bp03.person_qualification WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'person qualification record missing'; END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.household_membership
   WHERE person_id=p_person_id AND membership_status='current') THEN
  RAISE EXCEPTION 'end current household membership before recording death';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.person_residence
   WHERE person_id=p_person_id AND residence_status='current') THEN
  RAISE EXCEPTION 'end current residence before recording death';
 END IF;

 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','person_deceased','actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:PERSON-DEATH:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_LIFECYCLE_CHANGED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'PERSON_LIFECYCLE_CHANGED event type missing'; END IF;

 UPDATE sw_bp03.person_qualification
 SET usual_resident=false,physically_present=false,active_police_service=false,
     effective_tick=v_tick,last_event_id=v_event
 WHERE person_id=p_person_id;
 UPDATE sw_bp03.person_lifecycle
 SET life_status=2,effective_tick=v_tick,last_event_id=v_event
 WHERE person_id=p_person_id;

 SELECT living_included INTO v_counter
 FROM sw_bp03.population_counter WHERE singleton=true;
 RETURN v_counter;
END
$fn$;

REVOKE ALL ON FUNCTION sw_bp03.record_person_death(integer,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_death(integer,text,text,text)
 TO sw_game_command;

COMMIT;

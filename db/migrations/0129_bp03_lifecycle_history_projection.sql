-- Saltwater migration 0129: preserve canonical BP03 lifecycle and historical inclusion projections.
-- Runs after identity transfer (0119) and the native lifecycle writers (0124/0126).
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL
     OR to_regclass('sw_bp03.person_lifecycle') IS NULL
     OR to_regclass('sw_bp03.person_qualification') IS NULL
     OR to_regclass('sw_bp03.population_qualification_event') IS NULL THEN
    RAISE EXCEPTION 'BP03 lifecycle history requires canonical person, lifecycle and qualification tables';
  END IF;
  IF to_regclass('sw_bp03.person_lifecycle_event') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 lifecycle history table already exists; refusing an ambiguous second install';
  END IF;
END
$preflight$;

CREATE TABLE sw_bp03.person_lifecycle_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  old_life_status smallint CHECK(old_life_status IS NULL OR old_life_status IN (1,2)),
  new_life_status smallint NOT NULL CHECK(new_life_status IN (1,2)),
  old_scope_status smallint CHECK(old_scope_status IS NULL OR old_scope_status IN (0,1,2)),
  new_scope_status smallint CHECK(new_scope_status IS NULL OR new_scope_status IN (0,1,2)),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX person_lifecycle_event_person_tick
  ON sw_bp03.person_lifecycle_event(person_id,effective_tick DESC,event_id DESC);
CREATE TRIGGER person_lifecycle_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_lifecycle_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();

DO $backfill$
DECLARE source_count bigint; target_count bigint;
BEGIN
  IF to_regclass('sw_people.population_history') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_people.population_history' INTO source_count;
    INSERT INTO sw_bp03.person_lifecycle_event
      (event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at)
    SELECT event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at
    FROM sw_people.population_history
    ORDER BY effective_tick,event_id;
    SELECT count(*) INTO target_count FROM sw_bp03.person_lifecycle_event;
    IF target_count<>source_count THEN
      RAISE EXCEPTION 'BP03 lifecycle history transfer mismatch: source %, target %',
        source_count,target_count;
    END IF;
  END IF;
END
$backfill$;

CREATE OR REPLACE FUNCTION sw_bp03.person_population_state_at_tick(
 p_person_id integer,p_world_tick bigint
) RETURNS TABLE(person_id integer,life_status smallint,scope_status smallint,effective_tick bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03
AS $fn$
BEGIN
 IF p_person_id IS NULL OR p_person_id<1 OR p_world_tick IS NULL OR p_world_tick<0 THEN
  RAISE EXCEPTION 'historical BP03 population lookup requires a positive person ID and non-negative tick';
 END IF;
 RETURN QUERY
 SELECT p_person_id,l.new_life_status,
   CASE
     WHEN (q.effective_tick,q.event_id)>(l.effective_tick,l.event_id)
       THEN CASE WHEN q.new_usual_resident OR q.new_physically_present OR q.new_active_police_service
                 THEN 1::smallint ELSE 0::smallint END
     ELSE COALESCE(l.new_scope_status,
       CASE WHEN q.new_usual_resident OR q.new_physically_present OR q.new_active_police_service
            THEN 1::smallint ELSE 0::smallint END)
   END,
   GREATEST(l.effective_tick,q.effective_tick)
 FROM LATERAL (
   SELECT e.new_life_status,e.new_scope_status,e.effective_tick,e.event_id
   FROM sw_bp03.person_lifecycle_event e
   WHERE e.person_id=p_person_id AND e.effective_tick<=p_world_tick
   ORDER BY e.effective_tick DESC,e.event_id DESC LIMIT 1
 ) l
 CROSS JOIN LATERAL (
   SELECT e.new_usual_resident,e.new_physically_present,e.new_active_police_service,
          e.effective_tick,e.event_id
   FROM sw_bp03.population_qualification_event e
   WHERE e.person_id=p_person_id AND e.effective_tick<=p_world_tick
   ORDER BY e.effective_tick DESC,e.event_id DESC LIMIT 1
 ) q;
END
$fn$;

REVOKE ALL ON FUNCTION sw_bp03.person_population_state_at_tick(integer,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.person_population_state_at_tick(integer,bigint)
 TO sw_game_command;

CREATE OR REPLACE FUNCTION sw_bp03.create_person(
 p_given_name text,p_family_name text,p_source_ref text,p_actor_ref text,p_reason text,
 p_middle_name text DEFAULT NULL
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core,sw_names
AS $fn$
DECLARE v_id integer; v_tick bigint; v_event bigint; v_pop_event bigint;
 x sw_bp03.person%ROWTYPE; v_display text; v_name_key text; v_name_id bigint; v_name_existing sw_names.name_reservation%ROWTYPE;
BEGIN
 IF p_given_name IS NULL OR length(btrim(p_given_name)) NOT BETWEEN 1 AND 100
  OR p_family_name IS NULL OR length(btrim(p_family_name)) NOT BETWEEN 1 AND 100
  OR (p_middle_name IS NOT NULL AND length(btrim(p_middle_name)) NOT BETWEEN 1 AND 100)
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'given/family names and bounded source, actor and reason are required';
 END IF;
 v_display:=concat_ws(' ',btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name));
 IF length(v_display)>200 THEN RAISE EXCEPTION 'canonical name exceeds 200 characters'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:PERSON:'||p_source_ref,0));
 SELECT * INTO x FROM sw_bp03.person WHERE source_ref=p_source_ref FOR UPDATE;
 IF FOUND THEN
  IF ROW(x.given_name,x.middle_name,x.family_name) IS DISTINCT FROM
   ROW(btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name))
   THEN RAISE EXCEPTION 'person source replay conflicts with original identity'; END IF;
  RETURN x.person_id;
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_source_ref,
  jsonb_build_object('operation','canonical_person_created','actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:PERSON_CREATE:'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_CREATED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'PERSON_CREATED event type missing'; END IF;
 INSERT INTO sw_bp03.person(given_name,middle_name,family_name,created_tick,source_ref,last_event_id)
 VALUES(btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name),v_tick,p_source_ref,v_event)
 RETURNING person_id INTO v_id;
 v_name_key:=sw_names.normalize_name(v_display);
 SELECT * INTO v_name_existing FROM sw_names.name_reservation
  WHERE normalized_key=v_name_key AND namespace_slot='GLOBAL';
 IF FOUND THEN
  IF v_name_existing.entity_type<>'PERSON' OR v_name_existing.entity_id<>v_id
   OR v_name_existing.name_form<>'canonical' THEN
   RAISE EXCEPTION 'canonical name is already permanently reserved: %',v_display;
  END IF;
  v_name_id:=v_name_existing.reservation_id;
 ELSE
  INSERT INTO sw_names.name_reservation(entity_type,entity_id,name_form,display_name,
   normalized_key,namespace_slot,source_ref,actor_ref,reason,generation_batch_id)
  VALUES('PERSON',v_id,'canonical',v_display,v_name_key,'GLOBAL',p_source_ref,p_actor_ref,p_reason,
   NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint)
  RETURNING reservation_id INTO v_name_id;
  INSERT INTO sw_names.name_event(reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
  VALUES(v_name_id,'reserved',v_tick,p_source_ref,p_actor_ref,p_reason),
        (v_name_id,'activated',v_tick,p_source_ref,p_actor_ref,p_reason);
 END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',v_id,p_source_ref||':initial-state',
  jsonb_build_object('life_status',1,'usual_resident',false,'physically_present',false,'active_police_service',false),
  'SW-BP03:PERSON_INITIAL:'||v_id
 FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_pop_event;
 IF v_pop_event IS NULL THEN RAISE EXCEPTION 'PERSON_LIFECYCLE_CHANGED event type missing'; END IF;
 INSERT INTO sw_bp03.person_lifecycle(person_id,life_status,effective_tick,last_event_id)
 VALUES(v_id,1,v_tick,v_pop_event);
 INSERT INTO sw_bp03.person_qualification(person_id,usual_resident,physically_present,
  active_police_service,effective_tick,last_event_id)
 VALUES(v_id,false,false,false,v_tick,v_pop_event);
 INSERT INTO sw_bp03.person_lifecycle_event
  (event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick)
 VALUES(v_pop_event,v_id,NULL,1,NULL,0,v_tick);
 INSERT INTO sw_bp03.population_qualification_event
  (event_id,person_id,old_usual_resident,new_usual_resident,
   old_physically_present,new_physically_present,
   old_active_police_service,new_active_police_service,effective_tick)
 VALUES(v_pop_event,v_id,false,false,false,false,false,false,v_tick);
 RETURN v_id;
END
$fn$;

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

 INSERT INTO sw_bp03.person_lifecycle_event
  (event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick)
 VALUES(v_event,p_person_id,x.life_status,2,
   CASE WHEN q.usual_resident OR q.physically_present OR q.active_police_service THEN 1 ELSE 0 END,
   0,v_tick);
 INSERT INTO sw_bp03.population_qualification_event
  (event_id,person_id,old_usual_resident,new_usual_resident,
   old_physically_present,new_physically_present,
   old_active_police_service,new_active_police_service,effective_tick)
 VALUES(v_event,p_person_id,q.usual_resident,false,
   q.physically_present,false,q.active_police_service,false,v_tick);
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

COMMENT ON TABLE sw_bp03.person_lifecycle_event IS
 'Append-only canonical BP03 life-status history; imported from legacy population_history and extended by native lifecycle writers.';
COMMENT ON FUNCTION sw_bp03.person_population_state_at_tick(integer,bigint) IS
 'Historical BP03 life and inclusion projection at a world tick, reconstructed from append-only lifecycle and qualification events. Missing history fails closed.';

COMMIT;

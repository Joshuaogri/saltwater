-- Saltwater migration 0130: preserve canonical person profile snapshots and history.
-- The legacy profile history currently contains one initial snapshot for every existing person.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL
     OR to_regclass('sw_bp03.person_lifecycle_event') IS NULL THEN
    RAISE EXCEPTION 'BP03 profile history requires canonical person and lifecycle history';
  END IF;
  IF to_regclass('sw_bp03.person_profile_event') IS NOT NULL THEN
    RAISE EXCEPTION 'BP03 profile event table already exists; refusing a second install';
  END IF;
END
$preflight$;

CREATE TABLE sw_bp03.person_profile_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  old_given_name text,
  new_given_name text,
  old_middle_name text,
  new_middle_name text,
  old_family_name text,
  new_family_name text,
  old_source_ref text,
  new_source_ref text,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX person_profile_event_person_tick
 ON sw_bp03.person_profile_event(person_id,effective_tick DESC,event_id DESC);
CREATE TRIGGER person_profile_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_profile_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();

DO $backfill$
DECLARE source_count bigint; target_count bigint;
BEGIN
 IF to_regclass('sw_people.profile_history') IS NOT NULL THEN
  EXECUTE 'SELECT count(*) FROM sw_people.profile_history' INTO source_count;
  INSERT INTO sw_bp03.person_profile_event
   (event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,
    old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at)
  SELECT event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,
    old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at
  FROM sw_people.profile_history ORDER BY effective_tick,event_id;
  SELECT count(*) INTO target_count FROM sw_bp03.person_profile_event;
  IF target_count<>source_count THEN
   RAISE EXCEPTION 'BP03 profile history transfer mismatch: source %, target %',
     source_count,target_count;
  END IF;
 END IF;
END
$backfill$;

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
 INSERT INTO sw_bp03.person_profile_event
  (event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,
   old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick)
 VALUES(v_event,v_id,NULL,btrim(p_given_name),NULL,NULLIF(btrim(p_middle_name),''),
   NULL,btrim(p_family_name),NULL,p_source_ref,v_tick);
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

COMMENT ON TABLE sw_bp03.person_profile_event IS
 'Append-only canonical BP03 person profile snapshots and changes, transferred from legacy profile_history.';

COMMIT;

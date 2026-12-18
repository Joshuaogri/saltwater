-- BP03 native canonical person creation and lifecycle writers.
BEGIN;
INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PERSON_CREATED','A canonical person identity was created in BP03'),
 ('PERSON_LIFECYCLE_CHANGED','A canonical person lifecycle state changed')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_bp03.create_person(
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
 RETURN v_id;
END
$fn$;

CREATE FUNCTION sw_bp03.record_person_death(
 p_person_id integer,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE x sw_bp03.person_lifecycle%ROWTYPE; q sw_bp03.person_qualification%ROWTYPE;
 v_tick bigint; v_event bigint; v_counter integer;
BEGIN
 IF p_person_id IS NULL OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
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
  RETURN (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true);
 END IF;
 SELECT * INTO q FROM sw_bp03.person_qualification WHERE person_id=p_person_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM sw_bp03.household_membership WHERE person_id=p_person_id AND membership_status='current')
  THEN RAISE EXCEPTION 'end current household membership before recording death'; END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.person_residence WHERE person_id=p_person_id AND residence_status='current')
  THEN RAISE EXCEPTION 'end current residence before recording death'; END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','person_deceased','actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:PERSON-DEATH:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_LIFECYCLE_CHANGED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'PERSON_LIFECYCLE_CHANGED event type missing'; END IF;
 UPDATE sw_bp03.person_qualification SET usual_resident=false,physically_present=false,
  active_police_service=false,effective_tick=v_tick,last_event_id=v_event
 WHERE person_id=p_person_id;
 UPDATE sw_bp03.person_lifecycle SET life_status=2,effective_tick=v_tick,last_event_id=v_event
 WHERE person_id=p_person_id;
 SELECT living_included INTO v_counter FROM sw_bp03.population_counter WHERE singleton=true;
 RETURN v_counter;
END
$fn$;

REVOKE ALL ON FUNCTION sw_bp03.create_person(text,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.record_person_death(integer,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.create_person(text,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_death(integer,text,text,text) TO sw_game_command;
COMMIT;
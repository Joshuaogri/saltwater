-- Saltwater migration 0120: BP03-native population and residence command API.
-- All writes stay inside sw_bp03; legacy sw_people domain writers are not called.
BEGIN;

CREATE FUNCTION sw_bp03.set_population_qualifications(
 p_person_id integer,
 p_usual_resident boolean,
 p_physically_present boolean,
 p_active_police_service boolean,
 p_source_ref text,
 p_actor_ref text,
 p_reason text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE
 v_q sw_bp03.person_qualification%ROWTYPE;
 v_life sw_bp03.person_lifecycle%ROWTYPE;
 v_tick bigint;
 v_event_id bigint;
 v_key text;
 v_count integer;
 v_old_included integer;
 v_new_included integer;
BEGIN
 IF p_person_id IS NULL OR p_usual_resident IS NULL OR p_physically_present IS NULL
  OR p_active_police_service IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person, qualification values and bounded provenance are required';
 END IF;
 v_key:='SW-BP03:POPQUAL:'||p_person_id||':'||p_source_ref;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_key,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical BP03 person does not exist'; END IF;
 SELECT * INTO v_life FROM sw_bp03.person_lifecycle WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP03 lifecycle record is missing'; END IF;
 SELECT * INTO v_q FROM sw_bp03.person_qualification WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP03 qualification record is missing'; END IF;
 IF v_life.life_status=2 AND (p_usual_resident OR p_physically_present OR p_active_police_service) THEN
  RAISE EXCEPTION 'deceased people cannot receive living-population qualifications';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=v_key) THEN
  IF ROW(v_q.usual_resident,v_q.physically_present,v_q.active_police_service)
    IS DISTINCT FROM ROW(p_usual_resident,p_physically_present,p_active_police_service) THEN
    RAISE EXCEPTION 'population qualification replay conflicts with original values';
  END IF;
  RETURN (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true);
 END IF;
 IF ROW(v_q.usual_resident,v_q.physically_present,v_q.active_police_service)
    IS NOT DISTINCT FROM ROW(p_usual_resident,p_physically_present,p_active_police_service) THEN
  RETURN (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true);
 END IF;
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT et.event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','population_qualification_changed',
   'usual_resident',p_usual_resident,'physically_present',p_physically_present,
   'active_police_service',p_active_police_service,'actor_ref',p_actor_ref,'reason',p_reason),v_key
 FROM sw_core.event_type et WHERE et.event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 v_old_included:=CASE WHEN v_life.life_status=1 AND
  (v_q.usual_resident OR v_q.physically_present OR v_q.active_police_service) THEN 1 ELSE 0 END;
 v_new_included:=CASE WHEN v_life.life_status=1 AND
  (p_usual_resident OR p_physically_present OR p_active_police_service) THEN 1 ELSE 0 END;
 UPDATE sw_bp03.person_qualification SET usual_resident=p_usual_resident,
  physically_present=p_physically_present,active_police_service=p_active_police_service,
  effective_tick=v_tick,last_event_id=v_event_id WHERE person_id=p_person_id;
 INSERT INTO sw_bp03.population_qualification_event(
  event_id,person_id,old_usual_resident,new_usual_resident,
  old_physically_present,new_physically_present,
  old_active_police_service,new_active_police_service,effective_tick)
 VALUES(v_event_id,p_person_id,v_q.usual_resident,p_usual_resident,
  v_q.physically_present,p_physically_present,
  v_q.active_police_service,p_active_police_service,v_tick);
 UPDATE sw_bp03.population_counter
 SET living_included=living_included-v_old_included+v_new_included,updated_at=transaction_timestamp()
 WHERE singleton=true RETURNING living_included INTO v_count;
 IF NOT FOUND OR v_count<0 THEN RAISE EXCEPTION 'BP03 population counter singleton is missing or invalid'; END IF;
 RETURN v_count;
END
$fn$;

CREATE FUNCTION sw_bp03.set_person_residence(
 p_person_id integer,
 p_address_source_id text,
 p_residence_kind text,
 p_source_ref text,
 p_actor_ref text,
 p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_geo,sw_runtime,sw_core
AS $fn$
DECLARE
 v_life sw_bp03.person_lifecycle%ROWTYPE;
 v_old sw_bp03.person_residence%ROWTYPE;
 v_existing sw_bp03.person_residence%ROWTYPE;
 v_tick bigint;
 v_event_id bigint;
 v_residence_id bigint;
 v_event_kind text;
BEGIN
 IF p_person_id IS NULL OR p_address_source_id IS NULL OR btrim(p_address_source_id)=''
  OR p_residence_kind NOT IN ('permanent','temporary','institutional')
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person, active BP02 address, residence kind and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:RESIDENCE:'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical BP03 person does not exist'; END IF;
 SELECT * INTO v_life FROM sw_bp03.person_lifecycle WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND OR v_life.life_status<>1 THEN RAISE EXCEPTION 'only living BP03 people can receive a residence'; END IF;
 PERFORM 1 FROM sw_geo.bp02_address WHERE source_id=p_address_source_id
  AND operational_status='ACTIVE_IN_GAME' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'residence address is not an active BP02 gameplay address'; END IF;
 SELECT * INTO v_existing FROM sw_bp03.person_residence WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(v_existing.person_id,v_existing.address_source_id,v_existing.residence_kind)
    IS DISTINCT FROM ROW(p_person_id,p_address_source_id,p_residence_kind) THEN
   RAISE EXCEPTION 'residence source_ref replay conflicts with its original assignment';
  END IF;
  RETURN v_existing.residence_id;
 END IF;
 SELECT * INTO v_old FROM sw_bp03.person_residence
 WHERE person_id=p_person_id AND residence_status='current' FOR UPDATE;
 IF FOUND AND v_old.address_source_id=p_address_source_id
  AND v_old.residence_kind=p_residence_kind THEN RETURN v_old.residence_id; END IF;
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
 v_event_kind:=CASE WHEN v_old.residence_id IS NULL THEN 'residence_assigned' ELSE 'residence_changed' END;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT et.event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation',v_event_kind,'address_source_id',p_address_source_id,
   'residence_kind',p_residence_kind,'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:RESIDENCE:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type et WHERE et.event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 IF v_old.residence_id IS NOT NULL THEN
  UPDATE sw_bp03.person_residence SET residence_status='ended',
   effective_to_tick=GREATEST(v_tick,v_old.effective_from_tick)
  WHERE residence_id=v_old.residence_id;
 END IF;
 INSERT INTO sw_bp03.person_residence(person_id,address_source_id,residence_kind,
  effective_from_tick,source_ref,last_event_id)
 VALUES(p_person_id,p_address_source_id,p_residence_kind,v_tick,p_source_ref,v_event_id)
 RETURNING residence_id INTO v_residence_id;
 INSERT INTO sw_bp03.residence_event(event_id,person_id,event_kind,
  prior_address_source_id,new_address_source_id,prior_residence_kind,new_residence_kind,
  effective_tick,actor_ref,reason)
 VALUES(v_event_id,p_person_id,v_event_kind,v_old.address_source_id,p_address_source_id,
  v_old.residence_kind,p_residence_kind,v_tick,p_actor_ref,p_reason);
 PERFORM sw_bp03.set_population_qualifications(p_person_id,true,
  (SELECT physically_present FROM sw_bp03.person_qualification WHERE person_id=p_person_id),
  (SELECT active_police_service FROM sw_bp03.person_qualification WHERE person_id=p_person_id),
  'BP03:RESIDENCE-POPULATION:'||v_event_id,p_actor_ref,p_reason);
 RETURN v_residence_id;
END
$fn$;

CREATE FUNCTION sw_bp03.end_person_residence(
 p_person_id integer,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE
 v_old sw_bp03.person_residence%ROWTYPE;
 v_tick bigint;
 v_event_id bigint;
 v_count integer;
BEGIN
 IF p_person_id IS NULL OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:RESIDENCE-END:'||p_person_id||':'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical BP03 person does not exist'; END IF;
 SELECT * INTO v_old FROM sw_bp03.person_residence
 WHERE person_id=p_person_id AND residence_status='current' FOR UPDATE;
 IF NOT FOUND THEN
  RETURN (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true);
 END IF;
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT et.event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','residence_ended','address_source_id',v_old.address_source_id,
   'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:RESIDENCE-END:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type et WHERE et.event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 UPDATE sw_bp03.person_residence SET residence_status='ended',
  effective_to_tick=GREATEST(v_tick,v_old.effective_from_tick)
 WHERE residence_id=v_old.residence_id;
 INSERT INTO sw_bp03.residence_event(event_id,person_id,event_kind,
  prior_address_source_id,prior_residence_kind,effective_tick,actor_ref,reason)
 VALUES(v_event_id,p_person_id,'residence_ended',v_old.address_source_id,
  v_old.residence_kind,v_tick,p_actor_ref,p_reason);
 PERFORM sw_bp03.set_population_qualifications(p_person_id,false,
  (SELECT physically_present FROM sw_bp03.person_qualification WHERE person_id=p_person_id),
  (SELECT active_police_service FROM sw_bp03.person_qualification WHERE person_id=p_person_id),
  'BP03:RESIDENCE-END-POPULATION:'||v_event_id,p_actor_ref,p_reason);
 SELECT living_included INTO v_count FROM sw_bp03.population_counter WHERE singleton=true;
 RETURN v_count;
END
$fn$;

REVOKE ALL ON FUNCTION sw_bp03.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.set_person_residence(integer,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.end_person_residence(integer,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.set_person_residence(integer,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.end_person_residence(integer,text,text,text) TO sw_game_command;

COMMIT;

-- BP03 canonical person identity and distinct population-qualification foundation.
-- No residents or police are seeded by this schema migration.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
CREATE ROLE sw_people_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_people_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;
RESET ROLE;

CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;

SET LOCAL ROLE sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT REFERENCES ON sw_core.simulation_event TO sw_people_owner;
RESET ROLE;
SET LOCAL ROLE sw_people_owner;
CREATE TABLE sw_people.person (
  person_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  given_name text,
  middle_name text,
  family_name text,
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  source_ref text,
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(given_name IS NULL OR length(btrim(given_name)) BETWEEN 1 AND 100),
  CHECK(middle_name IS NULL OR length(btrim(middle_name)) BETWEEN 1 AND 100),
  CHECK(family_name IS NULL OR length(btrim(family_name)) BETWEEN 1 AND 100),
  CHECK(source_ref IS NULL OR length(btrim(source_ref)) BETWEEN 1 AND 200)
);
CREATE UNIQUE INDEX person_source_ref_uq ON sw_people.person(source_ref) WHERE source_ref IS NOT NULL;

CREATE TABLE sw_people.profile_history (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  old_given_name text,new_given_name text,
  old_middle_name text,new_middle_name text,
  old_family_name text,new_family_name text,
  old_source_ref text,new_source_ref text,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_people.record_profile_history() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,sw_people,sw_core AS $fn$
DECLARE event_tick bigint;
BEGIN
  SELECT world_tick INTO event_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'person profile event is missing'; END IF;
  IF TG_OP='INSERT' THEN
    INSERT INTO sw_people.profile_history(event_id,person_id,new_given_name,new_middle_name,new_family_name,new_source_ref,effective_tick)
    VALUES(NEW.last_event_id,NEW.person_id,NEW.given_name,NEW.middle_name,NEW.family_name,NEW.source_ref,event_tick);
  ELSIF ROW(NEW.given_name,NEW.middle_name,NEW.family_name,NEW.source_ref)
      IS DISTINCT FROM ROW(OLD.given_name,OLD.middle_name,OLD.family_name,OLD.source_ref) THEN
    IF NEW.last_event_id=OLD.last_event_id THEN
      RAISE EXCEPTION 'every person profile change requires a new committed event';
    END IF;
    INSERT INTO sw_people.profile_history(event_id,person_id,old_given_name,new_given_name,
      old_middle_name,new_middle_name,old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick)
    VALUES(NEW.last_event_id,NEW.person_id,OLD.given_name,NEW.given_name,
      OLD.middle_name,NEW.middle_name,OLD.family_name,NEW.family_name,OLD.source_ref,NEW.source_ref,event_tick);
  END IF;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER person_profile_history_append
AFTER INSERT OR UPDATE OF given_name,middle_name,family_name,source_ref ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.record_profile_history();

CREATE FUNCTION sw_people.reject_person_profile_history_mutation() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'person profile history is append-only'; END
$guard$;
CREATE TRIGGER person_profile_history_immutable BEFORE UPDATE OR DELETE ON sw_people.profile_history
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_profile_history_mutation();
CREATE TRIGGER person_profile_history_no_truncate BEFORE TRUNCATE ON sw_people.profile_history
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_profile_history_mutation();

CREATE FUNCTION sw_people.guard_person_identity_update() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN
  IF NEW.person_id<>OLD.person_id OR NEW.created_tick<>OLD.created_tick OR NEW.created_at<>OLD.created_at THEN
    RAISE EXCEPTION 'canonical person identity and creation time are immutable';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER person_identity_update_guard BEFORE UPDATE ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.guard_person_identity_update();

CREATE FUNCTION sw_people.reject_person_delete() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'canonical person identities cannot be deleted or truncated'; END
$guard$;
CREATE TRIGGER person_identity_no_delete BEFORE DELETE ON sw_people.person
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_delete();
CREATE TRIGGER person_identity_no_truncate BEFORE TRUNCATE ON sw_people.person
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_delete();

CREATE TABLE sw_people.population_state (
  person_id integer PRIMARY KEY REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  life_status smallint NOT NULL CHECK(life_status IN (1,2)),
  scope_status smallint NOT NULL CHECK(scope_status IN (0,1,2)),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  usual_resident boolean NOT NULL DEFAULT false,
  physically_present boolean NOT NULL DEFAULT false,
  active_police_service boolean NOT NULL DEFAULT false,
  CHECK((scope_status=1)=(usual_resident OR physically_present OR active_police_service)),
  CHECK(life_status=1 OR (scope_status<>1 AND NOT usual_resident AND NOT physically_present AND NOT active_police_service))
);
CREATE TABLE sw_people.population_counter (
  singleton smallint PRIMARY KEY CHECK(singleton=1),
  living_included integer NOT NULL DEFAULT 0 CHECK(living_included BETWEEN 0 AND 10000)
);
INSERT INTO sw_people.population_counter(singleton,living_included) VALUES(1,0);

CREATE TABLE sw_people.population_history (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  old_life_status smallint,new_life_status smallint NOT NULL CHECK(new_life_status IN (1,2)),
  old_scope_status smallint,new_scope_status smallint NOT NULL CHECK(new_scope_status IN (0,1,2)),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_people.population_qualification_history (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  old_usual_resident boolean NOT NULL,new_usual_resident boolean NOT NULL,
  old_physically_present boolean NOT NULL,new_physically_present boolean NOT NULL,
  old_active_police_service boolean NOT NULL,new_active_police_service boolean NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_people.reject_population_history_mutation() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'population history is append-only'; END
$guard$;
CREATE TRIGGER population_history_immutable BEFORE UPDATE OR DELETE ON sw_people.population_history
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_population_history_mutation();
CREATE TRIGGER population_history_no_truncate BEFORE TRUNCATE ON sw_people.population_history
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_population_history_mutation();
CREATE TRIGGER population_qualification_history_immutable BEFORE UPDATE OR DELETE ON sw_people.population_qualification_history
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_population_history_mutation();
CREATE TRIGGER population_qualification_history_no_truncate BEFORE TRUNCATE ON sw_people.population_qualification_history
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_population_history_mutation();

CREATE FUNCTION sw_people.record_population_history() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,sw_people AS $fn$
BEGIN
  IF TG_OP='INSERT' THEN
    INSERT INTO sw_people.population_history(event_id,person_id,old_life_status,new_life_status,
      old_scope_status,new_scope_status,effective_tick)
    VALUES(NEW.last_event_id,NEW.person_id,NULL,NEW.life_status,NULL,NEW.scope_status,NEW.effective_tick);
  ELSIF ROW(NEW.life_status,NEW.scope_status,NEW.effective_tick)
      IS DISTINCT FROM ROW(OLD.life_status,OLD.scope_status,OLD.effective_tick) THEN
    IF NEW.last_event_id=OLD.last_event_id THEN
      RAISE EXCEPTION 'every population-state change requires a new committed event';
    END IF;
    INSERT INTO sw_people.population_history(event_id,person_id,old_life_status,new_life_status,
      old_scope_status,new_scope_status,effective_tick)
    VALUES(NEW.last_event_id,NEW.person_id,OLD.life_status,NEW.life_status,OLD.scope_status,NEW.scope_status,NEW.effective_tick);
  END IF;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER population_history_append AFTER INSERT OR UPDATE ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.record_population_history();

CREATE FUNCTION sw_people.record_qualification_history() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,sw_people AS $fn$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.usual_resident OR NEW.physically_present OR NEW.active_police_service THEN
      INSERT INTO sw_people.population_qualification_history(event_id,person_id,
        old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,
        old_active_police_service,new_active_police_service,effective_tick)
      VALUES(NEW.last_event_id,NEW.person_id,false,NEW.usual_resident,false,NEW.physically_present,
        false,NEW.active_police_service,NEW.effective_tick);
    END IF;
  ELSIF ROW(NEW.usual_resident,NEW.physically_present,NEW.active_police_service)
      IS DISTINCT FROM ROW(OLD.usual_resident,OLD.physically_present,OLD.active_police_service) THEN
    IF NEW.last_event_id=OLD.last_event_id THEN
      RAISE EXCEPTION 'every qualification change requires a new committed event';
    END IF;
    INSERT INTO sw_people.population_qualification_history(event_id,person_id,
      old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,
      old_active_police_service,new_active_police_service,effective_tick)
    VALUES(NEW.last_event_id,NEW.person_id,OLD.usual_resident,NEW.usual_resident,
      OLD.physically_present,NEW.physically_present,OLD.active_police_service,NEW.active_police_service,NEW.effective_tick);
  END IF;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER population_qualification_history_append
AFTER INSERT OR UPDATE OF usual_resident,physically_present,active_police_service ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.record_qualification_history();

CREATE FUNCTION sw_people.enforce_population_cap() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_people AS $fn$
DECLARE current_count integer; old_count integer:=0; new_count integer:=0; adjusted_count integer;
BEGIN
  SELECT living_included INTO current_count FROM sw_people.population_counter WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR current_count IS NULL THEN RAISE EXCEPTION 'population counter singleton is missing'; END IF;
  IF TG_OP='UPDATE' AND OLD.life_status=1
    AND (OLD.usual_resident OR OLD.physically_present OR OLD.active_police_service) THEN old_count:=1; END IF;
  IF NEW.life_status=1 AND (NEW.usual_resident OR NEW.physically_present OR NEW.active_police_service) THEN new_count:=1; END IF;
  adjusted_count:=current_count-old_count+new_count;
  IF adjusted_count>10000 THEN RAISE EXCEPTION 'Saltwater distinct living population union cap of 10000 would be exceeded'; END IF;
  IF adjusted_count<0 THEN RAISE EXCEPTION 'population counter would become negative'; END IF;
  UPDATE sw_people.population_counter SET living_included=adjusted_count WHERE singleton=1;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER population_cap_guard
BEFORE INSERT OR UPDATE OF life_status,scope_status,usual_resident,physically_present,active_police_service
ON sw_people.population_state FOR EACH ROW EXECUTE FUNCTION sw_people.enforce_population_cap();
CREATE FUNCTION sw_people.reject_population_state_delete() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'population state cannot be deleted or truncated; use a lifecycle transition'; END
$guard$;
CREATE TRIGGER population_state_no_delete BEFORE DELETE ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_population_state_delete();
CREATE TRIGGER population_state_no_truncate BEFORE TRUNCATE ON sw_people.population_state
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_population_state_delete();

CREATE VIEW sw_people.population_summary AS
SELECT
 count(*) FILTER(WHERE life_status=1 AND (usual_resident OR physically_present OR active_police_service))::integer AS total_living_countable,
 count(*) FILTER(WHERE life_status=1 AND usual_resident)::integer AS usual_residents,
 count(*) FILTER(WHERE life_status=1 AND physically_present)::integer AS physically_present,
 count(*) FILTER(WHERE life_status=1 AND active_police_service)::integer AS active_police_service_members,
 count(*) FILTER(WHERE life_status=1 AND physically_present AND NOT usual_resident AND NOT active_police_service)::integer AS nonresident_present_only
FROM sw_people.population_state;

CREATE FUNCTION sw_people.create_person(
 p_given_name text,p_family_name text,p_source_ref text,p_actor_ref text,p_reason text,p_middle_name text DEFAULT NULL
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_names AS $fn$
DECLARE v_person_id integer; v_existing sw_people.person%ROWTYPE;
 v_tick bigint; v_event_id bigint; v_population_event_id bigint; v_display_name text;
BEGIN
 IF p_given_name IS NULL OR btrim(p_given_name)='' OR p_family_name IS NULL OR btrim(p_family_name)=''
  OR (p_middle_name IS NOT NULL AND btrim(p_middle_name)='')
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'given/family names and bounded source, actor and reason are required';
 END IF;
 v_display_name:=concat_ws(' ',btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name));
 IF length(v_display_name)>200 THEN RAISE EXCEPTION 'canonical person name exceeds 200 characters'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_source_ref,0));
 SELECT * INTO v_existing FROM sw_people.person WHERE source_ref=p_source_ref FOR UPDATE;
 IF FOUND THEN
  IF ROW(v_existing.given_name,v_existing.middle_name,v_existing.family_name)
   IS DISTINCT FROM ROW(btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name)) THEN
   RAISE EXCEPTION 'person source_ref already belongs to a different canonical name';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_people.population_state WHERE person_id=v_existing.person_id) THEN
   RAISE EXCEPTION 'existing canonical person is missing population state';
  END IF;
  RETURN v_existing.person_id;
 END IF;
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_source_ref,
  jsonb_build_object('operation','canonical_person_created','actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:PERSON_CREATE:'||md5(p_source_ref)
 FROM sw_core.event_type WHERE event_code='PERSON_CREATED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'PERSON_CREATED event type is missing'; END IF;
 INSERT INTO sw_people.person(given_name,middle_name,family_name,created_tick,source_ref,last_event_id)
 VALUES(btrim(p_given_name),NULLIF(btrim(p_middle_name),''),btrim(p_family_name),v_tick,p_source_ref,v_event_id)
 RETURNING person_id INTO v_person_id;
 PERFORM sw_names.reserve_name('PERSON',v_person_id,'canonical',v_display_name,
  p_source_ref,p_actor_ref,p_reason,v_tick,
  NULLIF(current_setting('sw_names.generation_batch_id',true),'')::bigint);
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',v_person_id,p_source_ref||':population-initial',
  jsonb_build_object('life_status',1,'usual_resident',false,'physically_present',false,'active_police_service',false),
  'SW-BP03:PERSON_POPULATION_INIT:'||v_person_id
 FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_population_event_id;
 IF v_population_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,
  usual_resident,physically_present,active_police_service)
 VALUES(v_person_id,1,0,v_tick,v_population_event_id,false,false,false);
 RETURN v_person_id;
END
$fn$;

CREATE FUNCTION sw_people.set_population_qualifications(
 p_person_id integer,p_usual_resident boolean,p_physically_present boolean,
 p_active_police_service boolean,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core AS $fn$
DECLARE v_state sw_people.population_state%ROWTYPE; v_tick bigint; v_event_id bigint;
 v_idempotency_key text; v_scope_status smallint;
BEGIN
 IF p_person_id IS NULL OR p_usual_resident IS NULL OR p_physically_present IS NULL OR p_active_police_service IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person, qualification booleans and bounded provenance are required';
 END IF;
 PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO v_state FROM sw_people.population_state WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person has no population state'; END IF;
 IF v_state.life_status=2 AND (p_usual_resident OR p_physically_present OR p_active_police_service) THEN
  RAISE EXCEPTION 'a deceased person cannot receive a live population qualification';
 END IF;
 v_idempotency_key:='SW-BP03:POPQUAL:'||p_person_id||':'||md5(p_source_ref);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=v_idempotency_key) THEN
  IF ROW(v_state.usual_resident,v_state.physically_present,v_state.active_police_service)
   IS DISTINCT FROM ROW(p_usual_resident,p_physically_present,p_active_police_service) THEN
   RAISE EXCEPTION 'population qualification idempotency key reused with different values';
  END IF;
  RETURN (SELECT living_included FROM sw_people.population_counter WHERE singleton=1);
 END IF;
 IF ROW(v_state.usual_resident,v_state.physically_present,v_state.active_police_service)
  IS NOT DISTINCT FROM ROW(p_usual_resident,p_physically_present,p_active_police_service) THEN
  RETURN (SELECT living_included FROM sw_people.population_counter WHERE singleton=1);
 END IF;
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 v_scope_status:=CASE WHEN p_usual_resident OR p_physically_present OR p_active_police_service THEN 1
   WHEN v_state.scope_status=2 THEN 2 ELSE 0 END;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','population_qualification_changed','usual_resident',p_usual_resident,
   'physically_present',p_physically_present,'active_police_service',p_active_police_service,
   'actor_ref',p_actor_ref,'reason',p_reason),v_idempotency_key
 FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 UPDATE sw_people.population_state SET scope_status=v_scope_status,usual_resident=p_usual_resident,
  physically_present=p_physically_present,active_police_service=p_active_police_service,
  effective_tick=v_tick,last_event_id=v_event_id WHERE person_id=p_person_id;
 RETURN (SELECT living_included FROM sw_people.population_counter WHERE singleton=1);
END
$fn$;

CREATE FUNCTION sw_people.record_person_death(p_person_id integer,p_source_ref text,p_actor_ref text,p_reason text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core AS $fn$
DECLARE v_state sw_people.population_state%ROWTYPE; v_tick bigint; v_event_id bigint; v_key text;
BEGIN
 IF p_person_id IS NULL OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person and bounded provenance are required';
 END IF;
 PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO v_state FROM sw_people.population_state WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person has no population state'; END IF;
 IF v_state.life_status=2 THEN RETURN (SELECT living_included FROM sw_people.population_counter WHERE singleton=1); END IF;
 v_key:='SW-BP03:PERSON_DEATH:'||p_person_id||':'||md5(p_source_ref);
 SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('operation','person_deceased','actor_ref',p_actor_ref,'reason',p_reason),v_key
 FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
 RETURNING event_id INTO v_event_id;
 IF v_event_id IS NULL THEN RAISE EXCEPTION 'POPULATION_STATE_CHANGED event type is missing'; END IF;
 UPDATE sw_people.population_state SET life_status=2,scope_status=0,usual_resident=false,
  physically_present=false,active_police_service=false,effective_tick=v_tick,last_event_id=v_event_id
 WHERE person_id=p_person_id;
 RETURN (SELECT living_included FROM sw_people.population_counter WHERE singleton=1);
END
$fn$;

GRANT USAGE ON SCHEMA sw_people TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT SELECT ON sw_people.person,sw_people.profile_history,sw_people.population_state,
  sw_people.population_counter,sw_people.population_history,sw_people.population_qualification_history,
  sw_people.population_summary TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.create_person(text,text,text,text,text,text),
  sw_people.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text),
  sw_people.record_person_death(integer,text,text,text) TO sw_game_command;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER ON sw_people.person,sw_people.profile_history,
  sw_people.population_state,sw_people.population_counter,sw_people.population_history,
  sw_people.population_qualification_history FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.create_person(text,text,text,text,text,text),
  sw_people.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text),
  sw_people.record_person_death(integer,text,text,text) FROM PUBLIC;
COMMENT ON SCHEMA sw_people IS 'BP03-owned canonical person identity, lifecycle and distinct population qualification records.';
COMMENT ON TABLE sw_people.population_counter IS 'BP03 locked projection of distinct living included people; overlapping qualifications count once and the hard cap is 10,000.';
RESET ROLE;

-- SW-UNS can resolve the canonical BP03 identity, but does not receive mutation rights.
SET LOCAL ROLE sw_people_owner;
GRANT USAGE ON SCHEMA sw_people TO sw_names_owner;
GRANT SELECT ON sw_people.person TO sw_names_owner;
RESET ROLE;
SET LOCAL ROLE sw_names_owner;
CREATE OR REPLACE FUNCTION sw_names.assert_entity_exists(p_entity_type text,p_entity_id bigint,p_entity_ref text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_names AS $fn$
DECLARE v_connected boolean;
BEGIN
 SELECT connected INTO v_connected FROM sw_names.entity_type_contract
 WHERE entity_type=p_entity_type FOR SHARE;
 IF NOT FOUND OR NOT v_connected THEN
  RAISE EXCEPTION 'SW-UNS owner % is not connected to its approved domain table',p_entity_type USING ERRCODE='55000';
 END IF;
 CASE p_entity_type
  WHEN 'GEOGRAPHY' THEN PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
  WHEN 'PERSON' THEN PERFORM 1 FROM sw_people.person WHERE person_id=p_entity_id;
  WHEN 'BUSINESS' THEN PERFORM 1 FROM sw_property.business WHERE business_id=p_entity_ref FOR UPDATE;
  WHEN 'PROPERTY' THEN PERFORM 1 FROM sw_property.property WHERE property_id=p_entity_ref FOR UPDATE;
  WHEN 'BUILDING' THEN PERFORM 1 FROM sw_property.building WHERE building_id=p_entity_ref FOR UPDATE;
  WHEN 'PREMISES' THEN PERFORM 1 FROM sw_property.premises WHERE premises_id=p_entity_ref FOR UPDATE;
  WHEN 'ORGANISATION' THEN PERFORM 1 FROM sw_property.organisation WHERE organisation_id=p_entity_ref FOR UPDATE;
  ELSE RAISE EXCEPTION 'unsupported SW-UNS entity type %',p_entity_type USING ERRCODE='22023';
 END CASE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'SW-UNS owner entity does not exist: type %, numeric ID %, text ID %',p_entity_type,p_entity_id,p_entity_ref
   USING ERRCODE='23503';
 END IF;
END
$fn$;
DO $connect$
DECLARE v_rows integer;
BEGIN
 UPDATE sw_names.entity_type_contract
 SET connected=true,disabled_reason=NULL,updated_at=clock_timestamp()
 WHERE entity_type='PERSON' AND owner_blueprint='BP03' AND owner_schema='sw_people'
   AND owner_relation='person' AND identity_column='person_id' AND identity_kind='numeric';
 GET DIAGNOSTICS v_rows=ROW_COUNT;
 IF v_rows<>1 THEN RAISE EXCEPTION 'SW-UNS PERSON owner contract does not match the BP03 canonical person table'; END IF;
END
$connect$;
RESET ROLE;

SET LOCAL ROLE sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type,sw_core.simulation_event TO sw_people_owner;
GRANT INSERT ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
GRANT REFERENCES ON sw_core.simulation_event TO sw_people_owner;
RESET ROLE;
SET LOCAL ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;
GRANT SELECT ON sw_runtime.state TO sw_people_owner;
RESET ROLE;
SET LOCAL ROLE sw_names_owner;
GRANT USAGE ON SCHEMA sw_names TO sw_people_owner;
GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) TO sw_people_owner;
GRANT SELECT ON sw_names.generation_batch,sw_names.name_reservation TO sw_game_command,sw_game_readonly,sw_schema_verifier;
RESET ROLE;
COMMIT;

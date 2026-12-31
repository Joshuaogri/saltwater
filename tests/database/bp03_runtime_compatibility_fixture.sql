\set ON_ERROR_STOP on
-- Disposable fixture mirrors the live branch's 68-step road-movement history.
DROP SCHEMA IF EXISTS sw_people CASCADE;
DROP SCHEMA IF EXISTS sw_runtime CASCADE;
DROP SCHEMA IF EXISTS sw_core CASCADE;
DROP SCHEMA IF EXISTS sw_player CASCADE;
CREATE ROLE sw_people_owner NOLOGIN;
CREATE ROLE sw_runtime_owner NOLOGIN;
CREATE ROLE sw_core_owner NOLOGIN;
CREATE ROLE sw_game_readonly NOLOGIN;
CREATE ROLE sw_game_command NOLOGIN;
CREATE ROLE sw_schema_verifier NOLOGIN;
CREATE SCHEMA sw_people AUTHORIZATION sw_people_owner;
CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
CREATE SCHEMA sw_core AUTHORIZATION sw_core_owner;
CREATE SCHEMA sw_player;
CREATE TABLE sw_runtime.state(singleton smallint PRIMARY KEY DEFAULT 1 CHECK(singleton=1),world_tick bigint NOT NULL,state integer NOT NULL,player_present boolean NOT NULL,bootstrap_open boolean NOT NULL);
ALTER TABLE sw_runtime.state OWNER TO sw_runtime_owner;
INSERT INTO sw_runtime.state VALUES(1,68,2,true,false);

CREATE TABLE sw_people.person(person_id integer PRIMARY KEY);
ALTER TABLE sw_people.person OWNER TO sw_people_owner;
CREATE TABLE sw_people.population_state(
 person_id integer PRIMARY KEY REFERENCES sw_people.person(person_id),
 life_status smallint NOT NULL,scope_status smallint NOT NULL,
 effective_tick bigint NOT NULL,usual_resident boolean NOT NULL,
 physically_present boolean NOT NULL,active_police_service boolean NOT NULL
);
ALTER TABLE sw_people.population_state OWNER TO sw_people_owner;
INSERT INTO sw_people.person(person_id) VALUES(3),(4);
INSERT INTO sw_people.population_state
 VALUES(3,1,1,0,true,true,false),(4,1,1,0,true,true,false);

CREATE TABLE sw_player.identity_binding(
 binding_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 principal_id uuid NOT NULL,player_id uuid NOT NULL,person_id integer NOT NULL,
 bound_at timestamptz NOT NULL DEFAULT transaction_timestamp(),source_code text NOT NULL
);
INSERT INTO sw_player.identity_binding(principal_id,player_id,person_id,source_code)
 VALUES('00000000-0000-0000-0000-000000000003',
        '00000000-0000-0000-0000-000000000003',3,'fixture');
GRANT USAGE ON SCHEMA sw_player TO sw_people_owner;
GRANT SELECT ON sw_player.identity_binding TO sw_people_owner;

CREATE TABLE sw_core.event_type(
 event_type_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_code text NOT NULL UNIQUE,description text NOT NULL
);
ALTER TABLE sw_core.event_type OWNER TO sw_core_owner;
CREATE TABLE sw_core.simulation_event(
 event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id),
 occurred_at timestamptz NOT NULL,world_tick bigint NOT NULL,
 subject_kind text NOT NULL,subject_id integer NOT NULL,source_ref text NOT NULL,
 attributes jsonb NOT NULL,idempotency_key text NOT NULL UNIQUE,
 causation_event_id bigint,correlation_id uuid
);
ALTER TABLE sw_core.simulation_event OWNER TO sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;

CREATE TABLE sw_runtime.event_work(
 event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
 owner_domain text NOT NULL,handler_key text NOT NULL,handler_version integer NOT NULL,
 schema_version integer NOT NULL,due_tick bigint NOT NULL,priority integer NOT NULL DEFAULT 0,
 idempotency_key text NOT NULL UNIQUE,actor_ref text,source_division text NOT NULL,
 source_ref text,visibility_class text NOT NULL,max_attempts smallint NOT NULL DEFAULT 3,
 status text NOT NULL DEFAULT 'pending',attempt_count smallint NOT NULL DEFAULT 0,
 retry_after_tick bigint NOT NULL DEFAULT 0,claim_token uuid,outcome_ref text,
 last_error_code text,created_tick bigint NOT NULL,created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE sw_runtime.event_work_attempt(
 attempt_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 event_id bigint NOT NULL REFERENCES sw_runtime.event_work(event_id),
 attempt_no smallint NOT NULL,attempt_status text NOT NULL,world_tick bigint NOT NULL,
 error_code text,outcome_ref text,created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE sw_runtime.event_work_prerequisite(
 event_id bigint NOT NULL REFERENCES sw_runtime.event_work(event_id),
 prerequisite_event_id bigint NOT NULL REFERENCES sw_runtime.event_work(event_id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(event_id,prerequisite_event_id)
);
GRANT USAGE ON SCHEMA sw_runtime TO sw_game_command;

CREATE TABLE sw_runtime.bp02_identity_map(bp02_table text NOT NULL,bp02_source_id text NOT NULL,spatial_id integer NOT NULL UNIQUE,PRIMARY KEY(bp02_table,bp02_source_id));
INSERT INTO sw_runtime.bp02_identity_map
SELECT 'bp02_node','SWN-'||lpad(g::text,2,'0')||'-01',g+1000 FROM generate_series(1,11) g;
CREATE FUNCTION sw_runtime.resolve_bp02_location(p_location_ref text) RETURNS integer LANGUAGE plpgsql STABLE AS $$
DECLARE v_table text; v_source text; v_id integer;
BEGIN
 IF left(p_location_ref,5)<>'bp02:' THEN RAISE EXCEPTION 'location ref must use bp02:'; END IF;
 v_table:=split_part(p_location_ref,':',2);
 v_source:=substring(p_location_ref from length('bp02:'||v_table||':')+1);
 SELECT spatial_id INTO v_id FROM sw_runtime.bp02_identity_map WHERE bp02_table=v_table AND bp02_source_id=v_source;
 IF NOT FOUND THEN RAISE EXCEPTION 'unmapped location %',p_location_ref; END IF;
 RETURN v_id;
END $$;
CREATE TABLE sw_people.person_movement_event(
 movement_id bigint PRIMARY KEY,person_id integer NOT NULL,from_location_ref text NOT NULL,to_location_ref text NOT NULL,
 movement_kind text NOT NULL,travel_mode text NOT NULL,confidence numeric NOT NULL,occurred_tick bigint NOT NULL,
 recorded_tick bigint NOT NULL,source_ref text NOT NULL UNIQUE,actor_ref text NOT NULL,reason text NOT NULL,
 event_id bigint NOT NULL,recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
ALTER TABLE sw_people.person_movement_event OWNER TO sw_people_owner;
CREATE TABLE sw_people.person_routine(
 routine_id bigint PRIMARY KEY,person_id integer NOT NULL,routine_code text NOT NULL,location_ref text NOT NULL,
 schedule_spec jsonb NOT NULL,valid_from_tick bigint NOT NULL,valid_to_tick bigint,
 supersedes_routine_id bigint,source_ref text NOT NULL UNIQUE,actor_ref text NOT NULL,reason text NOT NULL,
 event_id bigint NOT NULL,recorded_tick bigint NOT NULL,recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
ALTER TABLE sw_people.person_routine OWNER TO sw_people_owner;
CREATE FUNCTION sw_people.reject_legacy_mutation() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'immutable'; END $$;
CREATE TRIGGER person_movement_event_immutable BEFORE UPDATE OR DELETE ON sw_people.person_movement_event FOR EACH ROW EXECUTE FUNCTION sw_people.reject_legacy_mutation();
CREATE TRIGGER person_routine_immutable BEFORE UPDATE OR DELETE ON sw_people.person_routine FOR EACH ROW EXECUTE FUNCTION sw_people.reject_legacy_mutation();
INSERT INTO sw_people.person_movement_event(movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id)
SELECT g,3,
 'SWN-'||lpad((mod(g-1,11)+1)::text,2,'0')||'-01',
 'SWN-'||lpad((mod(g,11)+1)::text,2,'0')||'-01',
 'estimated','walking',0.75,g,g,'legacy-step-'||g,'player:test','fixture road step',g
FROM generate_series(1,68) g;

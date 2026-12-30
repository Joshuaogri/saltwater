\set ON_ERROR_STOP on
DROP SCHEMA IF EXISTS sw_people CASCADE;
DROP SCHEMA IF EXISTS sw_runtime CASCADE;
CREATE SCHEMA sw_people;
CREATE SCHEMA sw_runtime;
CREATE TABLE sw_runtime.state(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),world_tick bigint NOT NULL,state integer NOT NULL,player_present boolean NOT NULL,bootstrap_open boolean NOT NULL);
INSERT INTO sw_runtime.state VALUES(true,68,2,true,false);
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
CREATE TABLE sw_people.person_routine(
 routine_id bigint PRIMARY KEY,person_id integer NOT NULL,routine_code text NOT NULL,location_ref text NOT NULL,
 schedule_spec jsonb NOT NULL,valid_from_tick bigint NOT NULL,valid_to_tick bigint,
 supersedes_routine_id bigint,source_ref text NOT NULL UNIQUE,actor_ref text NOT NULL,reason text NOT NULL,
 event_id bigint NOT NULL,recorded_tick bigint NOT NULL,recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE FUNCTION sw_people.reject_legacy_mutation() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'immutable'; END $$;
CREATE TRIGGER person_movement_event_immutable BEFORE UPDATE OR DELETE ON sw_people.person_movement_event FOR EACH ROW EXECUTE FUNCTION sw_people.reject_legacy_mutation();
CREATE TRIGGER person_routine_immutable BEFORE UPDATE OR DELETE ON sw_people.person_routine FOR EACH ROW EXECUTE FUNCTION sw_people.reject_legacy_mutation();
INSERT INTO sw_people.person_movement_event(movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id)
SELECT g,3,'SWN-'||lpad(g::text,2,'0')||'-01','SWN-'||lpad((g+1)::text,2,'0')||'-01','estimated','walking',0.75,g,g,'legacy-step-'||g,'player:test','fixture road step',g
FROM generate_series(1,10) g;
INSERT INTO sw_people.person_movement_event(movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id)
VALUES(11,3,'SWN-11-01','SWN-01-01','estimated','walking',0.75,11,11,'legacy-step-11','player:test','fixture road step',11);

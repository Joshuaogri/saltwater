-- BP03-owned canonical person knowledge provenance and chronology boundary.
-- BP19 and other consumers must use BP42-authorized readers.
BEGIN;

SET LOCAL ROLE sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type TO sw_people_owner;
GRANT SELECT, INSERT, REFERENCES ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE, SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('PERSON_KNOWLEDGE_ACQUIRED',
        'A canonical person acquired sourced information within their knowledge boundary')
ON CONFLICT (event_code) DO NOTHING;
RESET ROLE;

SET LOCAL ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;
GRANT SELECT ON sw_runtime.state TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_knowledge_item (
    knowledge_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
    knowledge_kind text NOT NULL CHECK (knowledge_kind IN ('observed','received','inferred')),
    information_ref text NOT NULL CHECK (length(btrim(information_ref)) BETWEEN 1 AND 240),
    source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
    source_person_id integer REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
    acquired_tick bigint NOT NULL CHECK (acquired_tick >= 0),
    recorded_tick bigint NOT NULL CHECK (recorded_tick >= acquired_tick),
    confidence numeric(4,3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
    source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
    actor_ref text NOT NULL CHECK (actor_ref LIKE 'npc-director:%' AND length(actor_ref) BETWEEN 49 AND 60),
    reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 240),
    event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
    recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX person_knowledge_person_time_idx
    ON sw_people.person_knowledge_item(person_id, acquired_tick, knowledge_id);

CREATE FUNCTION sw_people.reject_person_knowledge_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
    RAISE EXCEPTION 'BP03 person knowledge is append-only';
END
$guard$;

CREATE TRIGGER person_knowledge_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_knowledge_item
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_knowledge_mutation();

CREATE TRIGGER person_knowledge_no_truncate
BEFORE TRUNCATE ON sw_people.person_knowledge_item
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_knowledge_mutation();

CREATE FUNCTION sw_people.record_person_knowledge(
    p_person_id integer,
    p_knowledge_kind text,
    p_information_ref text,
    p_source_event_id bigint,
    p_source_person_id integer,
    p_acquired_tick bigint,
    p_confidence numeric,
    p_source_ref text,
    p_actor_ref text,
    p_reason text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, sw_people, sw_runtime, sw_core
AS $fn$
DECLARE
    v_tick bigint;
    v_source_tick bigint;
    v_source_ref text;
    v_life_status smallint;
    v_event_type smallint;
    v_event bigint;
    v_id bigint;
    v_existing sw_people.person_knowledge_item%ROWTYPE;
    v_director_uuid uuid;
    v_key text;
BEGIN
    IF p_person_id IS NULL OR p_person_id <= 0
       OR p_knowledge_kind IS NULL OR p_knowledge_kind NOT IN ('observed','received','inferred')
       OR p_information_ref IS NULL OR length(btrim(p_information_ref)) NOT BETWEEN 1 AND 240
       OR p_information_ref ~* '^(bp14:|hidden_truth|hidden-truth)'
       OR p_source_event_id IS NULL
       OR p_acquired_tick IS NULL OR p_acquired_tick < 0
       OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
       OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
       OR p_source_ref ~* '^(bp14:|hidden_truth|hidden-truth)'
       OR p_actor_ref IS NULL OR p_actor_ref !~ '^npc-director:[0-9a-fA-F-]{36}$'
       OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
        RAISE EXCEPTION 'canonical person, knowledge, source, acquisition time, confidence and provenance are required';
    END IF;
    BEGIN
        v_director_uuid := substring(p_actor_ref FROM 14)::uuid;
    EXCEPTION WHEN invalid_text_representation THEN
        RAISE EXCEPTION 'a canonical NPC Director service principal is required';
    END;
    IF p_actor_ref <> 'npc-director:' || v_director_uuid::text THEN
        RAISE EXCEPTION 'NPC Director principal must use canonical UUID form';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('BP03:KNOWLEDGE:' || p_source_ref, 0));

    SELECT life_status INTO v_life_status
    FROM sw_people.population_state WHERE person_id = p_person_id FOR UPDATE;
    IF NOT FOUND OR v_life_status <> 1 THEN
        RAISE EXCEPTION 'knowledge recipient must be a living canonical BP03 person';
    END IF;
    IF p_source_person_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM sw_people.person WHERE person_id = p_source_person_id
    ) THEN
        RAISE EXCEPTION 'knowledge source person does not exist';
    END IF;

    SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton = 1;
    SELECT world_tick, source_ref INTO v_source_tick, v_source_ref
    FROM sw_core.simulation_event WHERE event_id = p_source_event_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'knowledge source event does not exist'; END IF;
    IF v_source_ref ~* '^(bp14:|hidden_truth|hidden-truth)' THEN
        RAISE EXCEPTION 'hidden-truth source events cannot enter person knowledge';
    END IF;
    IF v_source_tick > p_acquired_tick THEN
        RAISE EXCEPTION 'knowledge cannot be acquired before its source event';
    END IF;
    IF p_acquired_tick > v_tick THEN
        RAISE EXCEPTION 'knowledge acquisition cannot be recorded in the future';
    END IF;

    SELECT * INTO v_existing FROM sw_people.person_knowledge_item
    WHERE source_ref = p_source_ref;
    IF FOUND THEN
        IF ROW(v_existing.person_id,v_existing.knowledge_kind,v_existing.information_ref,
               v_existing.source_event_id,v_existing.source_person_id,v_existing.acquired_tick,
               v_existing.confidence,v_existing.actor_ref)
           IS DISTINCT FROM
           ROW(p_person_id,p_knowledge_kind,p_information_ref,p_source_event_id,
               p_source_person_id,p_acquired_tick,p_confidence,p_actor_ref) THEN
            RAISE EXCEPTION 'knowledge source reference replay conflicts with original record';
        END IF;
        RETURN v_existing.knowledge_id;
    END IF;

    SELECT event_type_id INTO v_event_type
    FROM sw_core.event_type WHERE event_code = 'PERSON_KNOWLEDGE_ACQUIRED';
    IF NOT FOUND THEN RAISE EXCEPTION 'BP03 knowledge event type is missing'; END IF;

    v_key := 'bp03:person-knowledge:' || p_person_id || ':' || md5(p_source_ref);
    INSERT INTO sw_core.simulation_event(
        event_type_id, occurred_at, world_tick, idempotency_key,
        subject_kind, subject_id, source_ref, attributes
    ) VALUES (
        v_event_type, transaction_timestamp(), v_tick, v_key,
        'person', p_person_id, p_source_ref,
        jsonb_build_object('knowledge_kind',p_knowledge_kind,
          'information_ref',p_information_ref,'source_event_id',p_source_event_id,
          'source_person_id',p_source_person_id,'acquired_tick',p_acquired_tick,
          'confidence',p_confidence,'actor_ref',p_actor_ref,'reason',p_reason)
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
    RETURNING event_id INTO v_event;

    IF v_event IS NULL THEN
        SELECT event_id INTO v_event FROM sw_core.simulation_event WHERE idempotency_key = v_key;
    END IF;

    INSERT INTO sw_people.person_knowledge_item(
        person_id,knowledge_kind,information_ref,source_event_id,source_person_id,
        acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id
    ) VALUES (
        p_person_id,p_knowledge_kind,p_information_ref,p_source_event_id,p_source_person_id,
        p_acquired_tick,v_tick,p_confidence,p_source_ref,p_actor_ref,p_reason,v_event
    )
    RETURNING knowledge_id INTO v_id;
    RETURN v_id;
END
$fn$;

ALTER FUNCTION sw_people.record_person_knowledge(
    integer,text,text,bigint,integer,bigint,numeric,text,text,text
) OWNER TO sw_people_owner;

CREATE VIEW sw_people.person_knowledge_summary AS
SELECT person_id, count(*)::bigint AS knowledge_item_count,
       max(acquired_tick) AS latest_acquisition_tick
FROM sw_people.person_knowledge_item
GROUP BY person_id;

REVOKE ALL ON sw_people.person_knowledge_item FROM PUBLIC, sw_game_command, sw_game_readonly;
REVOKE ALL ON sw_people.person_knowledge_summary FROM PUBLIC;
GRANT SELECT ON sw_people.person_knowledge_item, sw_people.person_knowledge_summary
    TO sw_game_command, sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.reject_person_knowledge_mutation() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_people.record_person_knowledge(
    integer,text,text,bigint,integer,bigint,numeric,text,text,text
) FROM PUBLIC, sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_people.record_person_knowledge(
    integer,text,text,bigint,integer,bigint,numeric,text,text,text
) TO sw_game_command;

DO $verify$
BEGIN
    IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
        WHERE oid='sw_people.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)'::regprocedure)
       <> 'sw_people_owner'
       OR NOT has_table_privilege('sw_game_readonly','sw_people.person_knowledge_item','SELECT')
       OR NOT has_table_privilege('sw_game_command','sw_people.person_knowledge_item','SELECT')
       OR NOT has_function_privilege('sw_game_command',
          'sw_people.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)','EXECUTE')
       OR has_function_privilege('sw_game_readonly',
          'sw_people.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)','EXECUTE')
       OR has_function_privilege('public',
          'sw_people.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)','EXECUTE') THEN
        RAISE EXCEPTION 'BP03 person-knowledge ownership or access boundary verification failed';
    END IF;
END
$verify$;

RESET ROLE;
COMMIT;

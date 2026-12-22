-- BP03 append-only promotion of a canonical person to persistent full-detail status.
-- The promotion is monotonic: once FULL, no downgrade operation exists.
BEGIN;

SET LOCAL ROLE sw_core_owner;
GRANT USAGE ON SCHEMA sw_core TO sw_people_owner;
GRANT SELECT ON sw_core.event_type TO sw_people_owner;
GRANT SELECT,INSERT,REFERENCES ON sw_core.simulation_event TO sw_people_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_people_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('BP03_PERSON_DETAIL_PROMOTED',
        'A canonical person was promoted to persistent full-detail investigation status')
ON CONFLICT (event_code) DO NOTHING;
RESET ROLE;

SET LOCAL ROLE sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_people_owner;
GRANT SELECT ON sw_runtime.state TO sw_people_owner;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;

CREATE TABLE sw_people.person_detail_promotion (
  promotion_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_version text NOT NULL CHECK(length(btrim(source_version)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK(actor_ref LIKE 'npc-director:%'),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 240),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL UNIQUE
    REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(person_id,source_ref,source_version)
);

CREATE INDEX person_detail_promotion_person_tick_idx
  ON sw_people.person_detail_promotion(person_id,effective_tick,promotion_id);

CREATE FUNCTION sw_people.reject_person_detail_promotion_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP03 person detail promotion history is append-only; FULL status cannot be downgraded';
END
$guard$;

CREATE TRIGGER person_detail_promotion_no_update_delete
BEFORE UPDATE OR DELETE ON sw_people.person_detail_promotion
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_person_detail_promotion_mutation();

CREATE TRIGGER person_detail_promotion_no_truncate
BEFORE TRUNCATE ON sw_people.person_detail_promotion
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_person_detail_promotion_mutation();

CREATE VIEW sw_people.person_detail_status AS
SELECT p.person_id,
       CASE WHEN EXISTS (
         SELECT 1 FROM sw_people.person_detail_promotion d
         WHERE d.person_id=p.person_id
       ) THEN 'FULL' ELSE 'BASIC' END AS detail_level,
       (SELECT min(d.effective_tick) FROM sw_people.person_detail_promotion d
        WHERE d.person_id=p.person_id) AS first_promoted_tick,
       (SELECT count(*) FROM sw_people.person_detail_promotion d
        WHERE d.person_id=p.person_id) AS promotion_evidence_count,
       (SELECT d.last_event_id FROM sw_people.person_detail_promotion d
        WHERE d.person_id=p.person_id
        ORDER BY d.effective_tick DESC,d.promotion_id DESC LIMIT 1) AS last_event_id
FROM sw_people.person p;

CREATE FUNCTION sw_people.promote_person_detail(
  p_person_id integer,
  p_source_ref text,
  p_source_version text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_expected_tick bigint
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_core,sw_runtime
AS $fn$
DECLARE
  v_tick bigint;
  v_person integer;
  v_event_type smallint;
  v_event_id bigint;
  v_promotion_id bigint;
  v_idempotency_key text;
BEGIN
  IF p_person_id IS NULL OR p_person_id<=0
    OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_source_version IS NULL OR length(btrim(p_source_version)) NOT BETWEEN 1 AND 200
    OR p_actor_ref IS NULL OR p_actor_ref NOT LIKE 'npc-director:%'
    OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240
    OR p_expected_tick IS NULL OR p_expected_tick<0 THEN
    RAISE EXCEPTION 'canonical person, owner source/version, NPC Director actor, BP30 authority and reason are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(
    'BP03:PERSON-DETAIL:'||p_person_id||':'||p_source_ref||':'||p_source_version,0
  ));

  SELECT person_id INTO v_person
  FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'canonical BP03 person does not exist';
  END IF;

  SELECT promotion_id INTO v_promotion_id
  FROM sw_people.person_detail_promotion
  WHERE person_id=p_person_id
    AND source_ref=p_source_ref
    AND source_version=p_source_version;
  IF FOUND THEN
    RETURN v_promotion_id;
  END IF;

  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_tick IS NULL OR v_tick<0 THEN
    RAISE EXCEPTION 'canonical simulation tick is unavailable for BP03 promotion';
  END IF;
  IF v_tick<>p_expected_tick THEN
    RAISE EXCEPTION 'BP03 promotion tick differs from the current canonical world tick';
  END IF;

  SELECT event_type_id INTO v_event_type
  FROM sw_core.event_type WHERE event_code='BP03_PERSON_DETAIL_PROMOTED';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP03 person-detail promotion event type is missing';
  END IF;

  v_idempotency_key := 'bp03:person-detail:'||p_person_id||':'||
    substr(md5(p_source_ref||':'||p_source_version),1,24);
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,
    subject_kind,subject_id,source_ref,attributes
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,v_idempotency_key,
    'person',p_person_id,p_source_ref,
    jsonb_build_object(
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'source_version',p_source_version,
      'detail_level','FULL'
    )
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
  RETURNING event_id INTO v_event_id;

  IF v_event_id IS NULL THEN
    SELECT event_id INTO v_event_id
    FROM sw_core.simulation_event WHERE idempotency_key=v_idempotency_key;
  END IF;

  INSERT INTO sw_people.person_detail_promotion(
    person_id,source_ref,source_version,actor_ref,authority_ref,reason,
    effective_tick,last_event_id
  ) VALUES (
    p_person_id,p_source_ref,p_source_version,p_actor_ref,p_authority_ref,p_reason,
    v_tick,v_event_id
  )
  RETURNING promotion_id INTO v_promotion_id;

  RETURN v_promotion_id;
END
$fn$;

ALTER FUNCTION sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)
  OWNER TO sw_people_owner;

CREATE FUNCTION sw_people.is_person_detail_promoted(p_person_id integer)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $fn$
  SELECT EXISTS(
    SELECT 1 FROM sw_people.person_detail_promotion
    WHERE person_id=p_person_id
  )
$fn$;

ALTER FUNCTION sw_people.is_person_detail_promoted(integer) OWNER TO sw_people_owner;

REVOKE ALL ON TABLE sw_people.person_detail_promotion FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.is_person_detail_promoted(integer)
  FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_people TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_people.is_person_detail_promoted(integer)
  TO sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_people.person_detail_status TO sw_game_command,sw_game_readonly;

COMMENT ON TABLE sw_people.person_detail_promotion IS
  'Append-only BP03 record that a canonical person has reached FULL detail status; promotions are monotonic and never downgraded.';
COMMENT ON FUNCTION sw_people.promote_person_detail(integer,text,text,text,text,text,bigint) IS
  'Trusted BP16/NPC Director adapter operation. Caller must first enforce BP42 write access and BP30 person-scoped authority.';
COMMENT ON FUNCTION sw_people.is_person_detail_promoted(integer) IS
  'Narrow boolean BP03 reader; exposes no personal profile or source content.';

DO $verify$
BEGIN
  IF (SELECT pg_get_userbyid(proowner) FROM pg_proc
       WHERE oid='sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)'::regprocedure)
       <> 'sw_people_owner'
     OR NOT has_table_privilege('sw_people_owner','sw_core.simulation_event','INSERT')
     OR NOT has_table_privilege('sw_people_owner','sw_core.simulation_event','SELECT')
     OR NOT has_table_privilege('sw_people_owner','sw_core.event_type','SELECT')
     OR NOT has_table_privilege('sw_people_owner','sw_runtime.state','SELECT')
     OR NOT has_sequence_privilege('sw_people_owner','sw_core.simulation_event_event_id_seq','USAGE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('public',
       'sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_people.is_person_detail_promoted(integer)','EXECUTE') IS FALSE
     OR has_table_privilege('sw_game_command','sw_people.person_detail_promotion','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_people.person_detail_promotion','SELECT') THEN
    RAISE EXCEPTION 'BP03 person-detail promotion ACL verification failed';
  END IF;
END
$verify$;

RESET ROLE;
COMMIT;

\set ON_ERROR_STOP on

BEGIN;
SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('BP03_TEST_PERSON_CREATED','Disposable BP03 person fixture')
ON CONFLICT (event_code) DO NOTHING;
WITH event_row AS (
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,
    subject_kind,subject_id,source_ref,attributes
  )
  SELECT event_type_id,transaction_timestamp(),1,
         'bp03-test-person-created:1','person',1,
         'fixture:person:1','{}'::jsonb
  FROM sw_core.event_type WHERE event_code='BP03_TEST_PERSON_CREATED'
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
  RETURNING event_id
)
SELECT count(*) FROM event_row;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;
INSERT INTO sw_people.person(person_id) VALUES (1) ON CONFLICT (person_id) DO NOTHING;
RESET ROLE;

SET LOCAL ROLE sw_game_command;
DO $test$
DECLARE first_promotion bigint; replay_promotion bigint; second_source bigint;
BEGIN
  first_promotion := sw_people.promote_person_detail(
    1,'BP19:PERSON:1','BP19:OWNER-V1','npc-director:bp16',
    'BP30:AUTH:PERSON-DETAIL-1','Investigation identified a relevant person',700
  );
  replay_promotion := sw_people.promote_person_detail(
    1,'BP19:PERSON:1','BP19:OWNER-V1','npc-director:bp16',
    'BP30:AUTH:PERSON-DETAIL-1','Investigation identified a relevant person',700
  );
  IF first_promotion<>replay_promotion THEN
    RAISE EXCEPTION 'BP03 person promotion replay created a duplicate';
  END IF;
  second_source := sw_people.promote_person_detail(
    1,'BP21:PERSON:1','BP21:OWNER-V2','npc-director:bp16',
    'BP30:AUTH:PERSON-DETAIL-2','Second owner source confirmed the same person',700
  );
  IF second_source=first_promotion THEN
    RAISE EXCEPTION 'distinct source evidence did not create its own audit record';
  END IF;
  IF NOT sw_people.is_person_detail_promoted(1) THEN
    RAISE EXCEPTION 'person did not become persistently FULL';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_people.person_detail_status
    WHERE person_id=1 AND detail_level='FULL'
      AND promotion_evidence_count=2
  ) THEN
    RAISE EXCEPTION 'person detail status did not retain both source promotions';
  END IF;
  BEGIN
    PERFORM sw_people.promote_person_detail(
      1,'BP19:PERSON:1','BP19:OWNER-V1','player',
      'BP30:AUTH:PLAYER','Player cannot impersonate NPC Director',700
    );
    RAISE EXCEPTION 'player actor unexpectedly promoted person detail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='player actor unexpectedly promoted person detail' THEN RAISE; END IF;
  END;
END
$test$;
RESET ROLE;

SET LOCAL ROLE sw_game_readonly;
DO $acl$
BEGIN
  IF NOT sw_people.is_person_detail_promoted(1) THEN
    RAISE EXCEPTION 'read-only promotion status predicate failed';
  END IF;
  IF has_function_privilege('sw_game_readonly',
       'sw_people.promote_person_detail(integer,text,text,text,text,text,bigint)','EXECUTE')
     OR has_table_privilege('sw_game_readonly',
       'sw_people.person_detail_promotion','SELECT') THEN
    RAISE EXCEPTION 'read-only role has write or underlying table access';
  END IF;
END
$acl$;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;
DO $immutable$
BEGIN
  BEGIN
    UPDATE sw_people.person_detail_promotion
      SET reason='tampered' WHERE person_id=1;
    RAISE EXCEPTION 'promotion UPDATE unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='promotion UPDATE unexpectedly succeeded' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_people.person_detail_promotion WHERE person_id=1;
    RAISE EXCEPTION 'promotion DELETE unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='promotion DELETE unexpectedly succeeded' THEN RAISE; END IF;
  END;
END
$immutable$;
RESET ROLE;

ROLLBACK;

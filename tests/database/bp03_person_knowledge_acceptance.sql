\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE bp03_test_source_event(event_id bigint) ON COMMIT DROP;
GRANT SELECT ON pg_temp.bp03_test_source_event TO sw_game_command;
GRANT INSERT ON pg_temp.bp03_test_source_event TO sw_core_owner;
SET LOCAL ROLE sw_core_owner;
INSERT INTO sw_core.event_type(event_code,description)
VALUES ('BP03_TEST_KNOWLEDGE_SOURCE','Disposable knowledge source event')
ON CONFLICT(event_code) DO NOTHING;
INSERT INTO sw_core.simulation_event(
 event_type_id,occurred_at,world_tick,idempotency_key,subject_kind,subject_id,source_ref,attributes
)
SELECT event_type_id,transaction_timestamp(),700,'bp03-test-knowledge-source-2',
 'person',2,'fixture:knowledge-source:person-2','{}'::jsonb
FROM sw_core.event_type WHERE event_code='BP03_TEST_KNOWLEDGE_SOURCE'
ON CONFLICT(idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
INSERT INTO pg_temp.bp03_test_source_event(event_id)
SELECT event_id FROM sw_core.simulation_event
WHERE idempotency_key='bp03-test-knowledge-source-2';
RESET ROLE;

SET LOCAL ROLE sw_game_command;
DO $knowledge$
DECLARE first_id bigint; replay_id bigint; v_source_event_id bigint;
BEGIN
 SELECT event_id INTO STRICT v_source_event_id FROM pg_temp.bp03_test_source_event;
 first_id := sw_people.record_person_knowledge(
  1,'received','SW-INFO:BP03-TEST:STATEMENT-01',v_source_event_id,2,700,0.850,
  'BP03-KNOWLEDGE:TEST:RECEIVED-01',
  'npc-director:00000000-0000-4000-8000-000000000001','Disposable acceptance fact'
 );
 replay_id := sw_people.record_person_knowledge(
  1,'received','SW-INFO:BP03-TEST:STATEMENT-01',v_source_event_id,2,700,0.850,
  'BP03-KNOWLEDGE:TEST:RECEIVED-01',
  'npc-director:00000000-0000-4000-8000-000000000001','Idempotent replay'
 );
 IF first_id<>replay_id THEN RAISE EXCEPTION 'knowledge replay created a duplicate'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_people.person_knowledge_item
  WHERE knowledge_id=first_id AND person_id=1 AND source_person_id=2
   AND person_knowledge_item.source_event_id=v_source_event_id AND acquired_tick=700
   AND recorded_tick=700 AND confidence=0.850
 ) THEN RAISE EXCEPTION 'knowledge provenance/chronology mismatch'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_people.person_knowledge_summary
  WHERE person_id=1 AND knowledge_item_count=1 AND latest_acquisition_tick=700
 ) THEN RAISE EXCEPTION 'knowledge summary mismatch'; END IF;
 BEGIN
  PERFORM sw_people.record_person_knowledge(1,'received','SW-INFO:BP03-TEST:FUTURE',
   v_source_event_id,2,701,0.5,'BP03-KNOWLEDGE:TEST:FUTURE',
   'npc-director:00000000-0000-4000-8000-000000000001','Future');
  RAISE EXCEPTION 'future acquisition was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='future acquisition was accepted' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM sw_people.record_person_knowledge(1,'received','hidden_truth:case:1',
   v_source_event_id,2,700,0.5,'BP03-KNOWLEDGE:TEST:HIDDEN',
   'npc-director:00000000-0000-4000-8000-000000000001','Hidden truth');
  RAISE EXCEPTION 'hidden truth reference was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='hidden truth reference was accepted' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM sw_people.record_person_knowledge(1,'received','SW-INFO:BP03-TEST:BAD-ACTOR',
   v_source_event_id,2,700,0.5,'BP03-KNOWLEDGE:TEST:BAD-ACTOR',
   'test:untrusted','Untrusted');
  RAISE EXCEPTION 'untrusted actor was accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='untrusted actor was accepted' THEN RAISE; END IF;
 END;
END
$knowledge$;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;
DO $immutable$
BEGIN
 BEGIN
  UPDATE sw_people.person_knowledge_item SET confidence=0.1
  WHERE source_ref='BP03-KNOWLEDGE:TEST:RECEIVED-01';
  RAISE EXCEPTION 'knowledge UPDATE unexpectedly succeeded';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='knowledge UPDATE unexpectedly succeeded' THEN RAISE; END IF;
 END;
 BEGIN
  DELETE FROM sw_people.person_knowledge_item
  WHERE source_ref='BP03-KNOWLEDGE:TEST:RECEIVED-01';
  RAISE EXCEPTION 'knowledge DELETE unexpectedly succeeded';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='knowledge DELETE unexpectedly succeeded' THEN RAISE; END IF;
 END;
END
$immutable$;
RESET ROLE;
ROLLBACK;

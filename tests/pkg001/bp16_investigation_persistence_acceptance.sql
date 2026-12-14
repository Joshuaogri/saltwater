-- BP16 disposable PostgreSQL durability, replay, concurrency-version and audit acceptance.
BEGIN;

SELECT * FROM sw_police.register_case_record(
 'SW-CASE-BP16-TEST','BP16 persistence acceptance case','BP16 disposable acceptance',
 'npc-director:case-owner','{}'::text[],NULL,'player',70000,
 'acceptance:bp16:case','bp16:case:create'
);

SELECT * FROM sw_police.save_investigation_snapshot(
 'INV-BP16-TEST','SW-CASE-BP16-TEST',0,
 '{
   "investigation_id":"INV-BP16-TEST","case_id":"SW-CASE-BP16-TEST",
   "title":"BP16 persistence acceptance","status":"OPEN","created_by":"player",
   "created_tick":70001,"version":1,"source_refs":["BP23:EXHIBIT-1"],
   "tasks":[],"items":[{"record_id":"LEAD-1","kind":"LEAD","status":"UNASSESSED",
     "created_by":"player","created_tick":70001,
     "attributes":{"description":"Unverified source account"}}],
   "events":[{"event_id":"INV-BP16-TEST:E001","kind":"INVESTIGATION_OPENED",
     "actor_ref":"player","tick":70001,"reason":"Investigation opened","subject_ref":null,
     "source_refs":[]}]
 }'::jsonb,'player',70001,'Initial investigation checkpoint',
 ARRAY['BP23:EXHIBIT-1'],'bp16:inv:create'
);

DO $bp16$
DECLARE v_version integer; v_replayed boolean; v_count integer;
BEGIN
 SELECT record_version INTO v_version FROM sw_police.investigation_record
  WHERE investigation_id='INV-BP16-TEST';

 IF v_version<>1 THEN RAISE EXCEPTION 'BP16 initial version mismatch'; END IF;

 -- Unknown BP15 parent is rejected rather than creating an orphan investigation.
 BEGIN
  PERFORM * FROM sw_police.save_investigation_snapshot(
   'INV-BP16-ORPHAN','SW-CASE-DOES-NOT-EXIST',0,
   '{"investigation_id":"INV-BP16-ORPHAN","case_id":"SW-CASE-DOES-NOT-EXIST",
     "title":"Orphan","status":"OPEN","created_by":"player","created_tick":70001,
     "version":1,"source_refs":[],"tasks":[],"items":[],"events":[
       {"event_id":"INV-BP16-ORPHAN:E001","kind":"INVESTIGATION_OPENED",
        "actor_ref":"player","tick":70001,"reason":"Open","subject_ref":null,"source_refs":[]}]}'::jsonb,
   'player',70001,'Unknown parent rejection',ARRAY[]::text[],'bp16:orphan'
  );
  RAISE EXCEPTION 'BP16 unknown BP15 case unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP16 unknown BP15 case unexpectedly accepted' THEN RAISE; END IF;
 END;

 -- A persisted investigation cannot be reassigned to another BP15 case.
 BEGIN
  PERFORM * FROM sw_police.save_investigation_snapshot(
   'INV-BP16-TEST','SW-CASE-OTHER',1,
   '{"investigation_id":"INV-BP16-TEST","case_id":"SW-CASE-OTHER",
     "title":"Wrong parent","status":"OPEN","created_by":"player","created_tick":70001,
     "version":2,"source_refs":[],"tasks":[],"items":[],"events":[
       {"event_id":"INV-BP16-TEST:E001","kind":"INVESTIGATION_OPENED",
        "actor_ref":"player","tick":70001,"reason":"Open","subject_ref":null,"source_refs":[]}]}'::jsonb,
   'player',70002,'Attempt case reassignment',ARRAY[]::text[],'bp16:case:reassign'
  );
  RAISE EXCEPTION 'BP16 case reassignment unexpectedly succeeded';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP16 case reassignment unexpectedly succeeded' THEN RAISE; END IF;
 END;

 SELECT record_version,replayed INTO v_version,v_replayed
 FROM sw_police.save_investigation_snapshot(
  'INV-BP16-TEST','SW-CASE-BP16-TEST',0,
  '{
   "investigation_id":"INV-BP16-TEST","case_id":"SW-CASE-BP16-TEST",
   "title":"BP16 persistence acceptance","status":"OPEN","created_by":"player",
   "created_tick":70001,"version":1,"source_refs":["BP23:EXHIBIT-1"],
   "tasks":[],"items":[{"record_id":"LEAD-1","kind":"LEAD","status":"UNASSESSED",
     "created_by":"player","created_tick":70001,
     "attributes":{"description":"Unverified source account"}}],
   "events":[{"event_id":"INV-BP16-TEST:E001","kind":"INVESTIGATION_OPENED",
     "actor_ref":"player","tick":70001,"reason":"Investigation opened","subject_ref":null,
     "source_refs":[]}]
  }'::jsonb,'player',70001,'Initial investigation checkpoint',
  ARRAY['BP23:EXHIBIT-1'],'bp16:inv:create'
 );
 IF v_version<>1 OR NOT v_replayed THEN RAISE EXCEPTION 'BP16 idempotent replay failed'; END IF;

 BEGIN
  PERFORM * FROM sw_police.save_investigation_snapshot(
   'INV-BP16-TEST','SW-CASE-BP16-TEST',0,
   '{"investigation_id":"INV-BP16-TEST","case_id":"SW-CASE-BP16-TEST",
     "title":"BP16 persistence acceptance","status":"ACTIVE","created_by":"player",
     "created_tick":70001,"version":2,"source_refs":["BP23:EXHIBIT-1"],
     "tasks":[],"items":[],"events":[]}'::jsonb,
   'player',70002,'Stale update',ARRAY['BP23:EXHIBIT-1'],'bp16:stale'
  );
  RAISE EXCEPTION 'BP16 stale version unexpectedly succeeded';
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM='BP16 stale version unexpectedly succeeded' THEN RAISE; END IF;
 END;

 SELECT count(*) INTO v_count FROM sw_police.investigation_event
  WHERE investigation_id='INV-BP16-TEST';
 IF v_count<>1 THEN RAISE EXCEPTION 'BP16 replay duplicated event history'; END IF;
END
$bp16$;

SELECT * FROM sw_police.save_investigation_snapshot(
 'INV-BP16-TEST','SW-CASE-BP16-TEST',1,
 '{
   "investigation_id":"INV-BP16-TEST","case_id":"SW-CASE-BP16-TEST",
   "title":"BP16 persistence acceptance","status":"ACTIVE","created_by":"player",
   "created_tick":70001,"version":2,"source_refs":["BP23:EXHIBIT-1","BP24:REPORT-1"],
   "tasks":[],"items":[{"record_id":"LEAD-1","kind":"LEAD","status":"ACTIVE",
     "created_by":"player","created_tick":70001,
     "attributes":{"description":"Unverified source account","reviewed":true}}],
   "events":[{"event_id":"INV-BP16-TEST:E001","kind":"INVESTIGATION_OPENED",
     "actor_ref":"player","tick":70001,"reason":"Investigation opened","subject_ref":null,
     "source_refs":[]}]
 }'::jsonb,'player',70002,'Add source and update lead state',
 ARRAY['BP23:EXHIBIT-1','BP24:REPORT-1'],'bp16:inv:update'
);

DO $bp16$
DECLARE v_version integer; v_state text; v_count integer;
BEGIN
 SELECT record_version,investigation_state INTO v_version,v_state
 FROM sw_police.investigation_record WHERE investigation_id='INV-BP16-TEST';
 IF v_version<>2 OR v_state<>'ACTIVE' THEN RAISE EXCEPTION 'BP16 durable update/readback failed'; END IF;
 SELECT count(*) INTO v_count FROM sw_police.investigation_event
  WHERE investigation_id='INV-BP16-TEST';
 IF v_count<>2 THEN RAISE EXCEPTION 'BP16 append-only history count mismatch'; END IF;
 BEGIN
  UPDATE sw_police.investigation_event SET reason='tampered'
   WHERE investigation_id='INV-BP16-TEST';
  RAISE EXCEPTION 'BP16 event mutation unexpectedly succeeded';
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM='BP16 event mutation unexpectedly succeeded' THEN RAISE; END IF;
 END;
END
$bp16$;

SET LOCAL ROLE sw_game_readonly;
SELECT investigation_id,record_version FROM sw_police.investigation_record
 WHERE investigation_id='INV-BP16-TEST';
RESET ROLE;

ROLLBACK;

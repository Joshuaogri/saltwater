\\set ON_ERROR_STOP on
BEGIN;
-- Bring the disposable runtime to its normal command-capable state.
UPDATE sw_runtime.state SET state=1,player_present=false
 WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0;
UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false
 WHERE singleton=1 AND state=1 AND bootstrap_open=true AND world_tick=0;

DO $bp03_production_0054_0055$
DECLARE
 v_recipient integer; v_source integer; v_source_event bigint;
 v_knowledge bigint; v_knowledge_retry bigint;
 v_claim1 bigint; v_claim_retry bigint; v_claim2 bigint;
 v_bad boolean;
BEGIN
 v_recipient:=sw_people.create_person('Morgan','Recipient','BP03-PROD-0054-RECIPIENT','test:bp03','Disposable production migration recipient');
 v_source:=sw_people.create_person('Avery','Source','BP03-PROD-0054-SOURCE','test:bp03','Disposable production migration source');
 SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_source;

 -- 0054: source-aware knowledge, idempotent replay, projection and append-only guard.
 v_knowledge:=sw_people.record_person_knowledge(v_recipient,'received',
  'SW-INFO:PRODUCTION-FIXTURE:01',v_source_event,v_source,0,0.875,
  'BP03-PROD-KNOWLEDGE:01','test:bp03','Disposable production migration acceptance');
 v_knowledge_retry:=sw_people.record_person_knowledge(v_recipient,'received',
  'SW-INFO:PRODUCTION-FIXTURE:01',v_source_event,v_source,0,0.875,
  'BP03-PROD-KNOWLEDGE:01','test:bp03','Disposable production migration acceptance');
 IF v_knowledge<>v_knowledge_retry THEN RAISE EXCEPTION '0054 idempotent replay returned a different identity'; END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_knowledge_item
  WHERE knowledge_id=v_knowledge AND person_id=v_recipient AND source_event_id=v_source_event
   AND source_person_id=v_source AND acquired_tick=0 AND recorded_tick=0 AND confidence=0.875) THEN
  RAISE EXCEPTION '0054 did not preserve knowledge provenance and chronology';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_knowledge_summary
  WHERE person_id=v_recipient AND knowledge_item_count=1 AND latest_acquisition_tick=0) THEN
  RAISE EXCEPTION '0054 summary projection failed';
 END IF;
 v_bad:=false;
 BEGIN
  PERFORM sw_people.record_person_knowledge(v_recipient,'observed','SW-INFO:FUTURE',
   v_source_event,v_source,1,0.5,'BP03-PROD-KNOWLEDGE:FUTURE','test:bp03','Future tick must be rejected');
 EXCEPTION WHEN raise_exception THEN v_bad:=true;
 END;
 IF NOT v_bad THEN RAISE EXCEPTION '0054 accepted future knowledge'; END IF;
 v_bad:=false;
 BEGIN
  UPDATE sw_people.person_knowledge_item SET confidence=0.1 WHERE knowledge_id=v_knowledge;
 EXCEPTION WHEN raise_exception THEN v_bad:=true;
 END;
 IF NOT v_bad THEN RAISE EXCEPTION '0054 allowed knowledge history mutation'; END IF;

 -- 0055: bounded attribute claims, idempotency, supersession and current projection.
 v_claim1:=sw_people.record_person_attribute_claim(v_recipient,'age_range',
  '{"minimum":28,"maximum":34}'::jsonb,'estimated',0.65,0,v_source_event,NULL,
  'BP03-PROD-CLAIM:AGE-01','test:bp03','Initial estimated age range');
 v_claim_retry:=sw_people.record_person_attribute_claim(v_recipient,'age_range',
  '{"minimum":28,"maximum":34}'::jsonb,'estimated',0.65,0,v_source_event,NULL,
  'BP03-PROD-CLAIM:AGE-01','test:bp03','Initial estimated age range');
 IF v_claim1<>v_claim_retry THEN RAISE EXCEPTION '0055 idempotent replay returned a different identity'; END IF;
 v_claim2:=sw_people.record_person_attribute_claim(v_recipient,'age_range',
  '{"minimum":31,"maximum":37}'::jsonb,'disputed',0.4,0,v_source_event,v_claim1,
  'BP03-PROD-CLAIM:AGE-02','test:bp03','Conflicting estimate supersedes earlier estimate');
 IF v_claim1=v_claim2 THEN RAISE EXCEPTION '0055 collapsed distinct claims'; END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_attribute_claim_current
  WHERE claim_id=v_claim2 AND attribute_code='age_range')
  OR EXISTS(SELECT 1 FROM sw_people.person_attribute_claim_current WHERE claim_id=v_claim1) THEN
  RAISE EXCEPTION '0055 current-claim projection did not respect supersession';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_attribute_claim_summary
  WHERE person_id=v_recipient AND attribute_code='age_range'
   AND claim_count=2 AND disputed_claim_count=1) THEN
  RAISE EXCEPTION '0055 claim summary did not reconcile';
 END IF;
 v_bad:=false;
 BEGIN
  PERFORM sw_people.record_person_attribute_claim(v_recipient,'health_event_ref',
   '{"event_ref":"BP24:FIXTURE"}'::jsonb,'reported',0.5,0,v_source_event,NULL,
   'BP03-PROD-CLAIM:OUT-OF-CATALOG','test:bp03','Production migration catalog must remain bounded');
 EXCEPTION WHEN raise_exception THEN v_bad:=true;
 END;
 IF NOT v_bad THEN RAISE EXCEPTION '0055 accepted an attribute outside its production catalogue'; END IF;
 v_bad:=false;
 BEGIN
  UPDATE sw_people.person_attribute_claim SET confidence=0.99 WHERE claim_id=v_claim2;
 EXCEPTION WHEN raise_exception THEN v_bad:=true;
 END;
 IF NOT v_bad THEN RAISE EXCEPTION '0055 allowed attribute claim mutation'; END IF;

 IF NOT has_function_privilege('sw_game_command',
  'sw_people.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)','EXECUTE')
 OR NOT has_function_privilege('sw_game_command',
  'sw_people.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)','EXECUTE') THEN
  RAISE EXCEPTION '0054/0055 command role lacks expected writer execution';
 END IF;
 IF has_table_privilege('sw_game_command','sw_people.person_knowledge_item','INSERT')
 OR has_table_privilege('sw_game_command','sw_people.person_attribute_claim','INSERT') THEN
  RAISE EXCEPTION '0054/0055 command role unexpectedly has direct table INSERT';
 END IF;
END
$bp03_production_0054_0055$;
ROLLBACK;

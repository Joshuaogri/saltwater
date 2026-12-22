-- Disposable acceptance for BP33 proposal 0288.
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;
DO $test$
DECLARE
 v_person integer;
 v_id text;
 v_status text;
 v_replayed boolean;
BEGIN
 v_person:=sw_people.create_person('BP33','Evidence','bp33:evidence:person','test:bp33','disposable candidate evidence fixture');

 SELECT evidence_id,verification_status,replayed INTO v_id,v_status,v_replayed
 FROM sw_hr.record_civilian_candidate_evidence(
  'EVID-EXP-1',v_person,'OCC-RET-001','experience',4.5,NULL,'verified',
  'document:employment-history-1','source_documented',20,'npc-director:hr',
  20,'npc-director:hr','Employer history checked against supplied records',NULL,'bp33:evidence:exp:1'
 );
 IF v_id<>'EVID-EXP-1' OR v_status<>'verified' OR v_replayed THEN
  RAISE EXCEPTION 'verified experience evidence was not recorded';
 END IF;

 SELECT evidence_id,verification_status,replayed INTO v_id,v_status,v_replayed
 FROM sw_hr.record_civilian_candidate_evidence(
  'EVID-EXP-1',v_person,'OCC-RET-001','experience',4.5,NULL,'verified',
  'document:employment-history-1','source_documented',20,'npc-director:hr',
  20,'npc-director:hr','Employer history checked against supplied records',NULL,'bp33:evidence:exp:1'
 );
 IF NOT v_replayed THEN RAISE EXCEPTION 'candidate evidence replay was not idempotent'; END IF;

 PERFORM sw_hr.record_civilian_candidate_evidence(
  'EVID-QUAL-1',v_person,'OCC-RET-001','qualification',NULL,'CERT-FOOD-SAFETY-L2','verified',
  'issuer:training-board:cert-77','source_documented',21,'npc-director:hr',
  21,'npc-director:hr','Issuer reference verified',NULL,'bp33:evidence:qual:1'
 );

 PERFORM sw_hr.record_civilian_candidate_evidence(
  'EVID-PENDING-1',v_person,'OCC-RET-001','qualification',NULL,'CERT-RETAIL-OPS','pending',
  'document:certificate-pending','source_documented',22,'npc-director:hr',
  NULL,NULL,NULL,NULL,'bp33:evidence:pending:1'
 );

 IF (SELECT count(*) FROM sw_hr.civilian_candidate_evidence
     WHERE person_id=v_person AND verification_status='verified')<>2
 THEN RAISE EXCEPTION 'verified candidate evidence projection is incorrect'; END IF;

 BEGIN
  UPDATE sw_hr.civilian_candidate_evidence SET verification_status='rejected'
   WHERE evidence_id='EVID-EXP-1';
  RAISE EXCEPTION 'candidate evidence update unexpectedly succeeded';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='candidate evidence update unexpectedly succeeded' THEN RAISE; END IF;
 END;

 BEGIN
  PERFORM sw_hr.record_civilian_candidate_evidence(
   'EVID-UNKNOWN',999999,'OCC-RET-001','experience',2,NULL,'verified',
   'document:unknown','source_documented',23,'npc-director:hr',
   23,'npc-director:hr','invalid person',NULL,'bp33:evidence:unknown'
  );
  RAISE EXCEPTION 'unknown BP03 person unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='unknown BP03 person unexpectedly accepted' THEN RAISE; END IF;
 END;

 IF has_table_privilege('public','sw_hr.civilian_candidate_evidence','SELECT')
   OR has_table_privilege('sw_game_command','sw_hr.civilian_candidate_evidence','INSERT')
   OR NOT has_function_privilege('sw_game_command',
    'sw_hr.record_civilian_candidate_evidence(text,integer,text,text,numeric,text,text,text,text,bigint,text,bigint,text,text,text,text)','EXECUTE')
   OR has_function_privilege('public',
    'sw_hr.record_civilian_candidate_evidence(text,integer,text,text,numeric,text,text,text,text,bigint,text,bigint,text,text,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'candidate evidence privileges are not restricted'; END IF;
END
$test$;
ROLLBACK;

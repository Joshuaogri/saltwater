-- Disposable BP13 PostgreSQL acceptance. The DO block deliberately rolls back every fixture.
DO $bp13_acceptance$
DECLARE root sw_crime.classification_decision%ROWTYPE;
        successor sw_crime.classification_decision%ROWTYPE;
        noncrime sw_crime.classification_decision%ROWTYPE;
        unclassified sw_crime.classification_decision%ROWTYPE;
        n integer;
BEGIN
 IF (SELECT count(*) FROM sw_crime.classification_category WHERE category_kind='crime')<>29 THEN
  RAISE EXCEPTION 'Expected 29 BP13 crime categories';
 END IF;
 IF (SELECT count(*) FROM sw_crime.classification_category WHERE category_kind='non_crime')<>8 THEN
  RAISE EXCEPTION 'Expected 8 BP13 non-crime categories';
 END IF;
 IF (SELECT count(*) FROM sw_crime.crime_family)<>196 THEN
  RAISE EXCEPTION 'Expected 196 BP13 gameplay families';
 END IF;
 IF (SELECT count(*) FROM sw_crime.bp13_schema_migration)<>5 THEN
  RAISE EXCEPTION 'Expected BP13 migration ledger 5/5';
 END IF;
 root:=sw_crime.record_classification('BP13-TEST-ROOT','occurrence','bp13-test:occurrence-1',NULL,'THEFT','THEFT-F01','PROVISIONAL','npc-director:acceptance','test root',1,NULL);
 successor:=sw_crime.record_classification('BP13-TEST-REVISION','occurrence','bp13-test:occurrence-1',NULL,'FRAUD','FRAUD-F01','CONFIRMED','player','test reclassification',2,'BP13-TEST-ROOT');
 noncrime:=sw_crime.record_classification('BP13-TEST-NONCRIME','other','bp13-test:other-1',NULL,'FALSE_ALARM',NULL,'PROVISIONAL','npc-director:acceptance','test non-crime',2,NULL);
 unclassified:=sw_crime.record_classification('BP13-TEST-UNCLASSIFIED','other','bp13-test:other-2',NULL,NULL,NULL,'PROVISIONAL','npc-director:acceptance','test unclassified',2,NULL);
 SELECT count(*) INTO n FROM sw_crime.classification_history WHERE source_ref IN('bp13-test:occurrence-1','bp13-test:other-1','bp13-test:other-2');
 IF n<>4 THEN RAISE EXCEPTION 'BP13 history expected 4 rows, got %',n; END IF;
 SELECT count(*) INTO n FROM sw_crime.current_classification WHERE source_ref IN('bp13-test:occurrence-1','bp13-test:other-1','bp13-test:other-2');
 IF n<>3 THEN RAISE EXCEPTION 'BP13 current expected 3 rows, got %',n; END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_crime.classification_history WHERE decision_ref='BP13-TEST-REVISION' AND family_label IS NOT NULL) THEN
  RAISE EXCEPTION 'BP13 family label missing from history';
 END IF;
 BEGIN
  PERFORM sw_crime.record_classification('BP13-TEST-HIDDEN','occurrence','BP14:hidden-truth:1',NULL,'THEFT',NULL,'PROVISIONAL','npc-director:acceptance','forbidden',3,NULL);
  RAISE EXCEPTION 'BP13 hidden-truth firewall failed';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP13 hidden-truth firewall failed' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM sw_crime.record_classification('BP13-TEST-WRONG-FAMILY','occurrence','bp13-test:wrong-family',NULL,'THEFT','FRAUD-F01','PROVISIONAL','npc-director:acceptance','bad family',3,NULL);
  RAISE EXCEPTION 'BP13 family/category guard failed';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP13 family/category guard failed' THEN RAISE; END IF;
 END;
 BEGIN
  UPDATE sw_crime.classification_decision SET reason='tampered' WHERE decision_ref='BP13-TEST-ROOT';
  RAISE EXCEPTION 'BP13 append-only guard failed';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP13 append-only guard failed' THEN RAISE; END IF;
 END;
 RAISE EXCEPTION USING ERRCODE='ZX001',MESSAGE='rollback BP13 disposable fixtures';
EXCEPTION WHEN SQLSTATE 'ZX001' THEN NULL;
END
$bp13_acceptance$;

DO $bp13_postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM sw_crime.classification_decision WHERE decision_ref LIKE 'BP13-TEST-%') THEN
  RAISE EXCEPTION 'BP13 disposable acceptance fixtures were not rolled back';
 END IF;
 IF has_table_privilege('sw_game_command','sw_crime.classification_decision','INSERT')
    OR has_table_privilege('sw_game_command','sw_crime.classification_decision','UPDATE')
    OR has_table_privilege('sw_game_command','sw_crime.classification_decision','DELETE')
    OR has_table_privilege('sw_game_command','sw_crime.classification_decision','TRUNCATE') THEN
  RAISE EXCEPTION 'Game command role has direct BP13 decision DML';
 END IF;
 IF NOT has_function_privilege('sw_game_command','sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text)','EXECUTE') THEN
  RAISE EXCEPTION 'Game command role lacks controlled BP13 writer';
 END IF;
 IF has_function_privilege('public','sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text)','EXECUTE') THEN
  RAISE EXCEPTION 'BP13 writer is executable by PUBLIC';
 END IF;
 IF NOT has_table_privilege('sw_game_command','sw_crime.bp13_incident_classification_source','SELECT') THEN
  RAISE EXCEPTION 'Game command role cannot read BP13 incident source projection';
 END IF;
 IF has_table_privilege('sw_game_command','sw_incident.incident','SELECT') THEN
  RAISE EXCEPTION 'Game command role has direct BP12 incident table access';
 END IF;
 IF NOT has_table_privilege('sw_game_readonly','sw_crime.current_classification','SELECT') THEN
  RAISE EXCEPTION 'Read-only role cannot read BP13 current view';
 END IF;
END
$bp13_postflight$;

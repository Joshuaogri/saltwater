-- BP44 disposable PostgreSQL persistence and lifecycle acceptance.
BEGIN;
INSERT INTO sw_change_control.decision_record
(decision_id,question,outcome,authority_ref,affected_divisions,evidence_refs,content_sha256)
VALUES ('BP44-TEST-DECISION','Does the test change proceed?','Proceed in disposable test only','test-authority',ARRAY['BP44'],ARRAY['test-evidence'],repeat('a',64));
INSERT INTO sw_change_control.change_request
(change_id,requester_ref,reason,change_class,scope,affected_divisions,proposed_content_sha256,source_ref)
VALUES ('BP44-TEST-CHANGE','test-requester','Exercise persistent lifecycle','documentation','[{"path":"docs/test.md"}]'::jsonb,ARRAY['BP44'],repeat('b',64),'test-source');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason)
VALUES ('BP44-TEST-CHANGE','proposed','test-actor','test-authority','proposal recorded');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason)
VALUES ('BP44-TEST-CHANGE','triaged','test-actor','test-authority','triage complete');
INSERT INTO sw_change_control.change_impact_assessment(change_id,assessor_ref,impact_summary,evidence_refs)
VALUES ('BP44-TEST-CHANGE','test-assessor','{"risk":"low","storage":"additive"}'::jsonb,ARRAY['impact-evidence']);
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason,evidence_refs)
VALUES ('BP44-TEST-CHANGE','impact_assessed','test-actor','test-authority','impact assessed',ARRAY['impact-evidence']);
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason)
VALUES ('BP44-TEST-CHANGE','pending_approval','test-actor','test-authority','submitted for approval');
INSERT INTO sw_change_control.change_approval(change_id,approved_content_sha256,outcome,approver_ref,authority_ref,rationale,approval_ref)
VALUES ('BP44-TEST-CHANGE',repeat('b',64),'approved','test-approver','test-authority','Disposable acceptance only','test-approval');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason,evidence_refs)
VALUES ('BP44-TEST-CHANGE','approved','test-actor','test-authority','approved exact content hash',ARRAY['test-approval']);
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','scheduled','test-actor','test-authority','scheduled');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','implemented','test-actor','test-authority','implemented');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','tested','test-actor','test-authority','tested');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','verified','test-actor','test-authority','verified');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','released','test-actor','test-authority','released');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','monitored','test-actor','test-authority','monitored');
INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason) VALUES ('BP44-TEST-CHANGE','closed','test-actor','test-authority','closed');
INSERT INTO sw_change_control.configuration_schema(schema_key,schema_version,owner_division,schema_document,mandatory_keys,source_ref,schema_sha256)
VALUES ('saltwater.test',1,'BP44','{"type":"object","properties":{"feature.enabled":{"type":"boolean"}}}'::jsonb,ARRAY['feature.enabled'],'test-schema',repeat('c',64));
INSERT INTO sw_change_control.configuration_snapshot(snapshot_id,environment,schema_key,schema_version,source_commit_sha,approval_ref,content_sha256,created_by)
VALUES ('BP44-TEST-SNAPSHOT','test','saltwater.test',1,repeat('d',40),'test-approval',repeat('e',64),'test-actor');
INSERT INTO sw_change_control.configuration_snapshot_value(snapshot_id,config_key,value_json,classification)
VALUES ('BP44-TEST-SNAPSHOT','feature.enabled','true'::jsonb,'internal');
INSERT INTO sw_change_control.artifact_registry(artifact_id,artifact_kind,owner_division,canonical_ref,version_label,content_sha256,status)
VALUES ('BP44-TEST-ARTIFACT','configuration_schema','BP44','test://artifact','v1',repeat('f',64),'approved');
INSERT INTO sw_change_control.release_record(release_id,environment,snapshot_id,source_commit_sha,manifest_sha256,approval_ref,released_by)
VALUES ('BP44-TEST-RELEASE','test','BP44-TEST-SNAPSHOT',repeat('d',40),repeat('1',64),'test-approval','test-actor');
DO $checks$
DECLARE v_message text;
BEGIN
 IF (SELECT count(*) FROM sw_change_control.change_event WHERE change_id='BP44-TEST-CHANGE')<>12 THEN RAISE EXCEPTION 'BP44 lifecycle event count mismatch'; END IF;
 IF (SELECT status FROM sw_change_control.change_event WHERE change_id='BP44-TEST-CHANGE' ORDER BY event_id DESC LIMIT 1)<>'closed' THEN RAISE EXCEPTION 'BP44 lifecycle did not close'; END IF;
 IF (SELECT count(*) FROM sw_change_control.configuration_snapshot_value WHERE snapshot_id='BP44-TEST-SNAPSHOT')<>1 THEN RAISE EXCEPTION 'BP44 snapshot value persistence failed'; END IF;
 BEGIN
  UPDATE sw_change_control.change_request SET reason='mutated' WHERE change_id='BP44-TEST-CHANGE';
  RAISE EXCEPTION 'acceptance: append-only guard failed to reject UPDATE';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL;
 END;
 BEGIN
  INSERT INTO sw_change_control.change_event(change_id,status,actor_ref,authority_ref,reason)
  VALUES ('BP44-TEST-CHANGE','proposed','test-actor','test-authority','invalid replay');
  RAISE EXCEPTION 'acceptance: lifecycle guard failed to reject invalid transition';
 EXCEPTION WHEN raise_exception THEN
  GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
  IF v_message='acceptance: lifecycle guard failed to reject invalid transition' THEN RAISE; END IF;
 END;
END
$checks$;
ROLLBACK;

\set ON_ERROR_STOP on
BEGIN;
DO $bp15_case$
DECLARE v_case text:='SW-CASE-BP08-ACCEPTANCE'; v_tick bigint;
 v_result record; v_create_def text; v_admin jsonb; v_admin_result record; v_failed boolean;
BEGIN
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF to_regclass('sw_police.case_record') IS NULL OR to_regclass('sw_police.case_event') IS NULL
 THEN RAISE EXCEPTION 'BP15 persistent case ledger missing'; END IF;
 SELECT * INTO v_result FROM sw_police.register_case_record(
  v_case,'BP08 case support acceptance','Disposable integration fixture',
  'npc-director:case-owner',ARRAY['incident:BP08-INCIDENT-1']::text[],
  NULL,'player',v_tick,'bp15:test:bp08','bp15:test:bp08:create');
 IF v_result.case_state<>'REGISTERED' OR v_result.replayed THEN RAISE EXCEPTION 'BP15 case registration failed'; END IF;
 SELECT * INTO v_result FROM sw_police.register_case_record(
  v_case,'BP08 case support acceptance','Disposable integration fixture',
  'npc-director:case-owner',ARRAY['incident:BP08-INCIDENT-1']::text[],
  NULL,'player',v_tick,'bp15:test:bp08','bp15:test:bp08:create');
 IF NOT v_result.replayed THEN RAISE EXCEPTION 'BP15 case registration replay was not idempotent'; END IF;
 SELECT * INTO v_result FROM sw_police.change_case_state(
  v_case,'REGISTERED','ACTIVE','player',v_tick,'Case opened for deployment support',
  'bp15:test:bp08','bp15:test:bp08:activate');
 IF v_result.case_state<>'ACTIVE' OR v_result.replayed THEN RAISE EXCEPTION 'BP15 case activation failed'; END IF;
 SELECT * INTO v_result FROM sw_police.assign_case_owner(
  v_case,'npc-director:case-owner','npc-director:case-owner-2','player',v_tick,
  'Transfer case to second NPC case owner','bp15:test:bp08','bp15:test:bp08:owner');
 IF v_result.owner_ref<>'npc-director:case-owner-2' THEN RAISE EXCEPTION 'BP15 case owner transfer failed'; END IF;
 IF NOT has_function_privilege('sw_game_command','sw_police.bp08_case_support_case_is_valid(text)','EXECUTE') THEN
  RAISE EXCEPTION 'BP08 case-support eligibility helper must be available through its controlled writer grant';
 END IF;
 IF NOT sw_police.bp08_case_support_case_is_valid(v_case)
 OR sw_police.bp08_case_support_case_is_valid('SW-CASE-NOT-FOUND') THEN
  RAISE EXCEPTION 'BP08 case-support eligibility must require an existing active case with an owner';
 END IF;
 SELECT * INTO v_result FROM sw_police.register_case_record(
  'SW-CASE-BP08-NO-OWNER','BP08 unowned case acceptance','Disposable integration fixture',
  NULL,'{}'::text[],NULL,'player',v_tick,'bp15:test:bp08','bp15:test:bp08:no-owner');
 IF v_result.case_state<>'REGISTERED' OR
    sw_police.bp08_case_support_case_is_valid('SW-CASE-BP08-NO-OWNER') THEN
  RAISE EXCEPTION 'unowned BP15 case must not qualify for BP08 case support';
 END IF;
 SELECT * INTO v_result FROM sw_police.assign_case_owner(
  'SW-CASE-BP08-NO-OWNER',NULL,'npc-director:case-owner','player',v_tick,
  'Assign an NPC owner to the unowned case','bp15:test:bp08','bp15:test:bp08:no-owner-owner');
 IF sw_police.bp08_case_support_case_is_valid('SW-CASE-BP08-NO-OWNER') THEN
  RAISE EXCEPTION 'registered but inactive BP15 case must not qualify after owner assignment alone';
 END IF;
 SELECT * INTO v_result FROM sw_police.change_case_state(
  'SW-CASE-BP08-NO-OWNER','REGISTERED','ACTIVE','player',v_tick,
  'Activate case after owner assignment','bp15:test:bp08','bp15:test:bp08:no-owner-activate');
 IF NOT sw_police.bp08_case_support_case_is_valid('SW-CASE-BP08-NO-OWNER') THEN
  RAISE EXCEPTION 'allocated/active BP15 case with an owner must qualify for BP08 case support';
 END IF;

 v_admin:=jsonb_build_object(
  'summary','Priority warehouse case',
  'priority','HIGH','urgency','URGENT','complexity','COMPLEX','sensitivity','RESTRICTED',
  'supervisor_ref','npc-director:supervisor','unit_ref','SW-UNIT-1',
  'assisting_officer_refs',jsonb_build_array('npc-director:officer-2'),
  'related_case_refs',jsonb_build_array('SW-CASE-RELATED-1'),
  'party_refs',jsonb_build_array(jsonb_build_object('party_ref','BP17:PARTY-1','role','WITNESS')),
  'document_refs',jsonb_build_array(jsonb_build_object(
   'document_ref','BP41:DOC-1','category','REPORT_REFERENCE','version_ref','BP38:VERSION-1')),
  'referrals',jsonb_build_array(),'reviews',jsonb_build_array(),'handovers',jsonb_build_array(),
  'next_review_tick',v_tick+50,'closure_outcome',NULL
 );
 SELECT * INTO v_admin_result FROM sw_police.update_case_administration(
  v_case,0,v_admin,'player',v_tick,'Supervisor triage and administration snapshot',
  'bp15:test:bp08','bp15:test:bp08:admin');
 IF v_admin_result.case_admin_version<>1 OR v_admin_result.replayed
 THEN RAISE EXCEPTION 'BP15 administrative snapshot was not persisted as version one'; END IF;
 SELECT * INTO v_admin_result FROM sw_police.update_case_administration(
  v_case,0,v_admin,'player',v_tick,'Supervisor triage and administration snapshot',
  'bp15:test:bp08','bp15:test:bp08:admin');
 IF v_admin_result.case_admin_version<>1 OR NOT v_admin_result.replayed
 THEN RAISE EXCEPTION 'BP15 administrative snapshot replay was not idempotent'; END IF;
 IF (SELECT case_admin_payload->>'priority' FROM sw_police.case_record WHERE case_id=v_case)<>'HIGH'
 OR (SELECT case_admin_payload->>'role' FROM sw_police.case_event
     WHERE case_id=v_case AND event_kind='CASE_ADMINISTRATION_UPDATED'
       AND idempotency_key='bp15:test:bp08:admin') IS NOT NULL
 OR (SELECT case_admin_payload->'party_refs'->0->>'party_ref'
     FROM sw_police.case_record WHERE case_id=v_case)<>'BP17:PARTY-1'
 THEN RAISE EXCEPTION 'BP15 administrative snapshot fields were not durably stored'; END IF;
 v_failed:=false;
 BEGIN
  PERFORM * FROM sw_police.update_case_administration(
   v_case,0,v_admin,'player',v_tick,'Stale update','bp15:test:bp08','bp15:test:bp08:stale');
 EXCEPTION WHEN raise_exception THEN v_failed:=true;
 END;
 IF NOT v_failed THEN RAISE EXCEPTION 'BP15 stale administrative version was incorrectly accepted'; END IF;
 v_failed:=false;
 BEGIN
  UPDATE sw_police.case_event SET reason='tampered'
   WHERE case_id=v_case AND event_kind='CASE_ADMINISTRATION_UPDATED';
 EXCEPTION WHEN raise_exception THEN v_failed:=true;
 END;
 IF NOT v_failed THEN RAISE EXCEPTION 'BP15 administrative event history was mutable'; END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.update_case_administration(text,integer,jsonb,text,bigint,text,text,text)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.update_case_administration(text,integer,jsonb,text,bigint,text,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'BP15 administrative writer permissions are incorrect'; END IF;

 IF (SELECT count(*) FROM sw_police.case_event WHERE case_id=v_case)<>4
 THEN RAISE EXCEPTION 'BP15 case history must preserve registration, state and owner events'; END IF;
 SELECT pg_get_functiondef('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)'::regprocedure)
 INTO v_create_def;
 IF position('bp08_case_support_case_is_valid' IN v_create_def)=0
 THEN RAISE EXCEPTION 'BP08 case_support deployment writer does not validate persistent BP15 case state'; END IF;
 IF NOT has_function_privilege('sw_game_command',
  'sw_police.register_case_record(text,text,text,text,text[],text,text,bigint,text,text)','EXECUTE')
 OR has_function_privilege('sw_game_readonly',
  'sw_police.register_case_record(text,text,text,text,text[],text,text,bigint,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'BP15 case writer permissions are incorrect'; END IF;
END
$bp15_case$;
ROLLBACK;
SELECT 'BP15 persistent case and BP08 case-support integration acceptance passed' AS result;

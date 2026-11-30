\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE sw_test.bp05_reorganisation_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  target_tick bigint NOT NULL,
  position_id text NOT NULL,
  position_from_component_id text NOT NULL,
  position_to_component_id text NOT NULL,
  post_id text NOT NULL,
  post_from_component_id text NOT NULL,
  post_to_component_id text NOT NULL,
  actor_ref text NOT NULL,
  governance_decision_id text NOT NULL
);

DO $setup$
DECLARE
  v_state integer;
  v_tick bigint;
  v_position_from text;
  v_position_to text;
  v_post_id text;
  v_post_from text;
  v_post_to text;
BEGIN
  SELECT state,world_tick INTO v_state,v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;

  IF v_state=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
  END IF;
  UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET player_present=true
  WHERE singleton=1 AND NOT player_present;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)=1 THEN
    UPDATE sw_runtime.state SET state=2 WHERE singleton=1;
  END IF;
  IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>2
     OR NOT (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
    RAISE EXCEPTION 'BP05 concurrency fixture requires a running, player-present disposable runtime';
  END IF;

  SELECT GREATEST(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1),
    COALESCE((SELECT max(effective_tick) FROM sw_police.structure_version),0),
    COALESCE((SELECT max(ends_at_tick_exclusive) FROM sw_police.chief_term),0)
  )+1 INTO v_tick;

  WHILE (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<v_tick LOOP
    UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  END LOOP;

  SELECT sw_police.position_component_owner_at('SWPS-POS-RECRUIT',v_tick)
    INTO v_position_from;
  IF v_position_from IS NULL THEN
    RAISE EXCEPTION 'BP05 concurrency fixture cannot resolve recruitment position owner';
  END IF;
  v_position_to:=CASE WHEN v_position_from='SWPS-UNIT-PERF'
                      THEN 'SWPS-UNIT-RECRUIT' ELSE 'SWPS-UNIT-PERF' END;

  SELECT p.post_id,sw_police.authorised_post_component_owner_at(p.post_id,v_tick)
    INTO v_post_id,v_post_from
  FROM sw_police.authorised_post p
  WHERE p.position_id='SWPS-POS-RECRUIT' AND p.post_status<>'abolished'
  ORDER BY p.slot_no,p.post_id
  LIMIT 1;
  IF v_post_id IS NULL OR v_post_from IS NULL THEN
    RAISE EXCEPTION 'BP05 concurrency fixture cannot resolve recruitment post owner';
  END IF;
  v_post_to:=CASE WHEN v_post_from='SWPS-UNIT-PERF'
                  THEN 'SWPS-UNIT-RECRUIT' ELSE 'SWPS-UNIT-PERF' END;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    'TEST-BP05-CONCURRENCY-GRANT','TEST-ROOT','TEST-BP05-CONCURRENCY-ACTOR',
    'POLICE-STRUCTURE','organisation_reorganisation','police_service','SWPS-DEP-001',
    0,'TEST-BP05-CONCURRENCY-ROOT-DECISION','BP05:reorganisation-concurrency-grant'
  );

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    'TEST-BP05-CONCURRENCY-DECISION','organisation_reorganisation','approved',
    'TEST-PROPOSER','TEST-BP05-CONCURRENCY-ACTOR','TEST-BP05-CONCURRENCY-GRANT',
    'police_service','SWPS-DEP-001',v_tick,'Disposable concurrent BP05 reorganisation authority',
    'BP05:reorganisation-concurrency-decision','test-bp05-reorg-concurrency-decision-0001'
  );

  INSERT INTO sw_test.bp05_reorganisation_concurrency_fixture(
    fixture_id,target_tick,position_id,position_from_component_id,position_to_component_id,
    post_id,post_from_component_id,post_to_component_id,actor_ref,governance_decision_id
  ) VALUES (
    'BP05-REORG-CONCURRENCY',v_tick,'SWPS-POS-RECRUIT',v_position_from,v_position_to,
    v_post_id,v_post_from,v_post_to,'TEST-BP05-CONCURRENCY-ACTOR',
    'TEST-BP05-CONCURRENCY-DECISION'
  );
END
$setup$;

COMMIT;

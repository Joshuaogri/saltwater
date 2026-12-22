\set ON_ERROR_STOP on
BEGIN;
CREATE FUNCTION pg_temp.bp07_handover_authority(
  p_handover uuid,p_actor text,p_action text,p_suffix text
) RETURNS text LANGUAGE plpgsql AS $test$
DECLARE
  v_tick bigint;
  v_grant text:='BP07-HO-GRANT:'||p_suffix;
  v_decision text:='BP07-HO-DECISION:'||p_suffix;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES(
    v_grant,'simulation:bp30',p_actor,p_action,p_action,
    'career_handover',p_handover::text,v_tick,v_decision,v_grant
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES(
    v_decision,p_action,'approved','simulation:npc-director',p_actor,
    v_grant,'career_handover',p_handover::text,v_tick,
    'Disposable BP07 handover acceptance authority',v_decision,v_decision
  );
  RETURN v_decision;
END
$test$;

DO $bp07_career_handover$
DECLARE
  v_career uuid;
  v_personnel uuid;
  v_person_id integer;
  v_tick bigint;
  v_event_type smallint;
  v_event_id bigint;
  v_reentry_event_id bigint;
  v_handover uuid;
  v_reentry_handover_count integer;
  v_delivery_authority text;
  v_reconcile_authority text;
  v_ack_authority text;
  v_actor text:='simulation:bp07-handover-operator';
  v_owner_actor text;
  v_owner text;
  v_attempt bigint;
  v_attempt_replay bigint;
  v_ack_id bigint;
  v_ack_replay bigint;
  v_rejected boolean:=false;
BEGIN
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  SELECT e.career_id,e.personnel_id,p.person_id
    INTO STRICT v_career,v_personnel,v_person_id
  FROM sw_police.career_episode e
  JOIN sw_police.personnel p USING(personnel_id)
  WHERE e.player_id IS NULL
  ORDER BY e.started_tick DESC,e.career_id
  LIMIT 1;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ENDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick,'person',v_person_id,
    'BP07:HANDOVER:TEST:CLOSURE:EVENT',
    jsonb_build_object('fixture',true,'career_id',v_career),
    'BP07:HANDOVER:TEST:CLOSURE:EVENT'
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,effective_tick,actor_ref,
    authority_ref,source_ref,reason
  ) VALUES(
    v_event_id,v_career,v_personnel,'career_ended',v_tick,
    'simulation:test','BP30:TEST','BP07:HANDOVER:TEST:CLOSURE',
    'Disposable referral outbox acceptance fixture'
  );

  IF (SELECT count(*) FROM sw_police.career_owner_handover
      WHERE source_event_id=v_event_id AND handover_kind='career_closure')<>6
     OR (SELECT count(DISTINCT owner_code) FROM sw_police.career_owner_handover
         WHERE source_event_id=v_event_id)<>6 THEN
    RAISE EXCEPTION 'BP07 closure did not create exactly six distinct downstream owner handovers';
  END IF;

  FOR v_owner IN
    SELECT owner_code FROM sw_police.career_owner_handover
    WHERE source_event_id=v_event_id ORDER BY owner_code
  LOOP
    SELECT handover_id INTO STRICT v_handover
    FROM sw_police.career_owner_handover
    WHERE source_event_id=v_event_id AND owner_code=v_owner;

    v_delivery_authority:=pg_temp.bp07_handover_authority(
      v_handover,v_actor,'BP07_CAREER_HANDOVER_DELIVER',v_owner||'-DELIVER'
    );
    IF v_owner='BP09' THEN
      v_reconcile_authority:=pg_temp.bp07_handover_authority(
        v_handover,v_actor,'BP07_CAREER_HANDOVER_RECONCILE','RECONCILE'
      );
      v_attempt:=sw_police.record_bp07_career_handover_attempt(
        v_handover,1,'unknown',NULL,v_actor,v_delivery_authority,
        'Provider response timed out; delivery is unknown',
        'BP07:HANDOVER:ATTEMPT:UNKNOWN','bp07-handover-attempt-unknown'
      );
      IF NOT EXISTS(
        SELECT 1 FROM sw_police.career_owner_handover_status
        WHERE handover_id=v_handover AND delivery_state='unknown'
          AND last_attempt_no=1 AND NOT acknowledged
      ) THEN
        RAISE EXCEPTION 'unknown delivery was not retained as unresolved';
      END IF;
      v_rejected:=false;
      BEGIN
        PERFORM sw_police.record_bp07_career_handover_attempt(
          v_handover,2,'delivered','provider:receipt:too-early',v_actor,v_delivery_authority,
          'Attempt before resolving the unknown delivery',
          'BP07:HANDOVER:ATTEMPT:BLOCKED','bp07-handover-attempt-blocked'
        );
      EXCEPTION WHEN OTHERS THEN v_rejected:=true;
      END;
      IF NOT v_rejected THEN
        RAISE EXCEPTION 'BP07 allowed retry before reconciling an unknown delivery outcome';
      END IF;
      PERFORM sw_police.reconcile_bp07_career_handover_attempt(
        v_handover,1,'not_delivered',NULL,v_actor,v_reconcile_authority,
        'Provider reconciliation confirmed no delivery occurred',
        'BP07:HANDOVER:RECONCILE:NOT-DELIVERED','bp07-handover-reconcile-not-delivered'
      );
      PERFORM sw_police.record_bp07_career_handover_attempt(
        v_handover,2,'delivered','provider:receipt:BP09:0002',v_actor,v_delivery_authority,
        'Retry delivered after the unknown outcome was reconciled',
        'BP07:HANDOVER:ATTEMPT:DELIVERED','bp07-handover-attempt-delivered'
      );
    ELSIF v_owner='BP05' THEN
      PERFORM sw_police.record_bp07_career_handover_attempt(
        v_handover,1,'failed',NULL,v_actor,v_delivery_authority,
        'First delivery attempt failed transiently',
        'BP07:HANDOVER:BP05:FAILED','bp07-handover-bp05-failed'
      );
      v_attempt:=sw_police.record_bp07_career_handover_attempt(
        v_handover,2,'delivered','provider:receipt:BP05:0002',v_actor,v_delivery_authority,
        'Retry delivered after transient failure',
        'BP07:HANDOVER:BP05:DELIVERED','bp07-handover-bp05-delivered'
      );
      v_attempt_replay:=sw_police.record_bp07_career_handover_attempt(
        v_handover,2,'delivered','provider:receipt:BP05:0002',v_actor,v_delivery_authority,
        'Retry delivered after transient failure',
        'BP07:HANDOVER:BP05:DELIVERED','bp07-handover-bp05-delivered'
      );
      IF v_attempt_replay<>v_attempt THEN
        RAISE EXCEPTION 'BP07 delivery retry replay did not return its original attempt';
      END IF;
    ELSE
      v_attempt:=sw_police.record_bp07_career_handover_attempt(
        v_handover,1,'delivered','provider:receipt:'||v_owner||':0001',v_actor,v_delivery_authority,
        'Owner referral delivered',
        'BP07:HANDOVER:'||v_owner||':DELIVERED','bp07-handover-'||lower(v_owner)||'-delivered'
      );
      v_attempt_replay:=sw_police.record_bp07_career_handover_attempt(
        v_handover,1,'delivered','provider:receipt:'||v_owner||':0001',v_actor,v_delivery_authority,
        'Owner referral delivered',
        'BP07:HANDOVER:'||v_owner||':DELIVERED','bp07-handover-'||lower(v_owner)||'-delivered'
      );
      IF v_attempt_replay<>v_attempt THEN
        RAISE EXCEPTION 'BP07 delivery replay did not return its original attempt';
      END IF;
    END IF;

    v_owner_actor:='npc:owner:'||v_owner;
    v_ack_authority:=pg_temp.bp07_handover_authority(
      v_handover,v_owner_actor,'BP07_CAREER_HANDOVER_ACKNOWLEDGE',v_owner||'-ACK'
    );
    v_ack_id:=sw_police.acknowledge_bp07_career_handover(
      v_handover,v_owner,v_owner_actor,v_ack_authority,
      v_owner||' NPC owner accepted the career closure referral',
      'BP07:HANDOVER:ACK:'||v_owner,'bp07-handover-ack-'||lower(v_owner)
    );
    v_ack_replay:=sw_police.acknowledge_bp07_career_handover(
      v_handover,v_owner,v_owner_actor,v_ack_authority,
      v_owner||' NPC owner accepted the career closure referral',
      'BP07:HANDOVER:ACK:'||v_owner,'bp07-handover-ack-'||lower(v_owner)
    );
    IF v_ack_replay<>v_ack_id THEN
      RAISE EXCEPTION 'BP07 owner acknowledgement replay did not return its original record';
    END IF;
  END LOOP;

  IF (SELECT count(*) FROM sw_police.career_owner_handover_status
      WHERE source_event_id=v_event_id AND delivery_state='delivered' AND acknowledged)<>6 THEN
    RAISE EXCEPTION 'all six dependent NPC owners must receive and acknowledge their durable closure referral';
  END IF;

  SELECT handover_id INTO STRICT v_handover
  FROM sw_police.career_owner_handover
  WHERE source_event_id=v_event_id AND owner_code='BP09';
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.acknowledge_bp07_career_handover(
      v_handover,'BP08','npc:owner:BP08','not-authorised',
      'Attempt to acknowledge a referral assigned to another owner',
      'BP07:HANDOVER:WRONG-OWNER','bp07-handover-wrong-owner'
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'BP07 allowed one downstream owner to acknowledge another owner referral';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_EPISODE_OPENED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_tick,'person',v_person_id,
    'SW-BP07:CAREER-REENTRY:BP07-HANDOVER-TEST',
    jsonb_build_object('fixture',true,'career_id',v_career),
    'BP07:HANDOVER:TEST:REENTRY:EVENT'
  ) RETURNING event_id INTO v_reentry_event_id;
  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,effective_tick,actor_ref,
    authority_ref,source_ref,reason
  ) VALUES(
    v_reentry_event_id,v_career,v_personnel,'career_opened',v_tick,
    'simulation:test','BP30:TEST',
    'SW-BP07:CAREER-REENTRY:BP07-HANDOVER-TEST',
    'Disposable re-entry referral outbox acceptance fixture'
  );
  SELECT count(*) INTO v_reentry_handover_count
  FROM sw_police.career_owner_handover
  WHERE source_event_id=v_reentry_event_id AND handover_kind='career_reentry';
  IF v_reentry_handover_count<>6 THEN
    RAISE EXCEPTION 'BP07 re-entry did not create six downstream owner handovers';
  END IF;
  IF has_table_privilege('sw_game_command','sw_police.career_owner_handover','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.career_owner_handover_attempt','UPDATE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.record_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_bp07_career_handover_attempt(uuid,integer,text,text,text,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP07 handover writer/table privileges are incorrectly scoped';
  END IF;
END
$bp07_career_handover$;

SELECT 'BP07 durable closure/re-entry referrals, delivery receipt, unknown-outcome reconciliation, retry and NPC owner acknowledgement passed' AS result;
ROLLBACK;

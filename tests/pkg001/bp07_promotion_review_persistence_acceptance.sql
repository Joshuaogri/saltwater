\set ON_ERROR_STOP on
BEGIN;

CREATE FUNCTION pg_temp.bp07_review_authority(p_review_id text,p_actor_ref text)
RETURNS text LANGUAGE plpgsql AS $helper$
DECLARE
  v_tick bigint;
  v_grant text:='BP07-REVIEW-GRANT-'||gen_random_uuid()::text;
  v_decision text:='BP07-REVIEW-AUTH-'||gen_random_uuid()::text;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES (
    v_grant,'npc-director:governance',''||p_actor_ref,'BP07-REVIEW',
    'BP07_PROMOTION_REVIEW_MANAGE','promotion_review',p_review_id,v_tick,
    'NPC-DIRECTOR:BP07-REVIEW','BP07:TEST:REVIEW-GRANT:'||v_grant
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES (
    v_decision,'BP07_PROMOTION_REVIEW_MANAGE','approved',
    'npc-director:policy',p_actor_ref,v_grant,'promotion_review',p_review_id,
    v_tick,'NPC Director review authority for disposable BP07 acceptance',
    'BP07:TEST:REVIEW-DECISION:'||v_decision,'BP07:TEST:REVIEW:'||v_decision
  );
  RETURN v_decision;
END
$helper$;

CREATE FUNCTION pg_temp.bp07_review_handover_authority(
  p_handover uuid,p_actor_ref text,p_action text
) RETURNS text LANGUAGE plpgsql AS $handover_helper$
DECLARE
  v_tick bigint;
  v_grant text:='BP07-REVIEW-HO-GRANT-'||gen_random_uuid()::text;
  v_decision text:='BP07-REVIEW-HO-DECISION-'||gen_random_uuid()::text;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES(
    v_grant,'npc-director:governance',p_actor_ref,p_action,p_action,
    'career_handover',p_handover::text,v_tick,v_decision,v_grant
  );
  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,
    authority_grant_id,scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES(
    v_decision,p_action,'approved','npc-director:policy',p_actor_ref,
    v_grant,'career_handover',p_handover::text,v_tick,
    'NPC owner delivery authority for disposable BP07 review handover',
    v_decision,v_decision
  );
  RETURN v_decision;
END
$handover_helper$;

DO $bp07_promotion_review_persistence$
DECLARE
  v_tick bigint;
  v_decision sw_police.career_promotion_decision%ROWTYPE;
  v_review_id text:='BP07-REVIEW-TEST-'||gen_random_uuid()::text;
  v_actor text:='npc-director:bp07-review';
  v_authority text;
  v_record uuid;
  v_review_event_id bigint;
  v_handover_count integer;
  v_review_handover uuid;
  v_delivery_auth text;
  v_ack_auth text;
  v_owner_actor text:='npc:owner:BP44';
  v_content jsonb;
  v_owner text;
  v_index integer:=0;
  v_rank_count integer;
  v_decision_count integer;
  v_rejected boolean:=false;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;
  SELECT * INTO STRICT v_decision
  FROM sw_police.career_promotion_decision
  WHERE decision_code IN ('approved','not_approved')
    AND eligibility_snapshot_id IS NOT NULL AND player_id IS NULL
  ORDER BY decision_tick DESC,created_at DESC
  LIMIT 1;
  v_authority:=pg_temp.bp07_review_authority(v_review_id,v_actor);

  SELECT count(*) INTO v_rank_count
  FROM sw_police.career_rank_assignment
  WHERE career_id=v_decision.career_id;
  SELECT count(*) INTO v_decision_count
  FROM sw_police.career_promotion_decision
  WHERE promotion_decision_id=v_decision.promotion_decision_id;

  -- A conflicted reviewer is rejected before a case is recorded.
  BEGIN
    PERFORM sw_police.record_bp07_promotion_review(
      v_review_id||'-BAD',v_decision.promotion_decision_id,'BP07:TEST:NOTICE','BP41:DELIVERY:BAD-RECEIPT',
      v_tick,v_tick+10,v_tick+15,'npc:panel:chair',
      '["npc:panel:chair","npc:panel:member"]'::jsonb,
      '["npc:board-secretary","npc:candidate-advocate"]'::jsonb,
      '["material_procedural_error"]'::jsonb,
      '["BP07:TEST:EVIDENCE:BOARD"]'::jsonb,
      '["BP05"]'::jsonb,v_actor,v_authority,'Conflicted reviewer must be rejected',
      'BP07:TEST:REVIEW:BAD-REVIEWER','BP07:TEST:REVIEW:BAD-REVIEWER'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%reviewer must be independent%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'original panel member was accepted as independent reviewer'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_police.record_bp07_promotion_review(
      v_review_id||'-LATE',v_decision.promotion_decision_id,'BP07:TEST:NOTICE','BP41:DELIVERY:LATE-RECEIPT',
      v_tick,v_tick-1,v_tick+15,'npc:independent-reviewer',
      '["npc:panel:chair","npc:panel:member"]'::jsonb,
      '["npc:board-secretary","npc:candidate-advocate"]'::jsonb,
      '["material_procedural_error"]'::jsonb,
      '["BP07:TEST:EVIDENCE:BOARD"]'::jsonb,
      '["BP05"]'::jsonb,v_actor,v_authority,'Late filing must be rejected',
      'BP07:TEST:REVIEW:LATE','BP07:TEST:REVIEW:LATE'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%filing is outside the BP37%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'late promotion review filing was accepted'; END IF;

  v_record:=sw_police.record_bp07_promotion_review(
    v_review_id,v_decision.promotion_decision_id,'BP07:TEST:NOTICE:'||v_review_id,
    'BP41:DELIVERY:RECEIPT:'||v_review_id,v_tick,v_tick+10,v_tick+15,'npc:independent-reviewer',
    '["npc:panel:chair","npc:panel:member"]'::jsonb,
    '["npc:board-secretary","npc:candidate-advocate"]'::jsonb,
    '["material_procedural_error","misapplication_of_policy"]'::jsonb,
    '["BP07:TEST:EVIDENCE:NOTICE","BP07:TEST:EVIDENCE:BOARD"]'::jsonb,
    '["BP05","BP06","BP08","BP32","BP42","BP44"]'::jsonb,
    v_actor,v_authority,'NPC candidate requests independent review of a material procedural error',
    'BP07:TEST:REVIEW:FILED:'||v_review_id,'BP07:TEST:REVIEW:FILED:'||v_review_id
  );
  SELECT record_content INTO STRICT v_content
  FROM sw_police.career_promotion_panel_record
  WHERE panel_record_id=v_record;
  IF v_content->>'status'<>'filed'
     OR v_content->>'promotion_decision_id'<>v_decision.promotion_decision_id::text
     OR v_content->>'reviewer_ref'<>'npc:independent-reviewer'
     OR v_content->>'notice_ref'<>'BP07:TEST:NOTICE:'||v_review_id
     OR v_content->>'notice_delivery_ref'<>'BP41:DELIVERY:RECEIPT:'||v_review_id THEN
    RAISE EXCEPTION 'durable BP07 review filing did not preserve the original decision, notice and independent reviewer';
  END IF;

  -- An open appeal/stay must block irreversible career closure.
  v_rejected:=false;
  BEGIN
    UPDATE sw_police.career_episode
    SET career_status='ended'
    WHERE career_id=v_decision.career_id AND career_status='active';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%promotion review or owner handover remains open%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'career closure bypassed an open BP07 promotion review';
  END IF;

  PERFORM sw_police.record_bp07_promotion_review_event(
    v_review_id,'stay_ordered','npc:independent-reviewer',NULL,NULL,v_tick+1,
    NULL,NULL,v_actor,v_authority,NULL,
    'A reasoned and temporary stay is justified for this material process error',
    'BP07:TEST:REVIEW:STAY:'||v_review_id,'BP07:TEST:REVIEW:STAY:'||v_review_id
  );
  SELECT record_content INTO STRICT v_content
  FROM sw_police.career_promotion_review_current
  WHERE review_id=v_review_id;
  IF v_content->>'status'<>'stayed'
     OR (v_content->>'stay_until_tick')::bigint<>v_tick+1 THEN
    RAISE EXCEPTION 'review stay was not recorded with its explicit expiry';
  END IF;

  PERFORM sw_police.record_bp07_promotion_review_event(
    v_review_id,'determined','npc:independent-reviewer','remitted',
    'BP07:TEST:NEW-UNCONFLICTED-BOARD',NULL,NULL,NULL,
    v_actor,v_authority,NULL,
    'Material procedural error established; remit to a newly constituted NPC Board',
    'BP07:TEST:REVIEW:DETERMINED:'||v_review_id,
    'BP07:TEST:REVIEW:DETERMINED:'||v_review_id
  );

  SELECT source_event_id INTO STRICT v_review_event_id
  FROM sw_police.career_promotion_panel_record
  WHERE record_type='promotion_review_event'
    AND record_content->>'review_id'=v_review_id
    AND record_content->>'event_kind'='determined';
  SELECT count(*) INTO v_handover_count
  FROM sw_police.career_owner_handover
  WHERE source_event_id=v_review_event_id
    AND handover_kind='promotion_review';
  IF v_handover_count<>6 THEN
    RAISE EXCEPTION 'BP07 review determination did not create six durable downstream owner handovers';
  END IF;

  SELECT handover_id INTO STRICT v_review_handover
  FROM sw_police.career_owner_handover
  WHERE source_event_id=v_review_event_id
    AND handover_kind='promotion_review' AND owner_code='BP44';
  v_delivery_auth:=pg_temp.bp07_review_handover_authority(
    v_review_handover,'simulation:bp07-review-delivery','BP07_CAREER_HANDOVER_DELIVER'
  );
  PERFORM sw_police.record_bp07_career_handover_attempt(
    v_review_handover,1,'delivered','provider:receipt:BP44:REVIEW', 
    'simulation:bp07-review-delivery',v_delivery_auth,
    'BP44 release-governance NPC received the review outcome referral',
    'BP07:REVIEW-HANDOVER:BP44:DELIVERED','bp07-review-handover-bp44-delivered'
  );
  v_ack_auth:=pg_temp.bp07_review_handover_authority(
    v_review_handover,v_owner_actor,'BP07_CAREER_HANDOVER_ACKNOWLEDGE'
  );
  PERFORM sw_police.acknowledge_bp07_career_handover(
    v_review_handover,'BP44',v_owner_actor,v_ack_auth,
    'BP44 NPC owner acknowledged the promotion review handover',
    'BP07:REVIEW-HANDOVER:BP44:ACK','bp07-review-handover-bp44-ack'
  );
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.career_owner_handover_status
    WHERE handover_id=v_review_handover
      AND delivery_state='delivered' AND acknowledged
  ) THEN
    RAISE EXCEPTION 'BP44 promotion-review handover was not durably delivered and acknowledged';
  END IF;
  FOREACH v_owner IN ARRAY ARRAY['BP05','BP06','BP08','BP32','BP42','BP44'] LOOP
    v_index:=v_index+1;
    PERFORM sw_police.record_bp07_promotion_review_event(
      v_review_id,'handover_acknowledged','npc:independent-reviewer',NULL,NULL,NULL,
      v_owner,v_owner||':BP07-REVIEW:'||v_review_id,
      v_actor,v_authority,NULL,
      v_owner||' NPC owner acknowledged the linked BP07 review outcome',
      'BP07:TEST:REVIEW:ACK:'||v_owner||':'||v_review_id,
      'BP07:TEST:REVIEW:ACK:'||v_owner||':'||v_review_id
    );
  END LOOP;

  SELECT record_content INTO STRICT v_content
  FROM sw_police.career_promotion_review_current
  WHERE review_id=v_review_id;
  IF v_content->>'status'<>'complete'
     OR v_content->>'outcome'<>'remitted'
     OR jsonb_array_length(v_content->'handover_acks')<>6 THEN
    RAISE EXCEPTION 'BP07 review did not close after all six required owner acknowledgements';
  END IF;
  IF (SELECT count(*) FROM sw_police.career_promotion_decision
      WHERE promotion_decision_id=v_decision.promotion_decision_id)<>v_decision_count
     OR (SELECT count(*) FROM sw_police.career_rank_assignment
         WHERE career_id=v_decision.career_id)<>v_rank_count THEN
    RAISE EXCEPTION 'review service directly changed immutable promotion or rank history';
  END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_police.career_promotion_panel_record
    SET record_type='rewritten'
    WHERE panel_record_id=v_record;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'confidential review history allowed mutation'; END IF;

  IF has_table_privilege('sw_game_command','sw_police.career_promotion_panel_record','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.career_promotion_panel_record','UPDATE')
     OR has_function_privilege('sw_game_readonly',
       'sw_police.record_bp07_promotion_review(text,uuid,text,text,bigint,bigint,bigint,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text,text,text,text)',
       'EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.record_bp07_promotion_review(text,uuid,text,text,bigint,bigint,bigint,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'BP07 review persistence access controls are incorrect';
  END IF;
END
$bp07_promotion_review_persistence$;

SELECT 'BP07 durable NPC review, independent reviewer, filing deadline, stay, determination, six owner acknowledgements, immutable history and no-direct-rank-change acceptance passed' AS result;
ROLLBACK;

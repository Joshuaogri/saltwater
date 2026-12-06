-- BP09 controlled stock-request denial and cancellation.
-- Denial requires zero issued quantity; cancellation preserves any partial issue.
-- Both release all unissued commitments without changing physical on-hand stock.
-- Proposal only: not applied to Neon; acceptance tests are deferred.
BEGIN;

CREATE FUNCTION sw_police.decide_stock_request(
 p_request_id text,p_outcome text,p_actor_ref text,p_decision_id text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $decide_stock_request$
DECLARE
 v_tick bigint; v_req sw_police.stock_request%ROWTYPE;
 v_line sw_police.stock_request_line%ROWTYPE;
 v_action text; v_type smallint; v_event bigint;
 v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_request_id,''))) NOT BETWEEN 1 AND 160
 OR p_outcome NOT IN ('denied','cancelled')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock request decision requires a valid outcome, reason, authority and provenance';
 END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:DECIDE:'||p_idempotency_key,9034));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_req FROM sw_police.stock_request
 WHERE request_id=p_request_id FOR UPDATE;
 SELECT * INTO STRICT v_line FROM sw_police.stock_request_line
 WHERE request_id=p_request_id FOR UPDATE;

 IF v_req.request_state IN ('fulfilled','denied','cancelled') THEN
  IF v_req.request_state=p_outcome THEN RETURN v_req.request_state; END IF;
  RAISE EXCEPTION 'terminal stock request cannot change outcome';
 END IF;
 IF p_outcome='denied' AND v_line.quantity_issued>0 THEN
  RAISE EXCEPTION 'a partly issued request cannot be denied; cancel its outstanding balance instead';
 END IF;
 v_action:=CASE WHEN p_outcome='denied'
  THEN 'resource.stock.deny_request' ELSE 'resource.stock.cancel_request' END;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  v_action,'stock_item',v_line.stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this stock request decision';
 END IF;

 v_attrs:=jsonb_build_object('operation','bp09_decide_stock_request',
  'request_id',p_request_id,'outcome',p_outcome,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:DECIDE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock request decision idempotency conflict';
  END IF;
  RETURN p_outcome;
 END IF;

 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_REQUEST_STATUS_CHANGED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request',NULL,p_request_id,
  p_source_ref,v_attrs,'BP09:STOCK:DECIDE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;

 -- Release all unissued commitments. Issued quantities remain in the ledger.
 UPDATE sw_police.stock_request_commitment
 SET commitment_state='released'
 WHERE request_line_id=v_line.request_line_id
  AND commitment_state IN ('reserved','partially_issued');

 UPDATE sw_police.stock_request_line
 SET quantity_reserved=quantity_issued
 WHERE request_line_id=v_line.request_line_id;

 UPDATE sw_police.stock_request
 SET request_state=p_outcome
 WHERE request_id=p_request_id;

 INSERT INTO sw_police.stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,
  actor_ref,decision_id,source_ref,source_event_id)
 VALUES(p_request_id,v_line.request_line_id,p_outcome,
  greatest(0,v_line.quantity_requested-v_line.quantity_issued),p_reason,
  v_tick,p_actor_ref,p_decision_id,p_source_ref||':REQUEST',v_event);

 RETURN p_outcome;
END
$decide_stock_request$;

REVOKE ALL ON FUNCTION sw_police.decide_stock_request(
 text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.decide_stock_request(
 text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.decide_stock_request(
 text,text,text,text,text,text,text
) IS 'BP30-authorised denial/cancellation of a BP09 stock request; releases unissued commitments, preserves issued history and never changes on-hand stock.';

COMMIT;

-- BP09 controlled stock requests, competing commitments and partial fulfilment.
-- A request is separate from inventory; reservations never alter on-hand quantity.
-- Proposal only: not applied to Neon and acceptance tests remain deferred.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_REQUEST_RECORDED','Police stock request recorded'),
 ('POLICE_STOCK_REQUEST_RESERVED','Police stock quantity reserved against available lots'),
 ('POLICE_STOCK_REQUEST_ISSUED','Reserved police stock issued against a request'),
 ('POLICE_STOCK_REQUEST_STATUS_CHANGED','Police stock request status changed')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.stock_request (
 request_id text PRIMARY KEY,
 requester_ref text NOT NULL,
 requesting_unit_id text,
 task_ref text,
 incident_ref text,
 priority text NOT NULL CHECK(priority IN ('critical','high','normal','low')),
 required_tick bigint NOT NULL CHECK(required_tick>=0),
 required_location_ref text NOT NULL,
 justification text NOT NULL CHECK(length(btrim(justification)) BETWEEN 10 AND 2000),
 request_state text NOT NULL CHECK(request_state IN
  ('open','partially_reserved','reserved','partially_issued','fulfilled','queued','denied','cancelled')),
 decision_id text NOT NULL,
 created_tick bigint NOT NULL CHECK(created_tick>=0),
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((request_state IN ('denied','cancelled')) OR true)
);
CREATE INDEX stock_request_state_idx ON sw_police.stock_request(request_state,priority,required_tick);

CREATE TABLE sw_police.stock_request_line (
 request_line_id text PRIMARY KEY,
 request_id text NOT NULL REFERENCES sw_police.stock_request(request_id),
 stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 quantity_requested numeric(14,3) NOT NULL CHECK(quantity_requested>0),
 quantity_reserved numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_reserved>=0),
 quantity_issued numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_issued>=0),
 substitute_approved boolean NOT NULL DEFAULT false,
 source_ref text NOT NULL UNIQUE,
 CHECK(quantity_reserved<=quantity_requested),
 CHECK(quantity_issued<=quantity_reserved)
);
CREATE INDEX stock_request_line_item_idx ON sw_police.stock_request_line(stock_item_id,request_id);

CREATE TABLE sw_police.stock_request_commitment (
 commitment_id text PRIMARY KEY,
 request_line_id text NOT NULL REFERENCES sw_police.stock_request_line(request_line_id),
 stock_lot_id text NOT NULL REFERENCES sw_police.stock_lot(stock_lot_id),
 quantity_reserved numeric(14,3) NOT NULL CHECK(quantity_reserved>0),
 quantity_issued numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_issued>=0),
 commitment_state text NOT NULL CHECK(commitment_state IN ('reserved','partially_issued','issued','released')),
 reserved_tick bigint NOT NULL CHECK(reserved_tick>=0),
 reserved_by_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
 CHECK(quantity_issued<=quantity_reserved),
 CHECK((commitment_state='issued' AND quantity_issued=quantity_reserved)
   OR commitment_state<>'issued')
);
CREATE INDEX stock_request_commitment_lot_idx
 ON sw_police.stock_request_commitment(stock_lot_id,commitment_state);

CREATE TABLE sw_police.stock_request_event (
 request_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id text NOT NULL REFERENCES sw_police.stock_request(request_id),
 request_line_id text REFERENCES sw_police.stock_request_line(request_line_id),
 event_kind text NOT NULL CHECK(event_kind IN
  ('reserved','issued','queued','denied','cancelled','substitute_approved','released')),
 quantity numeric(14,3),
 detail text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE TRIGGER stock_request_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.stock_request_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_event_mutation();

CREATE FUNCTION sw_police.guard_stock_request_mutation()
RETURNS trigger LANGUAGE plpgsql AS $stock_request_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'stock requests cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['request_state']) IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['request_state']) THEN
  RAISE EXCEPTION 'stock request facts are immutable';
 END IF;
 IF OLD.request_state IN ('fulfilled','denied','cancelled')
  OR NEW.request_state NOT IN ('open','partially_reserved','reserved','partially_issued',
    'fulfilled','queued','denied','cancelled') THEN
  RAISE EXCEPTION 'stock request is terminal or transition invalid';
 END IF;
 RETURN NEW;
END
$stock_request_guard$;
CREATE TRIGGER stock_request_immutable
BEFORE UPDATE OR DELETE ON sw_police.stock_request
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_stock_request_mutation();

CREATE FUNCTION sw_police.guard_stock_request_line_mutation()
RETURNS trigger LANGUAGE plpgsql AS $stock_request_line_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'stock request lines cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['quantity_reserved','quantity_issued','substitute_approved'])
  IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['quantity_reserved','quantity_issued','substitute_approved']) THEN
  RAISE EXCEPTION 'stock request line facts are immutable';
 END IF;
 IF NEW.quantity_reserved<NEW.quantity_issued OR NEW.quantity_issued<OLD.quantity_issued
  OR NEW.substitute_approved<OLD.substitute_approved THEN
  RAISE EXCEPTION 'reserved quantity cannot fall below issued quantity; issued quantity and approvals are monotonic';
 END IF;
 RETURN NEW;
END
$stock_request_line_guard$;
CREATE TRIGGER stock_request_line_immutable
BEFORE UPDATE OR DELETE ON sw_police.stock_request_line
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_stock_request_line_mutation();

CREATE FUNCTION sw_police.record_stock_request(
 p_request_id text,p_request_line_id text,p_stock_item_id text,p_quantity numeric,
 p_requester_ref text,p_requesting_unit_id text,p_task_ref text,p_incident_ref text,
 p_priority text,p_required_tick bigint,p_required_location_ref text,p_justification text,
 p_actor_ref text,p_decision_id text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $record_stock_request$
DECLARE v_tick bigint; v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_request_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_request_line_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_stock_item_id,''))) NOT BETWEEN 1 AND 160
 OR p_quantity IS NULL OR p_quantity<=0
 OR length(btrim(coalesce(p_requester_ref,''))) NOT BETWEEN 1 AND 200
 OR p_priority NOT IN ('critical','high','normal','low')
 OR p_required_tick IS NULL OR p_required_tick<0
 OR length(btrim(coalesce(p_required_location_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_justification,''))) NOT BETWEEN 10 AND 2000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock request requires item, quantity, priority, need, justification, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:REQUEST:'||p_idempotency_key,9030));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.request','stock_item',p_stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock request';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_stock_request','request_id',p_request_id,
  'request_line_id',p_request_line_id,'stock_item_id',p_stock_item_id,'quantity',p_quantity,
  'requester_ref',p_requester_ref,'requesting_unit_id',p_requesting_unit_id,
  'task_ref',p_task_ref,'incident_ref',p_incident_ref,'priority',p_priority,
  'required_tick',p_required_tick,'required_location_ref',p_required_location_ref,
  'justification',p_justification,'actor_ref',p_actor_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:REQUEST:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock request idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 PERFORM 1 FROM sw_police.stock_item WHERE stock_item_id=p_stock_item_id FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'requested stock item does not exist'; END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_REQUEST_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request',NULL,p_request_id,p_source_ref,
  v_attrs,'BP09:STOCK:REQUEST:'||p_idempotency_key) RETURNING event_id INTO v_event;
 INSERT INTO sw_police.stock_request(request_id,requester_ref,requesting_unit_id,
  task_ref,incident_ref,priority,required_tick,required_location_ref,justification,
  request_state,decision_id,created_tick,source_ref,source_event_id)
 VALUES(p_request_id,p_requester_ref,p_requesting_unit_id,p_task_ref,p_incident_ref,
  p_priority,p_required_tick,p_required_location_ref,p_justification,'open',
  p_decision_id,v_tick,p_source_ref,v_event);
 INSERT INTO sw_police.stock_request_line(request_line_id,request_id,stock_item_id,
  quantity_requested,source_ref)
 VALUES(p_request_line_id,p_request_id,p_stock_item_id,p_quantity,p_source_ref||':LINE');
 RETURN v_event;
END
$record_stock_request$;

CREATE FUNCTION sw_police.reserve_stock_request(
 p_request_line_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $reserve_stock_request$
DECLARE v_tick bigint; v_line sw_police.stock_request_line%ROWTYPE;
 v_req sw_police.stock_request%ROWTYPE; v_lot record; v_need numeric(14,3);
 v_free numeric(14,3); v_take numeric(14,3); v_reserved numeric(14,3):=0;
 v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
 v_commit_id text; v_n integer:=0;
BEGIN
 IF length(btrim(coalesce(p_request_line_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock reservation requires line, reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:RESERVE:'||p_idempotency_key,9031));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_line FROM sw_police.stock_request_line
 WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT v_req FROM sw_police.stock_request WHERE request_id=v_line.request_id FOR UPDATE;
 IF v_req.request_state IN ('fulfilled','denied','cancelled') THEN
  RAISE EXCEPTION 'terminal stock request cannot be reserved';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.reserve','stock_item',v_line.stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit stock reservation';
 END IF;
 v_need:=v_line.quantity_requested-v_line.quantity_reserved;
 IF v_need<=0 THEN RETURN v_line.quantity_reserved; END IF;
 v_attrs:=jsonb_build_object('operation','bp09_reserve_stock_request',
  'request_line_id',p_request_line_id,'quantity_needed',v_need,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:RESERVE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock reservation idempotency conflict';
  END IF;
  RETURN v_line.quantity_reserved;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_REQUEST_RESERVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request_line',NULL,p_request_line_id,
  p_source_ref,v_attrs,'BP09:STOCK:RESERVE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 FOR v_lot IN
  SELECT l.stock_lot_id,l.quantity_on_hand,l.expiry_tick,l.location_ref
  FROM sw_police.stock_lot l
  WHERE l.stock_item_id=v_line.stock_item_id AND l.lot_state='available'
   AND l.quantity_on_hand>0 AND (l.expiry_tick IS NULL OR l.expiry_tick>v_tick)
  ORDER BY l.expiry_tick NULLS LAST,l.stock_lot_id
  FOR UPDATE
 LOOP
  SELECT coalesce(sum(c.quantity_reserved-c.quantity_issued),0) INTO v_free
  FROM sw_police.stock_request_commitment c
  WHERE c.stock_lot_id=v_lot.stock_lot_id AND c.commitment_state IN ('reserved','partially_issued');
  v_free:=greatest(0,v_lot.quantity_on_hand-v_free);
  v_take:=least(v_need-v_reserved,v_free);
  IF v_take>0 THEN
   v_n:=v_n+1;
   v_commit_id:='SWPS-STOCK-COMMIT:'||p_request_line_id||':'||v_event||':'||v_n;
   INSERT INTO sw_police.stock_request_commitment(commitment_id,request_line_id,
    stock_lot_id,quantity_reserved,commitment_state,reserved_tick,reserved_by_ref,
    decision_id,source_ref,source_event_id)
   VALUES(v_commit_id,p_request_line_id,v_lot.stock_lot_id,v_take,'reserved',
    v_tick,p_actor_ref,p_decision_id,p_source_ref||':'||v_n,v_event);
   v_reserved:=v_reserved+v_take;
  END IF;
  EXIT WHEN v_reserved>=v_need;
 END LOOP;
 UPDATE sw_police.stock_request_line SET quantity_reserved=quantity_reserved+v_reserved
 WHERE request_line_id=p_request_line_id;
 UPDATE sw_police.stock_request SET request_state=
  CASE WHEN v_line.quantity_reserved+v_reserved>=v_line.quantity_requested THEN 'reserved'
       WHEN v_line.quantity_reserved+v_reserved>0 THEN 'partially_reserved'
       ELSE 'queued' END
 WHERE request_id=v_req.request_id;
 INSERT INTO sw_police.stock_request_event(request_id,request_line_id,event_kind,
  quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id)
 VALUES(v_req.request_id,p_request_line_id,
  CASE WHEN v_reserved=0 THEN 'queued' ELSE 'reserved' END,
  v_reserved,p_reason,v_tick,p_actor_ref,p_decision_id,p_source_ref||':EVENT',v_event);
 RETURN v_line.quantity_reserved+v_reserved;
END
$reserve_stock_request$;

CREATE FUNCTION sw_police.issue_stock_request(
 p_request_line_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $issue_stock_request$
DECLARE v_tick bigint; v_line sw_police.stock_request_line%ROWTYPE;
 v_req sw_police.stock_request%ROWTYPE; v_c record; v_remaining numeric(14,3);
 v_take numeric(14,3); v_event bigint; v_type smallint; v_attrs jsonb;
 v_prior sw_core.simulation_event%ROWTYPE; v_issued numeric(14,3):=0; v_n integer:=0;
BEGIN
 IF length(btrim(coalesce(p_request_line_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'stock issue requires line, reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:ISSUE-REQUEST:'||p_idempotency_key,9032));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_line FROM sw_police.stock_request_line
 WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT v_req FROM sw_police.stock_request WHERE request_id=v_line.request_id FOR UPDATE;
 IF v_req.request_state IN ('fulfilled','denied','cancelled') THEN
  RAISE EXCEPTION 'terminal stock request cannot be issued';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.issue_request','stock_item',v_line.stock_item_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit request issue';
 END IF;
 v_remaining:=v_line.quantity_reserved-v_line.quantity_issued;
 IF v_remaining<=0 THEN RETURN v_line.quantity_issued; END IF;
 v_attrs:=jsonb_build_object('operation','bp09_issue_stock_request',
  'request_line_id',p_request_line_id,'quantity_to_issue',v_remaining,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:ISSUE-REQUEST:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'stock request issue idempotency conflict';
  END IF;
  RETURN v_line.quantity_issued;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_REQUEST_ISSUED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request_line',NULL,p_request_line_id,
  p_source_ref,v_attrs,'BP09:STOCK:ISSUE-REQUEST:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 FOR v_c IN
  SELECT c.*,l.stock_item_id,l.lot_reference,l.location_ref,l.expiry_tick
  FROM sw_police.stock_request_commitment c
  JOIN sw_police.stock_lot l USING(stock_lot_id)
  WHERE c.request_line_id=p_request_line_id
   AND c.commitment_state IN ('reserved','partially_issued')
  ORDER BY l.expiry_tick NULLS LAST,l.stock_lot_id
  FOR UPDATE OF c,l
 LOOP
  v_take:=least(v_remaining,(v_c.quantity_reserved-v_c.quantity_issued));
  IF v_take>0 THEN
   -- Release the committed slice inside this transaction before the stock writer
   -- checks uncommitted availability. A failure rolls both changes back.
   UPDATE sw_police.stock_request_commitment SET quantity_issued=quantity_issued+v_take,
    commitment_state=CASE WHEN quantity_issued+v_take>=quantity_reserved
      THEN 'issued' ELSE 'partially_issued' END
   WHERE commitment_id=v_c.commitment_id;
   PERFORM sw_police.record_stock_movement(
    v_c.stock_item_id,v_c.lot_reference,'issue',v_take,v_c.location_ref,
    v_c.expiry_tick,NULL,p_actor_ref,p_decision_id,
    'Request '||v_req.request_id||': '||p_reason,
    'BP09:REQ:'||md5(p_source_ref||'|'||v_c.stock_lot_id),
    'BP09:REQ:'||md5(p_request_line_id||'|'||p_idempotency_key||'|'||v_c.stock_lot_id)
   );
   v_remaining:=v_remaining-v_take;
   v_issued:=v_issued+v_take;
  END IF;
  EXIT WHEN v_remaining<=0;
 END LOOP;
 UPDATE sw_police.stock_request_line SET quantity_issued=quantity_issued+v_issued
 WHERE request_line_id=p_request_line_id;
 UPDATE sw_police.stock_request SET request_state=
  CASE WHEN v_line.quantity_issued+v_issued>=v_line.quantity_requested THEN 'fulfilled'
       WHEN v_line.quantity_issued+v_issued>0 THEN 'partially_issued'
       ELSE 'queued' END
 WHERE request_id=v_req.request_id;
 INSERT INTO sw_police.stock_request_event(request_id,request_line_id,event_kind,
  quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id)
 VALUES(v_req.request_id,p_request_line_id,'issued',v_issued,p_reason,v_tick,
  p_actor_ref,p_decision_id,p_source_ref||':EVENT',v_event);
 RETURN v_line.quantity_issued+v_issued;
END
$issue_stock_request$;

CREATE FUNCTION sw_police.release_stock_request_commitment(
 p_commitment_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $release_stock_commitment$
DECLARE v_tick bigint; v_c sw_police.stock_request_commitment%ROWTYPE;
 v_req_id text; v_type smallint; v_event bigint; v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
BEGIN
 IF length(btrim(coalesce(p_commitment_id,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'commitment release requires reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:RELEASE:'||p_idempotency_key,9033));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_c FROM sw_police.stock_request_commitment
 WHERE commitment_id=p_commitment_id FOR UPDATE;
 SELECT request_id INTO STRICT v_req_id FROM sw_police.stock_request_line
 WHERE request_line_id=v_c.request_line_id;
 IF v_c.commitment_state NOT IN ('reserved','partially_issued') THEN
  RAISE EXCEPTION 'only active stock commitments can be released';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.release_reservation','stock_item',
  (SELECT stock_item_id FROM sw_police.stock_lot WHERE stock_lot_id=v_c.stock_lot_id),v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit commitment release';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_release_stock_commitment',
  'commitment_id',p_commitment_id,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:RELEASE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'commitment release idempotency conflict';
  END IF;
  RETURN;
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_REQUEST_STATUS_CHANGED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request_commitment',NULL,p_commitment_id,
  p_source_ref,v_attrs,'BP09:STOCK:RELEASE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 UPDATE sw_police.stock_request_commitment SET commitment_state='released'
 WHERE commitment_id=p_commitment_id;
 UPDATE sw_police.stock_request_line SET quantity_reserved=
  quantity_reserved-(v_c.quantity_reserved-v_c.quantity_issued)
 WHERE request_line_id=v_c.request_line_id;
 INSERT INTO sw_police.stock_request_event(request_id,event_kind,quantity,detail,
  effective_tick,actor_ref,decision_id,source_ref,source_event_id)
 VALUES(v_req_id,'released',v_c.quantity_reserved-v_c.quantity_issued,p_reason,
  v_tick,p_actor_ref,p_decision_id,p_source_ref||':EVENT',v_event);
 UPDATE sw_police.stock_request r SET request_state=
  CASE WHEN l.quantity_issued>=l.quantity_requested THEN 'fulfilled'
       WHEN l.quantity_reserved>=l.quantity_requested THEN 'reserved'
       WHEN l.quantity_reserved>0 THEN 'partially_reserved'
       ELSE 'queued' END
 FROM sw_police.stock_request_line l
 WHERE l.request_id=r.request_id AND l.request_line_id=v_c.request_line_id;
END
$release_stock_commitment$;

-- Protect committed quantities from ordinary stock issues. Request fulfilment
-- updates its commitment within the same transaction before invoking the stock writer.
CREATE FUNCTION sw_police.guard_stock_issue_against_commitments()
RETURNS trigger LANGUAGE plpgsql AS $stock_commitment_guard$
DECLARE v_reserved numeric(14,3); v_prior_balance numeric(14,3);
BEGIN
 IF NEW.movement_kind='issued' THEN
  v_prior_balance:=NEW.balance_after-NEW.quantity_delta;
  SELECT coalesce(sum(c.quantity_reserved-c.quantity_issued),0) INTO v_reserved
  FROM sw_police.stock_request_commitment c
  WHERE c.stock_lot_id=NEW.stock_lot_id
   AND c.commitment_state IN ('reserved','partially_issued');
  IF v_prior_balance-v_reserved < abs(NEW.quantity_delta) THEN
   RAISE EXCEPTION 'stock issue would consume quantity committed to another request';
  END IF;
 END IF;
 RETURN NEW;
END
$stock_commitment_guard$;
CREATE TRIGGER stock_issue_respects_commitments
BEFORE INSERT ON sw_police.stock_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_stock_issue_against_commitments();

CREATE VIEW sw_police.stock_request_status AS
SELECT r.request_id,r.requester_ref,r.requesting_unit_id,r.task_ref,r.incident_ref,
 r.priority,r.required_tick,r.request_state,l.request_line_id,l.stock_item_id,
 l.quantity_requested,l.quantity_reserved,l.quantity_issued,
 greatest(0,l.quantity_requested-l.quantity_issued) AS quantity_outstanding,
 greatest(0,l.quantity_requested-l.quantity_reserved) AS quantity_unreserved
FROM sw_police.stock_request r JOIN sw_police.stock_request_line l USING(request_id);

REVOKE ALL ON sw_police.stock_request,sw_police.stock_request_line,
 sw_police.stock_request_commitment,sw_police.stock_request_event,
 sw_police.stock_request_status FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.stock_request,sw_police.stock_request_line,
 sw_police.stock_request_commitment,sw_police.stock_request_event,
 sw_police.stock_request_status TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_stock_request(
 text,text,text,numeric,text,text,text,text,text,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_stock_request(
 text,text,text,numeric,text,text,text,text,text,bigint,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reserve_stock_request(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.reserve_stock_request(text,text,text,text,text,text)
 TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.issue_stock_request(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.issue_stock_request(text,text,text,text,text,text)
 TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.release_stock_request_commitment(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.release_stock_request_commitment(text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON TABLE sw_police.stock_request_commitment IS
 'Reserved quantities are commitments against existing lot balances; they do not change physical on-hand stock. Competing requests cannot reserve the same quantity twice.';
COMMENT ON VIEW sw_police.stock_request_status IS
 'Request projection reports requested, reserved, issued and outstanding quantities without representing unissued stock as fulfilled.';

COMMIT;

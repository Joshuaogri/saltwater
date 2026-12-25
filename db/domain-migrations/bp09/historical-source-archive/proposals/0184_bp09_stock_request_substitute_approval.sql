-- BP09 explicit substitute approval for a single-item stock request.
-- Preserves the originally requested item and authorises one substitute before reservation.
-- Substitutes must use the same unit of measure as the requested stock item.
-- Existing reservation/issue writers continue to operate on the approved line item.
-- Proposal only: not applied to Neon; acceptance tests remain deferred.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_SUBSTITUTE_APPROVED','Substitute stock item approved for a police stock request')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.stock_request_substitute_approval (
 substitute_approval_id text PRIMARY KEY,
 request_id text NOT NULL REFERENCES sw_police.stock_request(request_id),
 request_line_id text NOT NULL UNIQUE REFERENCES sw_police.stock_request_line(request_line_id),
 requested_stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 substitute_stock_item_id text NOT NULL REFERENCES sw_police.stock_item(stock_item_id),
 approved_tick bigint NOT NULL CHECK(approved_tick>=0),
 approved_by_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK(requested_stock_item_id<>substitute_stock_item_id)
);

CREATE FUNCTION sw_police.reject_stock_substitute_approval_mutation()
RETURNS trigger LANGUAGE plpgsql AS $substitute_approval_immutable$
BEGIN
 RAISE EXCEPTION 'stock substitute approvals are append-only';
END
$substitute_approval_immutable$;

CREATE TRIGGER stock_substitute_approval_immutable
BEFORE UPDATE OR DELETE ON sw_police.stock_request_substitute_approval
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_substitute_approval_mutation();

-- Permit only the one authorised transition from requested item to approved
-- substitute; quantities and all other line facts remain protected.
CREATE OR REPLACE FUNCTION sw_police.guard_stock_request_line_mutation()
RETURNS trigger LANGUAGE plpgsql AS $stock_request_line_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'stock request lines cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['quantity_reserved','quantity_issued','substitute_approved','stock_item_id'])
  IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['quantity_reserved','quantity_issued','substitute_approved','stock_item_id']) THEN
  RAISE EXCEPTION 'stock request line facts are immutable';
 END IF;
 IF NEW.quantity_reserved<NEW.quantity_issued OR NEW.quantity_issued<OLD.quantity_issued
  OR NEW.substitute_approved<OLD.substitute_approved THEN
  RAISE EXCEPTION 'reserved quantity cannot fall below issued quantity; issued quantity and approvals are monotonic';
 END IF;
 IF NEW.stock_item_id IS DISTINCT FROM OLD.stock_item_id THEN
  IF OLD.substitute_approved OR NOT NEW.substitute_approved
   OR OLD.quantity_reserved<>0 OR OLD.quantity_issued<>0
   OR NOT EXISTS (
    SELECT 1 FROM sw_police.stock_request_substitute_approval a
    WHERE a.request_line_id=OLD.request_line_id
     AND a.requested_stock_item_id=OLD.stock_item_id
     AND a.substitute_stock_item_id=NEW.stock_item_id
   ) THEN
   RAISE EXCEPTION 'stock item can change only through a matching approved substitute decision before reservation';
  END IF;
 ELSIF NEW.substitute_approved IS DISTINCT FROM OLD.substitute_approved THEN
  RAISE EXCEPTION 'substitute approval flag must change with the approved substitute item';
 END IF;
 RETURN NEW;
END
$stock_request_line_guard$;

CREATE FUNCTION sw_police.approve_stock_request_substitute(
 p_request_line_id text,p_substitute_stock_item_id text,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $approve_stock_substitute$
DECLARE
 v_tick bigint; v_line sw_police.stock_request_line%ROWTYPE;
 v_req sw_police.stock_request%ROWTYPE; v_type smallint; v_event bigint;
 v_attrs jsonb; v_prior sw_core.simulation_event%ROWTYPE;
 v_approval_id text; v_requested_uom text; v_substitute_uom text;
BEGIN
 IF length(btrim(coalesce(p_request_line_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_substitute_stock_item_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'substitute approval requires request line, substitute item, actor, authority, reason and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:STOCK:SUBSTITUTE:'||p_idempotency_key,9041));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_line FROM sw_police.stock_request_line
 WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT v_req FROM sw_police.stock_request
 WHERE request_id=v_line.request_id FOR UPDATE;
 -- Replay is checked before mutable lifecycle guards so a successful approval
 -- remains idempotent after the line has subsequently been reserved or issued.
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:STOCK:SUBSTITUTE:'||p_idempotency_key;
 IF FOUND THEN
  SELECT jsonb_build_object('operation','bp09_approve_stock_substitute',
   'request_id',v_req.request_id,'request_line_id',p_request_line_id,
   'requested_stock_item_id',a.requested_stock_item_id,
   'substitute_stock_item_id',a.substitute_stock_item_id,
   'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason)
  INTO v_attrs FROM sw_police.stock_request_substitute_approval a
  WHERE a.request_line_id=p_request_line_id;
  IF v_attrs IS NULL OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs
   OR (SELECT substitute_stock_item_id FROM sw_police.stock_request_substitute_approval
       WHERE request_line_id=p_request_line_id)<>p_substitute_stock_item_id THEN
   RAISE EXCEPTION 'stock substitute approval idempotency conflict';
  END IF;
  RETURN p_substitute_stock_item_id;
 END IF;
 IF v_req.request_state IN ('fulfilled','denied','cancelled')
  OR v_line.quantity_reserved<>0 OR v_line.quantity_issued<>0 THEN
  RAISE EXCEPTION 'substitute must be approved before reservation, issue or terminal request state';
 END IF;
 IF p_substitute_stock_item_id=v_line.stock_item_id THEN
  RAISE EXCEPTION 'substitute must be a different existing stock item';
 END IF;
 -- Quantities on a request line are expressed in the stock item's unit.
 -- A substitute with a different unit would silently change the meaning
 -- of the requested quantity during reservation and issue.
 SELECT unit_of_measure INTO STRICT v_requested_uom
 FROM sw_police.stock_item
 WHERE stock_item_id=v_line.stock_item_id
 FOR SHARE;
 SELECT unit_of_measure INTO STRICT v_substitute_uom
 FROM sw_police.stock_item
 WHERE stock_item_id=p_substitute_stock_item_id
 FOR SHARE;
 IF v_requested_uom IS DISTINCT FROM v_substitute_uom THEN
  RAISE EXCEPTION 'substitute stock item must use the same unit of measure as the requested item';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.stock.approve_substitute','stock_request_line',p_request_line_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit substitute approval';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_approve_stock_substitute',
  'request_id',v_req.request_id,'request_line_id',p_request_line_id,
  'requested_stock_item_id',v_line.stock_item_id,
  'substitute_stock_item_id',p_substitute_stock_item_id,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 IF v_line.substitute_approved THEN
  RAISE EXCEPTION 'a substitute is already approved for this request line';
 END IF;
 SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type
 WHERE event_code='POLICE_STOCK_SUBSTITUTE_APPROVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_type,transaction_timestamp(),v_tick,'stock_request_line',NULL,
  p_request_line_id,p_source_ref,v_attrs,'BP09:STOCK:SUBSTITUTE:'||p_idempotency_key)
 RETURNING event_id INTO v_event;
 v_approval_id:='SWPS-SUBSTITUTE:'||md5(p_request_line_id||'|'||p_idempotency_key);
 INSERT INTO sw_police.stock_request_substitute_approval(
  substitute_approval_id,request_id,request_line_id,requested_stock_item_id,
  substitute_stock_item_id,approved_tick,approved_by_ref,decision_id,reason,
  source_ref,source_event_id)
 VALUES(v_approval_id,v_req.request_id,p_request_line_id,v_line.stock_item_id,
  p_substitute_stock_item_id,v_tick,p_actor_ref,p_decision_id,p_reason,
  p_source_ref,v_event);
 UPDATE sw_police.stock_request_line
 SET stock_item_id=p_substitute_stock_item_id,substitute_approved=true
 WHERE request_line_id=p_request_line_id;
 RETURN p_substitute_stock_item_id;
END
$approve_stock_substitute$;

CREATE VIEW sw_police.stock_request_substitute_history AS
SELECT a.substitute_approval_id,a.request_id,a.request_line_id,
 a.requested_stock_item_id,a.substitute_stock_item_id,a.approved_tick,
 a.approved_by_ref,a.decision_id,a.reason,a.source_ref,a.source_event_id
FROM sw_police.stock_request_substitute_approval a;

REVOKE ALL ON sw_police.stock_request_substitute_approval,
 sw_police.stock_request_substitute_history
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.stock_request_substitute_approval,
 sw_police.stock_request_substitute_history TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.approve_stock_request_substitute(
 text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.approve_stock_request_substitute(
 text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.approve_stock_request_substitute(
 text,text,text,text,text,text,text
) IS 'BP30-authorised, append-only substitute approval before any reservation or issue. Requires matching units of measure, preserves the originally requested item and changes the request line to the approved substitute so existing BP09 reservation and issue writers remain authoritative.';

COMMIT;

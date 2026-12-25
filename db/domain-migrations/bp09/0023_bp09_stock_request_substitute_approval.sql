-- BP09 explicit, append-only substitute approval before any stock reservation or issue.
-- Substitutes must share the requested item's unit of measure.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_stock_request_line') IS NULL THEN
  RAISE EXCEPTION 'BP09 stock substitute approval requires the stock request foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_stock_request_substitute_approval (
 substitute_approval_id text PRIMARY KEY,
 request_id text NOT NULL REFERENCES sw_police.resource_stock_request(request_id) ON DELETE RESTRICT,
 request_line_id text NOT NULL UNIQUE REFERENCES sw_police.resource_stock_request_line(request_line_id) ON DELETE RESTRICT,
 requested_stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
 substitute_stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
 approved_tick bigint NOT NULL CHECK(approved_tick>=0),
 approved_by_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 CHECK(requested_stock_item_id<>substitute_stock_item_id)
);

ALTER TABLE sw_police.resource_stock_request_event
 DROP CONSTRAINT resource_stock_request_event_event_kind_check;
ALTER TABLE sw_police.resource_stock_request_event
 ADD CONSTRAINT resource_stock_request_event_event_kind_check
 CHECK(event_kind IN ('submitted','approved','reserved','issued','queued','denied','cancelled','released','substitute_approved'));

CREATE FUNCTION sw_police.reject_stock_substitute_approval_mutation()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 RAISE EXCEPTION 'BP09 stock substitute approvals are append-only';
END
$guard$;
CREATE TRIGGER resource_stock_substitute_approval_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_request_substitute_approval
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_stock_substitute_approval_mutation();
CREATE TRIGGER resource_stock_substitute_approval_no_truncate
BEFORE TRUNCATE ON sw_police.resource_stock_request_substitute_approval
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

-- Replace the request-line guard with the one explicitly authorised item-change transition.
CREATE OR REPLACE FUNCTION sw_police.guard_resource_stock_request_line_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stock request line changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock request lines cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['stock_item_id','quantity_approved','quantity_reserved','quantity_issued','substitute_approved','line_state'])
  IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['stock_item_id','quantity_approved','quantity_reserved','quantity_issued','substitute_approved','line_state'])
  OR NEW.quantity_approved<OLD.quantity_approved OR NEW.quantity_reserved<NEW.quantity_issued
  OR (NEW.quantity_reserved<OLD.quantity_reserved AND NOT (NEW.line_state IN ('denied','cancelled') AND NEW.quantity_reserved=NEW.quantity_issued))
  OR NEW.quantity_issued<OLD.quantity_issued THEN
  RAISE EXCEPTION 'BP09 stock request line facts and quantities are immutable/monotonic';
 END IF;
 IF NEW.stock_item_id IS DISTINCT FROM OLD.stock_item_id THEN
  IF OLD.substitute_approved OR NOT NEW.substitute_approved
   OR OLD.quantity_reserved<>0 OR OLD.quantity_issued<>0
   OR NOT EXISTS(
    SELECT 1 FROM sw_police.resource_stock_request_substitute_approval a
    WHERE a.request_line_id=OLD.request_line_id
     AND a.requested_stock_item_id=OLD.stock_item_id
     AND a.substitute_stock_item_id=NEW.stock_item_id
   ) THEN
   RAISE EXCEPTION 'BP09 stock item can change only through a matching approved substitute before reservation';
  END IF;
 ELSIF NEW.substitute_approved IS DISTINCT FROM OLD.substitute_approved THEN
  RAISE EXCEPTION 'BP09 substitute approval flag must change with the approved substitute item';
 END IF;
 RETURN NEW;
END
$guard$;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_SUBSTITUTE_APPROVED','Substitute stock item approved for a police stock request')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_approve_stock_request_substitute(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_line_id text,p_substitute_stock_item_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $approve_stock_substitute$
DECLARE actor text; line sw_police.resource_stock_request_line%ROWTYPE;
 req sw_police.resource_stock_request%ROWTYPE; requested_uom text; substitute_uom text;
 event_id bigint; attrs jsonb; approval_id text;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_request_line',p_request_line_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_line_id'=p_request_line_id
   AND e.attributes->>'substitute_stock_item_id'=p_substitute_stock_item_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock substitute idempotency conflict'; END IF;
  RETURN p_substitute_stock_item_id;
 END IF;
 SELECT * INTO STRICT line FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT req FROM sw_police.resource_stock_request WHERE request_id=line.request_id FOR UPDATE;
 IF req.request_state IN ('fulfilled','denied','cancelled') OR line.quantity_reserved<>0 OR line.quantity_issued<>0
  OR line.substitute_approved OR p_substitute_stock_item_id=line.stock_item_id
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 substitute must be a different item and approved before reservation or issue';
 END IF;
 SELECT unit_of_measure INTO STRICT requested_uom FROM sw_police.resource_stock_item
  WHERE stock_item_id=line.stock_item_id;
 SELECT unit_of_measure INTO STRICT substitute_uom FROM sw_police.resource_stock_item
  WHERE stock_item_id=p_substitute_stock_item_id AND active=true;
 IF requested_uom IS DISTINCT FROM substitute_uom THEN
  RAISE EXCEPTION 'BP09 substitute stock item must use the same unit of measure as the requested item';
 END IF;
 attrs:=jsonb_build_object('operation','stock_request_substitute_approval',
  'request_id',req.request_id,'request_line_id',p_request_line_id,
  'requested_stock_item_id',line.stock_item_id,'substitute_stock_item_id',p_substitute_stock_item_id,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_SUBSTITUTE_APPROVED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 approval_id:='SWPS-STOCK-SUBSTITUTE-'||md5(p_request_line_id||':'||p_idempotency_key);
 INSERT INTO sw_police.resource_stock_request_substitute_approval(
  substitute_approval_id,request_id,request_line_id,requested_stock_item_id,substitute_stock_item_id,
  approved_tick,approved_by_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(approval_id,req.request_id,p_request_line_id,line.stock_item_id,p_substitute_stock_item_id,
  p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_request_line SET stock_item_id=p_substitute_stock_item_id,
  substitute_approved=true WHERE request_line_id=p_request_line_id;
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(req.request_id,p_request_line_id,'substitute_approved',line.quantity_requested,p_reason,
  p_expected_tick,actor,p_decision_id,p_source_ref||':REQUEST',event_id);
 RETURN p_substitute_stock_item_id;
END
$approve_stock_substitute$;

CREATE VIEW sw_police.resource_stock_request_substitute_history AS
SELECT substitute_approval_id,request_id,request_line_id,requested_stock_item_id,
 substitute_stock_item_id,approved_tick,approved_by_ref,decision_id,reason,source_ref,source_event_id
FROM sw_police.resource_stock_request_substitute_approval;

ALTER TABLE sw_police.resource_stock_request_substitute_approval OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.reject_stock_substitute_approval_mutation() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_stock_request_substitute_approval,
 sw_police.resource_stock_request_substitute_history FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_stock_request_substitute_approval,
 sw_police.resource_stock_request_substitute_history TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.reject_stock_substitute_approval_mutation(),
 sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text)
 TO sw_game_command;

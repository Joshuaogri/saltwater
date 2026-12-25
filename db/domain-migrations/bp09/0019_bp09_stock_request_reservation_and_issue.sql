-- BP09 controlled stock requests, FEFO reservations, partial issue and cancellation.
-- Requests reserve commitments without reducing physical on-hand stock; issue does.
-- Reservations select available, unexpired lots in first-expiring-first-out (FEFO) order.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_stock_balance') IS NULL THEN
  RAISE EXCEPTION 'BP09 stock requests require the canonical stock ledger foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_stock_request (
 request_id text PRIMARY KEY,
 requester_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id) ON DELETE RESTRICT,
 requesting_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
 task_ref text,
 incident_ref text,
 priority text NOT NULL CHECK(priority IN ('critical','high','normal','low')),
 required_tick bigint NOT NULL CHECK(required_tick>=0),
 required_location_ref text NOT NULL,
 justification text NOT NULL CHECK(length(btrim(justification)) BETWEEN 10 AND 2000),
 request_state text NOT NULL CHECK(request_state IN
  ('open','approved','queued','partially_reserved','reserved','partially_issued','fulfilled','denied','cancelled')),
 decision_id text NOT NULL,
 created_tick bigint NOT NULL CHECK(created_tick>=0),
 actor_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);
CREATE INDEX resource_stock_request_state_idx
 ON sw_police.resource_stock_request(request_state,priority,required_tick);

CREATE TABLE sw_police.resource_stock_request_line (
 request_line_id text PRIMARY KEY,
 request_id text NOT NULL UNIQUE REFERENCES sw_police.resource_stock_request(request_id) ON DELETE RESTRICT,
 stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
 quantity_requested numeric(14,3) NOT NULL CHECK(quantity_requested>0),
 quantity_approved numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_approved>=0),
 quantity_reserved numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_reserved>=0),
 quantity_issued numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_issued>=0),
 substitute_approved boolean NOT NULL DEFAULT false,
 line_state text NOT NULL CHECK(line_state IN
  ('open','approved','queued','partially_reserved','reserved','partially_issued','fulfilled','denied','cancelled')),
 source_ref text NOT NULL UNIQUE,
 CHECK(quantity_approved<=quantity_requested),
 CHECK(quantity_reserved<=quantity_approved),
 CHECK(quantity_issued<=quantity_reserved)
);
CREATE INDEX resource_stock_request_line_item_idx
 ON sw_police.resource_stock_request_line(stock_item_id,request_id);

CREATE TABLE sw_police.resource_stock_request_commitment (
 commitment_id text PRIMARY KEY,
 request_line_id text NOT NULL REFERENCES sw_police.resource_stock_request_line(request_line_id) ON DELETE RESTRICT,
 stock_lot_id text NOT NULL REFERENCES sw_police.resource_stock_lot(stock_lot_id) ON DELETE RESTRICT,
 quantity_reserved numeric(14,3) NOT NULL CHECK(quantity_reserved>0),
 quantity_issued numeric(14,3) NOT NULL DEFAULT 0 CHECK(quantity_issued>=0),
 commitment_state text NOT NULL CHECK(commitment_state IN ('reserved','partially_issued','issued','released')),
 reserved_tick bigint NOT NULL CHECK(reserved_tick>=0),
 reserved_by_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 CHECK(quantity_issued<=quantity_reserved)
);
CREATE INDEX resource_stock_request_commitment_lot_idx
 ON sw_police.resource_stock_request_commitment(stock_lot_id,commitment_state);

CREATE OR REPLACE VIEW sw_police.resource_stock_balance AS
SELECT i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,i.reorder_threshold,
 l.location_ref,
 sum(greatest(l.quantity_on_hand-COALESCE(r.reserved_quantity,0),0))
  FILTER(WHERE l.lot_state='available' AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick)) AS available_quantity,
 sum(l.quantity_on_hand) AS physical_quantity,
 i.restricted_use,
 (sum(greatest(l.quantity_on_hand-COALESCE(r.reserved_quantity,0),0))
  FILTER(WHERE l.lot_state='available' AND (l.expiry_tick IS NULL OR l.expiry_tick>s.world_tick))<i.reorder_threshold) AS below_reorder_threshold
FROM sw_police.resource_stock_item i
JOIN sw_police.resource_stock_lot l ON l.stock_item_id=i.stock_item_id
CROSS JOIN sw_runtime.state s
LEFT JOIN LATERAL (
 SELECT sum(c.quantity_reserved-c.quantity_issued) AS reserved_quantity
 FROM sw_police.resource_stock_request_commitment c
 WHERE c.stock_lot_id=l.stock_lot_id AND c.commitment_state IN ('reserved','partially_issued')
) r ON true
WHERE s.singleton=1
GROUP BY i.stock_item_id,i.item_code,i.item_name,i.unit_of_measure,i.reorder_threshold,
 l.location_ref,i.restricted_use;

CREATE TABLE sw_police.resource_stock_request_event (
 request_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id text NOT NULL REFERENCES sw_police.resource_stock_request(request_id) ON DELETE RESTRICT,
 request_line_id text REFERENCES sw_police.resource_stock_request_line(request_line_id) ON DELETE RESTRICT,
 event_kind text NOT NULL CHECK(event_kind IN
  ('submitted','approved','reserved','issued','queued','denied','cancelled','released')),
 quantity numeric(14,3),
 detail text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);

CREATE FUNCTION sw_police.guard_resource_stock_request_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stock request changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock requests cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['request_state']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['request_state'])
  OR OLD.request_state IN ('fulfilled','denied','cancelled')
  OR NEW.request_state NOT IN ('open','approved','queued','partially_reserved','reserved','partially_issued','fulfilled','denied','cancelled') THEN
  RAISE EXCEPTION 'BP09 stock request facts are immutable or terminal transition is invalid';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE FUNCTION sw_police.guard_resource_stock_request_line_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stock request line changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock request lines cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['quantity_approved','quantity_reserved','quantity_issued','substitute_approved','line_state'])
  IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['quantity_approved','quantity_reserved','quantity_issued','substitute_approved','line_state'])
  OR NEW.quantity_approved<OLD.quantity_approved OR NEW.quantity_reserved<NEW.quantity_issued
  OR (NEW.quantity_reserved<OLD.quantity_reserved AND NOT (NEW.line_state IN ('denied','cancelled') AND NEW.quantity_reserved=NEW.quantity_issued))
  OR NEW.quantity_issued<OLD.quantity_issued THEN
  RAISE EXCEPTION 'BP09 stock request line facts and quantities are immutable/monotonic';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE FUNCTION sw_police.guard_resource_stock_request_commitment_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 stock commitments require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 stock commitments cannot be deleted'; END IF;
 IF (OLD.commitment_id,OLD.request_line_id,OLD.stock_lot_id,OLD.quantity_reserved,
     OLD.reserved_tick,OLD.reserved_by_ref,OLD.decision_id,OLD.source_ref,OLD.source_event_id)
    IS DISTINCT FROM
    (NEW.commitment_id,NEW.request_line_id,NEW.stock_lot_id,NEW.quantity_reserved,
     NEW.reserved_tick,NEW.reserved_by_ref,NEW.decision_id,NEW.source_ref,NEW.source_event_id)
    OR NEW.quantity_issued<OLD.quantity_issued OR NEW.quantity_issued>NEW.quantity_reserved THEN
  RAISE EXCEPTION 'BP09 stock commitment origin is immutable and issued quantity is monotonic';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_stock_request_guard BEFORE UPDATE OR DELETE ON sw_police.resource_stock_request
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_request_change();
CREATE TRIGGER resource_stock_request_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_request
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_request_line_guard BEFORE UPDATE OR DELETE ON sw_police.resource_stock_request_line
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_request_line_change();
CREATE TRIGGER resource_stock_request_line_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_request_line
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_request_commitment_guard BEFORE UPDATE OR DELETE ON sw_police.resource_stock_request_commitment
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_stock_request_commitment_change();
CREATE TRIGGER resource_stock_request_commitment_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_request_commitment
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_request_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_stock_request_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_request_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_stock_request_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_STOCK_REQUEST_RECORDED','Police stock request recorded'),
 ('POLICE_STOCK_REQUEST_APPROVED','Police stock request quantity approved'),
 ('POLICE_STOCK_REQUEST_RESERVED','Police stock quantity reserved against available lots'),
 ('POLICE_STOCK_REQUEST_ISSUED','Reserved police stock issued against a request'),
 ('POLICE_STOCK_REQUEST_STATUS_CHANGED','Police stock request status changed')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_record_stock_request(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_id text,p_request_line_id text,p_stock_item_id text,p_requester_personnel_id uuid,
 p_requesting_unit_id text,p_task_ref text,p_incident_ref text,p_priority text,
 p_quantity numeric,p_required_tick bigint,p_required_location_ref text,p_justification text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $record_stock_request$
DECLARE actor text; item sw_police.resource_stock_item%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_item',p_stock_item_id,p_expected_tick);
 IF p_request_id IS NULL OR p_request_line_id IS NULL OR p_requester_personnel_id IS NULL
  OR p_requesting_unit_id IS NULL OR p_priority IS NULL OR p_priority NOT IN ('critical','high','normal','low')
  OR p_quantity IS NULL OR p_quantity<=0 OR p_required_tick IS NULL OR p_required_tick<p_expected_tick
  OR p_required_location_ref IS NULL OR p_justification IS NULL
  OR length(btrim(p_justification)) NOT BETWEEN 10 AND 2000 THEN
  RAISE EXCEPTION 'BP09 stock request requires requester, unit, item, quantity, priority, need-by and justification';
 END IF;
 SELECT * INTO STRICT item FROM sw_police.resource_stock_item WHERE stock_item_id=p_stock_item_id;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership um
  JOIN sw_police.personnel_service_current ps ON ps.personnel_id=um.personnel_id
  WHERE um.personnel_id=p_requester_personnel_id AND um.unit_id=p_requesting_unit_id
   AND um.membership_type IN ('primary','attachment')
   AND um.effective_from_tick<=p_expected_tick
   AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=p_expected_tick)
   AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=p_expected_tick)
   AND ps.service_state IN ('active','probationary')
 ) THEN
  RAISE EXCEPTION 'BP09 stock requester must be a current serving member of the requesting unit';
 END IF;
 attrs:=jsonb_build_object('operation','stock_request','request_id',p_request_id,
  'request_line_id',p_request_line_id,'stock_item_id',p_stock_item_id,
  'requester_personnel_id',p_requester_personnel_id,'requesting_unit_id',p_requesting_unit_id,
  'task_ref',p_task_ref,'incident_ref',p_incident_ref,'priority',p_priority,
  'quantity',p_quantity,'required_tick',p_required_tick,'required_location_ref',p_required_location_ref,
  'justification',p_justification,'decision_id',p_decision_id);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_id'=p_request_id AND e.attributes->>'request_line_id'=p_request_line_id
   AND e.attributes->>'stock_item_id'=p_stock_item_id
   AND e.attributes->>'requester_personnel_id'=p_requester_personnel_id::text
   AND e.attributes->>'requesting_unit_id'=p_requesting_unit_id
   AND e.attributes->>'task_ref' IS NOT DISTINCT FROM p_task_ref
   AND e.attributes->>'incident_ref' IS NOT DISTINCT FROM p_incident_ref
   AND e.attributes->>'priority'=p_priority AND (e.attributes->>'quantity')::numeric=p_quantity
   AND e.attributes->>'required_tick'=p_required_tick::text
   AND e.attributes->>'required_location_ref'=p_required_location_ref
   AND e.attributes->>'justification'=p_justification
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock request idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_REQUEST_RECORDED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_stock_request(
  request_id,requester_personnel_id,requesting_unit_id,task_ref,incident_ref,priority,
  required_tick,required_location_ref,justification,request_state,decision_id,created_tick,
  actor_ref,source_ref,source_event_id
 ) VALUES(p_request_id,p_requester_personnel_id,p_requesting_unit_id,p_task_ref,p_incident_ref,
  p_priority,p_required_tick,p_required_location_ref,p_justification,'open',p_decision_id,
  p_expected_tick,actor,p_source_ref,event_id);
 INSERT INTO sw_police.resource_stock_request_line(
  request_line_id,request_id,stock_item_id,quantity_requested,line_state,source_ref
 ) VALUES(p_request_line_id,p_request_id,p_stock_item_id,p_quantity,'open',p_source_ref||':LINE');
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_request_id,p_request_line_id,'submitted',p_quantity,p_justification,p_expected_tick,actor,
  p_decision_id,p_source_ref||':REQUEST',event_id);
 RETURN event_id;
END
$record_stock_request$;

CREATE FUNCTION sw_police.bp09_approve_stock_request(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_line_id text,p_approved_quantity numeric,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $approve_stock_request$
DECLARE actor text; line sw_police.resource_stock_request_line%ROWTYPE;
 req sw_police.resource_stock_request%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_request_line',p_request_line_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_line_id'=p_request_line_id
   AND e.attributes->>'approved_quantity'=p_approved_quantity::text
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock request approval idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT line FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT req FROM sw_police.resource_stock_request WHERE request_id=line.request_id FOR UPDATE;
 IF req.request_state<>'open' OR p_approved_quantity IS NULL OR p_approved_quantity<=0
  OR p_approved_quantity>line.quantity_requested OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock request approval requires open request and a positive approved quantity within requested quantity';
 END IF;
 attrs:=jsonb_build_object('operation','stock_request_approve','request_id',req.request_id,
  'request_line_id',p_request_line_id,'approved_quantity',p_approved_quantity,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_REQUEST_APPROVED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_request_line SET quantity_approved=p_approved_quantity,line_state='approved'
  WHERE request_line_id=p_request_line_id;
 UPDATE sw_police.resource_stock_request SET request_state='approved' WHERE request_id=req.request_id;
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(req.request_id,p_request_line_id,'approved',p_approved_quantity,p_reason,p_expected_tick,
  actor,p_decision_id,p_source_ref,event_id);
 RETURN event_id;
END
$approve_stock_request$;

CREATE FUNCTION sw_police.bp09_reserve_stock_request_line(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_line_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $reserve_stock_request$
DECLARE actor text; line sw_police.resource_stock_request_line%ROWTYPE; req sw_police.resource_stock_request%ROWTYPE;
 lot record; need numeric(14,3); free_qty numeric(14,3); take_qty numeric(14,3);
 reserved_total numeric(14,3):=0; event_id bigint; attrs jsonb; commitment_id text;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_request_line',p_request_line_id,p_expected_tick);
 IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock reservation requires a reason';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_line_id'=p_request_line_id AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock reservation idempotency conflict'; END IF;
  SELECT quantity_reserved INTO reserved_total FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id;
  RETURN reserved_total;
 END IF;
 SELECT * INTO STRICT line FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT req FROM sw_police.resource_stock_request WHERE request_id=line.request_id FOR UPDATE;
 IF req.request_state NOT IN ('approved','queued','partially_reserved','partially_issued')
  OR line.quantity_approved<=line.quantity_reserved THEN
  RAISE EXCEPTION 'BP09 stock request is not approved or has no remaining quantity to reserve';
 END IF;
 need:=line.quantity_approved-line.quantity_reserved;
 attrs:=jsonb_build_object('operation','stock_request_reserve','request_id',req.request_id,
  'request_line_id',p_request_line_id,'quantity_needed',need,'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_REQUEST_RESERVED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 FOR lot IN
  SELECT l.* FROM sw_police.resource_stock_lot l
  WHERE l.stock_item_id=line.stock_item_id AND l.location_ref=req.required_location_ref AND l.lot_state='available'
   AND (l.expiry_tick IS NULL OR l.expiry_tick>p_expected_tick)
  ORDER BY l.expiry_tick ASC NULLS LAST,l.stock_lot_id
  FOR UPDATE
 LOOP
  EXIT WHEN need<=0;
  SELECT greatest(0,lot.quantity_on_hand-COALESCE(sum(c.quantity_reserved-c.quantity_issued)
    FILTER(WHERE c.commitment_state IN ('reserved','partially_issued')),0))
    INTO free_qty FROM sw_police.resource_stock_request_commitment c
    WHERE c.stock_lot_id=lot.stock_lot_id;
  take_qty:=least(need,free_qty);
  IF take_qty>0 THEN
   commitment_id:='SWPS-STOCK-COMMIT-'||md5(p_request_line_id||':'||lot.stock_lot_id||':'||p_idempotency_key);
   INSERT INTO sw_police.resource_stock_request_commitment(
    commitment_id,request_line_id,stock_lot_id,quantity_reserved,quantity_issued,
    commitment_state,reserved_tick,reserved_by_ref,decision_id,source_ref,source_event_id
   ) VALUES(commitment_id,p_request_line_id,lot.stock_lot_id,take_qty,0,'reserved',
    p_expected_tick,actor,p_decision_id,p_source_ref||':'||lot.stock_lot_id,event_id);
   need:=need-take_qty; reserved_total:=reserved_total+take_qty;
  END IF;
 END LOOP;
 reserved_total:=line.quantity_reserved+reserved_total;
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_request_line SET quantity_reserved=reserved_total,
  line_state=CASE WHEN reserved_total>=line.quantity_approved THEN 'reserved'
    WHEN reserved_total>0 THEN 'partially_reserved' ELSE 'queued' END
  WHERE request_line_id=p_request_line_id;
 UPDATE sw_police.resource_stock_request SET request_state=CASE
   WHEN reserved_total>=line.quantity_approved THEN 'reserved'
   WHEN reserved_total>0 THEN 'partially_reserved' ELSE 'queued' END
  WHERE request_id=req.request_id;
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(req.request_id,p_request_line_id,CASE WHEN reserved_total>line.quantity_reserved THEN 'reserved' ELSE 'queued' END,
  reserved_total-line.quantity_reserved,p_reason,p_expected_tick,actor,p_decision_id,p_source_ref,event_id);
 RETURN reserved_total;
END
$reserve_stock_request$;

CREATE FUNCTION sw_police.bp09_issue_stock_request_line(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_line_id text,p_quantity numeric,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS numeric
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $issue_stock_request$
DECLARE actor text; line sw_police.resource_stock_request_line%ROWTYPE; req sw_police.resource_stock_request%ROWTYPE;
 commitment sw_police.resource_stock_request_commitment%ROWTYPE; lot sw_police.resource_stock_lot%ROWTYPE;
 event_id bigint; attrs jsonb; take_qty numeric(14,3); balance numeric(14,3); next_issued numeric(14,3);
 prior_event sw_core.simulation_event%ROWTYPE;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_request_line',p_request_line_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_line_id'=p_request_line_id AND (e.attributes->>'quantity')::numeric=p_quantity
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN
   SELECT * INTO prior_event FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
   RAISE EXCEPTION 'BP09 stock issue idempotency conflict: source_ref %, tick %, attributes %, expected request_line %, quantity %, actor %, decision %, reason %',
     prior_event.source_ref,prior_event.world_tick,prior_event.attributes,p_request_line_id,p_quantity,actor,p_decision_id,p_reason;
  END IF;
  SELECT quantity_issued INTO next_issued FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id;
  RETURN next_issued;
 END IF;
 SELECT * INTO STRICT line FROM sw_police.resource_stock_request_line WHERE request_line_id=p_request_line_id FOR UPDATE;
 SELECT * INTO STRICT req FROM sw_police.resource_stock_request WHERE request_id=line.request_id FOR UPDATE;
 IF p_quantity IS NULL OR p_quantity<=0 OR p_quantity>line.quantity_reserved-line.quantity_issued
  OR req.request_state NOT IN ('reserved','partially_reserved','partially_issued')
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock issue quantity exceeds reserved balance or request is not issuable';
 END IF;
 SELECT * INTO STRICT commitment FROM sw_police.resource_stock_request_commitment
  WHERE request_line_id=p_request_line_id AND commitment_state IN ('reserved','partially_issued')
   AND quantity_reserved>quantity_issued
  ORDER BY reserved_tick,commitment_id LIMIT 1 FOR UPDATE;
 take_qty:=least(p_quantity,commitment.quantity_reserved-commitment.quantity_issued);
 IF take_qty<>p_quantity THEN
  RAISE EXCEPTION 'issue one reserved lot at a time; requested quantity exceeds the first available commitment';
 END IF;
 SELECT * INTO STRICT lot FROM sw_police.resource_stock_lot WHERE stock_lot_id=commitment.stock_lot_id FOR UPDATE;
 IF lot.location_ref<>req.required_location_ref OR lot.lot_state<>'available'
  OR (lot.expiry_tick IS NOT NULL AND lot.expiry_tick<=p_expected_tick)
  OR lot.quantity_on_hand<take_qty THEN
  RAISE EXCEPTION 'reserved stock lot is no longer available or has insufficient on-hand quantity';
 END IF;
 attrs:=jsonb_build_object('operation','stock_request_issue','request_id',req.request_id,
  'request_line_id',p_request_line_id,'stock_lot_id',lot.stock_lot_id,'quantity',take_qty,
  'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_REQUEST_ISSUED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 balance:=lot.quantity_on_hand-take_qty;
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_lot SET quantity_on_hand=balance,
  lot_state=CASE WHEN balance=0 THEN 'depleted' ELSE lot_state END
  WHERE stock_lot_id=lot.stock_lot_id;
 UPDATE sw_police.resource_stock_request_commitment SET quantity_issued=quantity_issued+take_qty,
  commitment_state=CASE WHEN quantity_issued+take_qty=quantity_reserved THEN 'issued' ELSE 'partially_issued' END
  WHERE commitment_id=commitment.commitment_id;
 next_issued:=line.quantity_issued+take_qty;
 UPDATE sw_police.resource_stock_request_line SET quantity_issued=next_issued,
  line_state=CASE WHEN next_issued=line.quantity_approved THEN 'fulfilled'
    WHEN next_issued>0 THEN 'partially_issued' ELSE line_state END
  WHERE request_line_id=p_request_line_id;
 UPDATE sw_police.resource_stock_request SET request_state=CASE
   WHEN next_issued=line.quantity_approved THEN 'fulfilled'
   WHEN next_issued>0 THEN 'partially_issued' ELSE request_state END
  WHERE request_id=req.request_id;
 INSERT INTO sw_police.resource_stock_event(
  stock_lot_id,stock_item_id,movement_kind,quantity_delta,balance_after,effective_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(lot.stock_lot_id,lot.stock_item_id,'issued',-take_qty,balance,p_expected_tick,
  actor,p_decision_id,p_reason,p_source_ref,event_id);
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(req.request_id,p_request_line_id,'issued',take_qty,p_reason,p_expected_tick,
  actor,p_decision_id,p_source_ref||':REQUEST',event_id);
 RETURN next_issued;
END
$issue_stock_request$;

CREATE FUNCTION sw_police.bp09_decide_stock_request(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_request_id text,p_outcome text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $decide_stock_request$
DECLARE actor text; req sw_police.resource_stock_request%ROWTYPE;
 line sw_police.resource_stock_request_line%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_stock_request',p_request_id,p_expected_tick);
 IF p_outcome IS NULL OR p_outcome NOT IN ('denied','cancelled') OR p_reason IS NULL
  OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
  RAISE EXCEPTION 'BP09 stock request decision requires denied/cancelled outcome and reason';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'request_id'=p_request_id AND e.attributes->>'outcome'=p_outcome
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock request decision idempotency conflict'; END IF;
  RETURN p_outcome;
 END IF;
 SELECT * INTO STRICT req FROM sw_police.resource_stock_request WHERE request_id=p_request_id FOR UPDATE;
 SELECT * INTO STRICT line FROM sw_police.resource_stock_request_line WHERE request_id=p_request_id FOR UPDATE;
 IF req.request_state IN ('fulfilled','denied','cancelled') THEN
  RAISE EXCEPTION 'BP09 terminal stock request cannot change outcome';
 END IF;
 IF p_outcome='denied' AND line.quantity_issued>0 THEN
  RAISE EXCEPTION 'partly issued stock request cannot be denied; cancel its outstanding balance';
 END IF;
 attrs:=jsonb_build_object('operation','stock_request_decide','request_id',p_request_id,
  'outcome',p_outcome,'decision_id',p_decision_id,'reason',p_reason);
 event_id:=sw_police.bp09_emit_event('POLICE_STOCK_REQUEST_STATUS_CHANGED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_stock_request_commitment SET commitment_state='released'
  WHERE request_line_id=line.request_line_id AND commitment_state IN ('reserved','partially_issued');
 UPDATE sw_police.resource_stock_request_line SET quantity_reserved=quantity_issued,
  line_state=p_outcome WHERE request_line_id=line.request_line_id;
 UPDATE sw_police.resource_stock_request SET request_state=p_outcome WHERE request_id=p_request_id;
 INSERT INTO sw_police.resource_stock_request_event(
  request_id,request_line_id,event_kind,quantity,detail,effective_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_request_id,line.request_line_id,p_outcome,
  greatest(0,line.quantity_requested-line.quantity_issued),p_reason,p_expected_tick,actor,p_decision_id,p_source_ref,event_id);
 RETURN p_outcome;
END
$decide_stock_request$;

CREATE VIEW sw_police.resource_stock_request_status AS
SELECT r.request_id,r.requesting_unit_id,r.requester_personnel_id,r.priority,r.required_tick,
 r.request_state,l.request_line_id,l.stock_item_id,l.quantity_requested,l.quantity_approved,
 l.quantity_reserved,l.quantity_issued,l.line_state,
 greatest(0,l.quantity_reserved-l.quantity_issued) AS unissued_reserved_quantity
FROM sw_police.resource_stock_request r
JOIN sw_police.resource_stock_request_line l USING(request_id);

ALTER TABLE sw_police.resource_stock_request OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stock_request_line OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stock_request_commitment OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_stock_request_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_stock_request_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_stock_request_line_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_stock_request_commitment_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_stock_request,sw_police.resource_stock_request_line,
 sw_police.resource_stock_request_commitment,sw_police.resource_stock_request_event,
 sw_police.resource_stock_request_status FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_stock_request,sw_police.resource_stock_request_line,
 sw_police.resource_stock_request_commitment,sw_police.resource_stock_request_event,
 sw_police.resource_stock_request_status TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_stock_request_change(),
 sw_police.guard_resource_stock_request_line_change(),
 sw_police.guard_resource_stock_request_commitment_change(),
 sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text),
 sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text),
 sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text),
 sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text),
 sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text),
 sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text),
 sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text),
 sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text),
 sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text)
 TO sw_game_command;

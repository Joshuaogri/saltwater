-- BP09 recall, quarantine and controlled stock-lot release.
-- Closing a recall does not automatically release stock; each recalled lot requires a separate approved release.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_stock_lot') IS NULL THEN
    RAISE EXCEPTION 'BP09 recall controls require the authorized stock and resource foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_recall (
  recall_id text PRIMARY KEY,
  target_type text NOT NULL CHECK(target_type IN ('asset','model','stock_item')),
  target_ref text NOT NULL,
  severity text NOT NULL CHECK(severity IN ('advisory','major','safety_critical')),
  recall_state text NOT NULL CHECK(recall_state IN ('active','closed')),
  opened_tick bigint NOT NULL CHECK(opened_tick>=0),
  opened_by_ref text NOT NULL,
  opening_decision_id text NOT NULL,
  opening_reason text NOT NULL,
  opening_source_ref text NOT NULL UNIQUE,
  opening_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  closed_tick bigint,
  closed_by_ref text,
  closing_decision_id text,
  closing_reason text,
  closing_source_ref text,
  closing_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK(
    (recall_state='active' AND closed_tick IS NULL AND closed_by_ref IS NULL
      AND closing_decision_id IS NULL AND closing_reason IS NULL
      AND closing_source_ref IS NULL AND closing_event_id IS NULL)
    OR
    (recall_state='closed' AND closed_tick IS NOT NULL AND closed_by_ref IS NOT NULL
      AND closing_decision_id IS NOT NULL AND closing_reason IS NOT NULL
      AND closing_source_ref IS NOT NULL AND closing_event_id IS NOT NULL
      AND closed_tick>=opened_tick)
  )
);
CREATE UNIQUE INDEX resource_recall_one_active_target
  ON sw_police.resource_recall(target_type,target_ref) WHERE recall_state='active';

CREATE TABLE sw_police.resource_recall_event (
  recall_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  recall_id text NOT NULL REFERENCES sw_police.resource_recall(recall_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('opened','closed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_recall_event_history_idx
  ON sw_police.resource_recall_event(recall_id,recall_event_id);

CREATE TABLE sw_police.resource_stock_lot_event (
  lot_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_lot_id text NOT NULL REFERENCES sw_police.resource_stock_lot(stock_lot_id) ON DELETE RESTRICT,
  stock_item_id text NOT NULL REFERENCES sw_police.resource_stock_item(stock_item_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('held','released','recalled')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_stock_lot_event_history_idx
  ON sw_police.resource_stock_lot_event(stock_lot_id,lot_event_id);

CREATE FUNCTION sw_police.guard_resource_recall_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 recall changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 recall records cannot be deleted'; END IF;
  IF (OLD.recall_id,OLD.target_type,OLD.target_ref,OLD.severity,OLD.opened_tick,
      OLD.opened_by_ref,OLD.opening_decision_id,OLD.opening_reason,
      OLD.opening_source_ref,OLD.opening_event_id)
     IS DISTINCT FROM
     (NEW.recall_id,NEW.target_type,NEW.target_ref,NEW.severity,NEW.opened_tick,
      NEW.opened_by_ref,NEW.opening_decision_id,NEW.opening_reason,
      NEW.opening_source_ref,NEW.opening_event_id)
     OR OLD.recall_state<>'active' OR NEW.recall_state<>'closed' THEN
    RAISE EXCEPTION 'BP09 recall origin is immutable and may close only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_recall_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_recall
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_recall_change();
CREATE TRIGGER resource_recall_no_truncate
BEFORE TRUNCATE ON sw_police.resource_recall
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_recall_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_recall_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_recall_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_recall_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_lot_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_stock_lot_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_stock_lot_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_stock_lot_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_RECALL_OPENED','Safety or quality recall opened for assets, models or stock'),
 ('RESOURCE_RECALL_CLOSED','Recall investigation closed; affected stock remains quarantined'),
 ('RESOURCE_STOCK_LOT_STATE_CHANGED','Stock lot held or manually released after control review')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_open_recall(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_recall_id text,p_target_type text,p_target_ref text,p_severity text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_open_recall$
DECLARE actor text; event_id bigint; attrs jsonb; lot record;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_recall',p_recall_id,p_expected_tick);
  IF p_target_type IS NULL OR p_target_type NOT IN ('asset','model','stock_item')
     OR p_target_ref IS NULL OR length(btrim(p_target_ref)) NOT BETWEEN 1 AND 200
     OR p_severity IS NULL OR p_severity NOT IN ('advisory','major','safety_critical')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
     OR p_recall_id IS NULL OR length(btrim(p_recall_id)) NOT BETWEEN 1 AND 160 THEN
    RAISE EXCEPTION 'BP09 recall requires a target, severity, identifier and reason';
  END IF;
  attrs:=jsonb_build_object('operation','recall_open','recall_id',p_recall_id,
    'target_type',p_target_type,'target_ref',p_target_ref,'severity',p_severity,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'recall_id'=p_recall_id
        AND e.attributes->>'target_type'=p_target_type AND e.attributes->>'target_ref'=p_target_ref
        AND e.attributes->>'severity'=p_severity AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 recall opening idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF (p_target_type='asset' AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset WHERE asset_id=p_target_ref))
     OR (p_target_type='model' AND NOT EXISTS(SELECT 1 FROM sw_police.resource_model WHERE resource_model_id=p_target_ref))
     OR (p_target_type='stock_item' AND NOT EXISTS(SELECT 1 FROM sw_police.resource_stock_item WHERE stock_item_id=p_target_ref)) THEN
    RAISE EXCEPTION 'BP09 recall target does not exist in its authoritative resource domain';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_RECALL_OPENED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_recall(
    recall_id,target_type,target_ref,severity,recall_state,opened_tick,opened_by_ref,
    opening_decision_id,opening_reason,opening_source_ref,opening_event_id
  ) VALUES(p_recall_id,p_target_type,p_target_ref,p_severity,'active',p_expected_tick,
    actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_recall_event(
    recall_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_recall_id,'opened',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  IF p_target_type='stock_item' THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    FOR lot IN SELECT stock_lot_id,stock_item_id FROM sw_police.resource_stock_lot
      WHERE stock_item_id=p_target_ref AND lot_state IN ('available','held') FOR UPDATE
    LOOP
      UPDATE sw_police.resource_stock_lot SET lot_state='recalled'
        WHERE stock_lot_id=lot.stock_lot_id;
      INSERT INTO sw_police.resource_stock_lot_event(
        stock_lot_id,stock_item_id,event_kind,effective_tick,actor_ref,decision_id,
        reason,source_ref,source_event_id
      ) VALUES(lot.stock_lot_id,lot.stock_item_id,'recalled',p_expected_tick,actor,p_decision_id,
        p_reason,p_source_ref||':'||lot.stock_lot_id,event_id);
    END LOOP;
  END IF;
  RETURN event_id;
END
$bp09_open_recall$;

CREATE FUNCTION sw_police.bp09_close_recall(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_recall_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_close_recall$
DECLARE actor text; recall sw_police.resource_recall%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_recall',p_recall_id,p_expected_tick);
  SELECT * INTO STRICT recall FROM sw_police.resource_recall WHERE recall_id=p_recall_id FOR UPDATE;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 recall closure requires a reason';
  END IF;
  attrs:=jsonb_build_object('operation','recall_close','recall_id',p_recall_id,
    'target_type',recall.target_type,'target_ref',recall.target_ref,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'recall_id'=p_recall_id
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 recall closure idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF recall.recall_state<>'active' THEN RAISE EXCEPTION 'only an active recall can be closed'; END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_RECALL_CLOSED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_recall SET recall_state='closed',closed_tick=p_expected_tick,
    closed_by_ref=actor,closing_decision_id=p_decision_id,closing_reason=p_reason,
    closing_source_ref=p_source_ref,closing_event_id=event_id WHERE recall_id=p_recall_id;
  INSERT INTO sw_police.resource_recall_event(
    recall_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_recall_id,'closed',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_close_recall$;

CREATE FUNCTION sw_police.bp09_set_stock_lot_state(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_stock_lot_id text,p_new_state text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_stock_lot_state$
DECLARE actor text; lot sw_police.resource_stock_lot%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_stock_lot',p_stock_lot_id,p_expected_tick);
  IF p_new_state IS NULL OR p_new_state NOT IN ('held','available')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 stock lot state must be held or manually released with a reason';
  END IF;
  SELECT * INTO STRICT lot FROM sw_police.resource_stock_lot WHERE stock_lot_id=p_stock_lot_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','stock_lot_state','stock_lot_id',p_stock_lot_id,
    'new_state',p_new_state,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'stock_lot_id'=p_stock_lot_id
        AND e.attributes->>'new_state'=p_new_state AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 stock lot state idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF p_new_state='held' THEN
    IF lot.lot_state<>'available' THEN RAISE EXCEPTION 'only available stock lots can be held'; END IF;
  ELSE
    IF lot.lot_state NOT IN ('held','recalled') THEN RAISE EXCEPTION 'only held or recalled lots can be manually released'; END IF;
    IF lot.expiry_tick IS NOT NULL AND lot.expiry_tick<=p_expected_tick THEN
      RAISE EXCEPTION 'expired stock lots cannot be released';
    END IF;
    IF EXISTS(SELECT 1 FROM sw_police.resource_recall
      WHERE target_type='stock_item' AND target_ref=lot.stock_item_id AND recall_state='active') THEN
      RAISE EXCEPTION 'stock lots cannot be released while an active recall applies';
    END IF;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_STOCK_LOT_STATE_CHANGED',p_expected_tick,actor,
    p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_stock_lot SET lot_state=p_new_state WHERE stock_lot_id=p_stock_lot_id;
  INSERT INTO sw_police.resource_stock_lot_event(
    stock_lot_id,stock_item_id,event_kind,effective_tick,actor_ref,decision_id,
    reason,source_ref,source_event_id
  ) VALUES(p_stock_lot_id,lot.stock_item_id,
    CASE WHEN p_new_state='held' THEN 'held' ELSE 'released' END,
    p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_stock_lot_state$;

CREATE VIEW sw_police.resource_asset_recall_status AS
SELECT a.asset_id,r.recall_id,r.target_type,r.target_ref,r.severity,r.opening_reason,r.opened_tick
FROM sw_police.resource_asset a
JOIN sw_police.resource_recall r ON r.recall_state='active'
  AND ((r.target_type='asset' AND r.target_ref=a.asset_id)
    OR (r.target_type='model' AND r.target_ref=a.resource_model_id));

CREATE OR REPLACE VIEW sw_police.unit_resource_inventory AS
SELECT req.unit_id,req.resource_model_id,model.model_name,req.minimum_quantity,
  count(asset.asset_id) FILTER (WHERE allocation.status='active' AND allocation.effective_to_tick IS NULL AND asset.lifecycle_state='allocated')::integer AS allocated_quantity,
  count(asset.asset_id) FILTER (WHERE allocation.status='active' AND allocation.effective_to_tick IS NULL
    AND asset.lifecycle_state='allocated' AND asset.serviceability_state='serviceable'
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_recall_status recall WHERE recall.asset_id=asset.asset_id))::integer AS serviceable_quantity
FROM sw_police.unit_resource_requirement req
JOIN sw_police.resource_model model ON model.resource_model_id=req.resource_model_id
LEFT JOIN sw_police.resource_allocation allocation ON allocation.unit_id=req.unit_id AND allocation.status='active' AND allocation.effective_to_tick IS NULL
LEFT JOIN sw_police.resource_asset asset ON asset.asset_id=allocation.asset_id AND asset.resource_model_id=req.resource_model_id
GROUP BY req.unit_id,req.resource_model_id,model.model_name,req.minimum_quantity;

CREATE OR REPLACE VIEW sw_police.resource_vehicle_readiness AS
SELECT v.asset_id,v.fleet_number,v.registration_mark,v.vehicle_type,v.make_model,
  v.assigned_unit_id,v.energy_kind,v.current_energy,v.minimum_dispatch_energy,
  v.odometer_value,v.odometer_unit,v.roadworthiness_state,
  a.lifecycle_state,a.serviceability_state,
  c.calibration_current,
  (a.lifecycle_state='allocated' AND a.serviceability_state='serviceable'
    AND v.roadworthiness_state='roadworthy'
    AND v.current_energy>=v.minimum_dispatch_energy
    AND EXISTS(SELECT 1 FROM sw_police.resource_allocation al WHERE al.asset_id=v.asset_id
      AND al.unit_id=v.assigned_unit_id AND al.status='active' AND al.effective_to_tick IS NULL
      AND al.allocation_type='unit_pool')
    AND v.roadworthiness_due_tick>s.world_tick
    AND v.insurance_expiry_tick>s.world_tick
    AND v.permit_expiry_tick>s.world_tick
    AND c.calibration_current
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_recall_status rr WHERE rr.asset_id=v.asset_id)
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_defect_status ds
      JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
      WHERE d.asset_id=v.asset_id AND ds.defect_state IN ('open','work_ordered'))
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_asset_custody cu
      WHERE cu.asset_id=v.asset_id AND cu.returned_tick IS NULL)
    AND NOT EXISTS(SELECT 1 FROM sw_police.resource_work_order wo
      WHERE wo.asset_id=v.asset_id AND wo.work_state IN ('open','in_progress','completed_pending_acceptance'))
  ) AS vehicle_resource_ready
FROM sw_police.resource_vehicle_profile v
CROSS JOIN sw_runtime.state s
JOIN sw_police.resource_asset a ON a.asset_id=v.asset_id
JOIN sw_police.resource_asset_calibration_status c ON c.asset_id=v.asset_id
WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_recall,sw_police.resource_recall_event,
  sw_police.resource_stock_lot_event,sw_police.resource_asset_recall_status
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_recall,sw_police.resource_recall_event,
  sw_police.resource_stock_lot_event,sw_police.resource_asset_recall_status
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_recall_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_open_recall(uuid,uuid,text,bigint,text,text,text,text,text,text,text),
  sw_police.bp09_close_recall(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_set_stock_lot_state(uuid,uuid,text,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_open_recall(uuid,uuid,text,bigint,text,text,text,text,text,text,text),
  sw_police.bp09_close_recall(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_set_stock_lot_state(uuid,uuid,text,bigint,text,text,text,text,text)
  TO sw_game_command;

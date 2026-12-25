-- BP09 controlled repair work orders and separately accepted return-to-service.
-- Work completion alone never restores serviceability; a passed post-repair inspection and approval are required.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
     OR to_regclass('sw_police.resource_asset_inspection') IS NULL
     OR to_regclass('sw_police.resource_asset_defect') IS NULL THEN
    RAISE EXCEPTION 'BP09 work orders require authorized writers, inspections and defects';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_defect_status (
  defect_id text PRIMARY KEY REFERENCES sw_police.resource_asset_defect(defect_id) ON DELETE RESTRICT,
  defect_state text NOT NULL CHECK(defect_state IN ('open','work_ordered','resolved','closed')),
  updated_tick bigint NOT NULL CHECK(updated_tick>=0),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  source_ref text NOT NULL UNIQUE
);
CREATE FUNCTION sw_police.initialize_resource_defect_status()
RETURNS trigger LANGUAGE plpgsql
AS $init$
BEGIN
  INSERT INTO sw_police.resource_asset_defect_status(defect_id,defect_state,updated_tick,source_event_id,source_ref)
  VALUES(NEW.defect_id,'open',NEW.reported_tick,NEW.source_event_id,NEW.source_ref);
  RETURN NEW;
END
$init$;
CREATE TRIGGER resource_asset_defect_status_initialize
AFTER INSERT ON sw_police.resource_asset_defect
FOR EACH ROW EXECUTE FUNCTION sw_police.initialize_resource_defect_status();

CREATE FUNCTION sw_police.guard_resource_defect_status()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 defect status changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 defect status cannot be deleted'; END IF;
  IF OLD.defect_id<>NEW.defect_id
     OR NOT ((OLD.defect_state='open' AND NEW.defect_state='work_ordered')
          OR (OLD.defect_state='work_ordered' AND NEW.defect_state='resolved')
          OR (OLD.defect_state='resolved' AND NEW.defect_state='closed')) THEN
    RAISE EXCEPTION 'invalid BP09 defect status transition';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_defect_status_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_defect_status
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_defect_status();
CREATE TRIGGER resource_asset_defect_status_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_defect_status
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE TABLE sw_police.resource_work_order (
  work_order_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  defect_id text REFERENCES sw_police.resource_asset_defect(defect_id) ON DELETE RESTRICT,
  work_type text NOT NULL CHECK(work_type IN
    ('repair','preventive_maintenance','calibration','safety_check','diagnostic')),
  priority text NOT NULL CHECK(priority IN ('routine','urgent','critical')),
  work_state text NOT NULL CHECK(work_state IN
    ('open','in_progress','completed_pending_acceptance','accepted','cancelled')),
  opened_tick bigint NOT NULL CHECK(opened_tick>=0),
  opened_by_ref text NOT NULL,
  opening_decision_id text NOT NULL,
  opening_reason text NOT NULL,
  opening_source_ref text NOT NULL UNIQUE,
  started_tick bigint,
  completed_tick bigint,
  completed_by_ref text,
  completion_decision_id text,
  work_performed text,
  result_source_ref text,
  accepted_tick bigint,
  accepted_by_ref text,
  acceptance_decision_id text,
  acceptance_inspection_id text REFERENCES sw_police.resource_asset_inspection(inspection_id) ON DELETE RESTRICT,
  accepted_source_ref text,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(started_tick IS NULL OR started_tick>=opened_tick),
  CHECK(completed_tick IS NULL OR (started_tick IS NOT NULL AND completed_tick>=started_tick)),
  CHECK(accepted_tick IS NULL OR (completed_tick IS NOT NULL AND accepted_tick>=completed_tick)),
  CHECK(
    (work_state NOT IN ('completed_pending_acceptance','accepted')
      OR (completed_tick IS NOT NULL AND completed_by_ref IS NOT NULL
        AND completion_decision_id IS NOT NULL AND work_performed IS NOT NULL
        AND result_source_ref IS NOT NULL))
    AND
    (work_state<>'accepted'
      OR (accepted_tick IS NOT NULL AND accepted_by_ref IS NOT NULL
        AND acceptance_decision_id IS NOT NULL AND acceptance_inspection_id IS NOT NULL
        AND accepted_source_ref IS NOT NULL))
  )
);
CREATE UNIQUE INDEX resource_work_order_one_active_per_asset
  ON sw_police.resource_work_order(asset_id)
  WHERE work_state IN ('open','in_progress','completed_pending_acceptance');

CREATE TABLE sw_police.resource_work_order_event (
  work_order_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  work_order_id text NOT NULL REFERENCES sw_police.resource_work_order(work_order_id) ON DELETE RESTRICT,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('opened','started','completed','accepted','cancelled')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_work_order_event_history_idx
  ON sw_police.resource_work_order_event(asset_id,work_order_event_id);

CREATE FUNCTION sw_police.guard_resource_work_order_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 work-order changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 work orders cannot be deleted'; END IF;
  IF (OLD.work_order_id,OLD.asset_id,OLD.defect_id,OLD.work_type,OLD.priority,OLD.opened_tick,
      OLD.opened_by_ref,OLD.opening_decision_id,OLD.opening_reason,OLD.opening_source_ref)
     IS DISTINCT FROM
     (NEW.work_order_id,NEW.asset_id,NEW.defect_id,NEW.work_type,NEW.priority,NEW.opened_tick,
      NEW.opened_by_ref,NEW.opening_decision_id,NEW.opening_reason,NEW.opening_source_ref) THEN
    RAISE EXCEPTION 'BP09 work-order origin facts are immutable';
  END IF;
  IF NOT ((OLD.work_state='open' AND NEW.work_state IN ('in_progress','cancelled'))
       OR (OLD.work_state='in_progress' AND NEW.work_state IN ('completed_pending_acceptance','cancelled'))
       OR (OLD.work_state='completed_pending_acceptance' AND NEW.work_state='accepted')) THEN
    RAISE EXCEPTION 'invalid BP09 work-order state transition';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_work_order_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_work_order
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_work_order_change();
CREATE TRIGGER resource_work_order_no_truncate
BEFORE TRUNCATE ON sw_police.resource_work_order
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_work_order_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_work_order_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_work_order_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_work_order_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_WORK_ORDER_OPENED','Repair or maintenance work order opened'),
 ('RESOURCE_WORK_ORDER_STARTED','Repair or maintenance work commenced'),
 ('RESOURCE_WORK_ORDER_COMPLETED','Repair or maintenance work completed pending acceptance'),
 ('RESOURCE_WORK_ORDER_ACCEPTED','Repair accepted and asset returned to service')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_open_work_order(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_defect_id text,p_work_type text,p_priority text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_open_work_order$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; defect sw_police.resource_asset_defect%ROWTYPE;
  event_id bigint; work_order_id text; attrs jsonb;
BEGIN
  work_order_id:='SWPS-WO-'||md5(p_idempotency_key);
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_work_order',work_order_id,p_expected_tick);
  IF p_work_type IS NULL OR p_priority IS NULL
     OR p_work_type NOT IN ('repair','preventive_maintenance','calibration','safety_check','diagnostic')
     OR p_priority NOT IN ('routine','urgent','critical')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 work order requires a valid work type, priority and reason';
  END IF;
  attrs:=jsonb_build_object('operation','work_order_open','work_order_id',work_order_id,
    'asset_id',p_asset_id,'defect_id',p_defect_id,'work_type',p_work_type,'priority',p_priority,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'work_order_id'=work_order_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'defect_id' IS NOT DISTINCT FROM p_defect_id
        AND e.attributes->>'work_type'=p_work_type AND e.attributes->>'priority'=p_priority
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 work-order opening idempotency key conflicts'; END IF;
    RETURN work_order_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state IN ('lost','retired','written_off','disposed') THEN
    RAISE EXCEPTION 'lost, retired, written-off or disposed assets cannot receive work orders';
  END IF;
  IF asset.lifecycle_state<>'maintenance' AND asset.serviceability_state NOT IN ('unserviceable','restricted') THEN
    RAISE EXCEPTION 'work orders require an asset with a recorded maintenance or serviceability issue';
  END IF;
  IF p_defect_id IS NOT NULL THEN
    SELECT * INTO STRICT defect FROM sw_police.resource_asset_defect WHERE defect_id=p_defect_id;
    IF defect.asset_id<>p_asset_id OR NOT EXISTS(
      SELECT 1 FROM sw_police.resource_asset_defect_status s
      WHERE s.defect_id=p_defect_id AND s.defect_state='open'
    ) THEN
      RAISE EXCEPTION 'work order defect must be open and belong to the specified asset';
    END IF;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_WORK_ORDER_OPENED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_work_order(
    work_order_id,asset_id,defect_id,work_type,priority,work_state,opened_tick,
    opened_by_ref,opening_decision_id,opening_reason,opening_source_ref
  ) VALUES(work_order_id,p_asset_id,p_defect_id,p_work_type,p_priority,'open',p_expected_tick,
    actor,p_decision_id,p_reason,p_source_ref);
  INSERT INTO sw_police.resource_work_order_event(
    work_order_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(work_order_id,p_asset_id,'opened',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  IF p_defect_id IS NOT NULL THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_asset_defect_status
      SET defect_state='work_ordered',updated_tick=p_expected_tick,source_event_id=event_id,source_ref=p_source_ref
      WHERE defect_id=p_defect_id;
    INSERT INTO sw_police.resource_asset_defect_event(
      defect_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
    ) VALUES(p_defect_id,p_asset_id,'work_ordered',p_expected_tick,actor,p_decision_id,p_reason,
      p_source_ref||':DEFECT-WORK',event_id);
  END IF;
  RETURN work_order_id;
END
$bp09_open_work_order$;

CREATE FUNCTION sw_police.bp09_start_work_order(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_work_order_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_start_work_order$
DECLARE actor text; wo sw_police.resource_work_order%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_work_order',p_work_order_id,p_expected_tick);
  SELECT * INTO STRICT wo FROM sw_police.resource_work_order WHERE work_order_id=p_work_order_id FOR UPDATE;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 work-order start requires a reason';
  END IF;
  attrs:=jsonb_build_object('operation','work_order_start','work_order_id',p_work_order_id,
    'asset_id',wo.asset_id,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
      AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
      AND e.attributes->>'work_order_id'=p_work_order_id AND e.attributes->>'actor_ref'=actor
      AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 work-order start idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF wo.work_state<>'open' THEN RAISE EXCEPTION 'only an open work order can be started'; END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_WORK_ORDER_STARTED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_work_order SET work_state='in_progress',started_tick=p_expected_tick
    WHERE work_order_id=p_work_order_id;
  INSERT INTO sw_police.resource_work_order_event(
    work_order_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_work_order_id,wo.asset_id,'started',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_start_work_order$;

CREATE FUNCTION sw_police.bp09_complete_work_order(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_work_order_id text,p_work_performed text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_complete_work_order$
DECLARE actor text; wo sw_police.resource_work_order%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_work_order',p_work_order_id,p_expected_tick);
  SELECT * INTO STRICT wo FROM sw_police.resource_work_order WHERE work_order_id=p_work_order_id FOR UPDATE;
  IF p_work_performed IS NULL OR length(btrim(p_work_performed)) NOT BETWEEN 5 AND 4000
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 work completion requires work performed and reason';
  END IF;
  attrs:=jsonb_build_object('operation','work_order_complete','work_order_id',p_work_order_id,
    'asset_id',wo.asset_id,'work_performed',p_work_performed,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
      AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
      AND e.attributes->>'work_order_id'=p_work_order_id AND e.attributes->>'actor_ref'=actor
      AND e.attributes->>'work_performed'=p_work_performed
      AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 work-order completion idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF wo.work_state<>'in_progress' THEN RAISE EXCEPTION 'only an in-progress work order can be completed'; END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_WORK_ORDER_COMPLETED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_work_order SET work_state='completed_pending_acceptance',
    completed_tick=p_expected_tick,completed_by_ref=actor,completion_decision_id=p_decision_id,
    work_performed=p_work_performed,result_source_ref=p_source_ref WHERE work_order_id=p_work_order_id;
  INSERT INTO sw_police.resource_work_order_event(
    work_order_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_work_order_id,wo.asset_id,'completed',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_complete_work_order$;

CREATE FUNCTION sw_police.bp09_accept_work_order(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_work_order_id text,p_inspection_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_accept_work_order$
DECLARE actor text; wo sw_police.resource_work_order%ROWTYPE; asset sw_police.resource_asset%ROWTYPE;
  inspection sw_police.resource_asset_inspection%ROWTYPE; event_id bigint; next_lifecycle text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_work_order',p_work_order_id,p_expected_tick);
  SELECT * INTO STRICT wo FROM sw_police.resource_work_order WHERE work_order_id=p_work_order_id FOR UPDATE;
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 work-order acceptance requires a reason';
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=wo.asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','work_order_accept','work_order_id',p_work_order_id,
    'asset_id',wo.asset_id,'inspection_id',p_inspection_id,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
      AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
      AND e.attributes->>'work_order_id'=p_work_order_id AND e.attributes->>'inspection_id'=p_inspection_id
      AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
      AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 work-order acceptance idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF wo.work_state<>'completed_pending_acceptance' THEN
    RAISE EXCEPTION 'work order must be completed before separate acceptance';
  END IF;
  SELECT * INTO STRICT inspection FROM sw_police.resource_asset_inspection
    WHERE inspection_id=p_inspection_id AND asset_id=wo.asset_id;
  IF inspection.inspection_kind<>'post_repair' OR inspection.outcome<>'passed' THEN
    RAISE EXCEPTION 'return-to-service requires a passed post-repair inspection for the same asset';
  END IF;
  IF wo.defect_id IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM sw_police.resource_asset_defect_status
    WHERE defect_id=wo.defect_id AND defect_state='work_ordered'
  ) THEN
    RAISE EXCEPTION 'work-order defect is not in work_ordered state';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.resource_asset_defect_status s
    JOIN sw_police.resource_asset_defect d ON d.defect_id=s.defect_id
    WHERE d.asset_id=wo.asset_id AND s.defect_state IN ('open','work_ordered')
      AND (wo.defect_id IS NULL OR s.defect_id<>wo.defect_id)
  ) THEN
    RAISE EXCEPTION 'all other open or work-ordered defects must be resolved before return-to-service';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_WORK_ORDER_ACCEPTED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  IF wo.defect_id IS NOT NULL THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_asset_defect_status SET defect_state='resolved',
      updated_tick=p_expected_tick,source_event_id=event_id,source_ref=p_source_ref||':DEFECT-RESOLVED'
      WHERE defect_id=wo.defect_id;
    INSERT INTO sw_police.resource_asset_defect_event(
      defect_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
    ) VALUES(wo.defect_id,wo.asset_id,'resolved',p_expected_tick,actor,p_decision_id,p_reason,
      p_source_ref||':DEFECT-RESOLVED',event_id);
  END IF;
  next_lifecycle:=CASE WHEN EXISTS(
    SELECT 1 FROM sw_police.resource_allocation a
    WHERE a.asset_id=wo.asset_id AND a.status='active' AND a.effective_to_tick IS NULL
  ) THEN 'allocated' ELSE 'available' END;
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,serviceability_state='serviceable'
    WHERE asset_id=wo.asset_id;
  UPDATE sw_police.resource_work_order SET work_state='accepted',accepted_tick=p_expected_tick,
    accepted_by_ref=actor,acceptance_decision_id=p_decision_id,
    acceptance_inspection_id=p_inspection_id,accepted_source_ref=p_source_ref
    WHERE work_order_id=p_work_order_id;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(wo.asset_id,'maintenance_completed',asset.lifecycle_state,next_lifecycle,
    asset.serviceability_state,'serviceable',p_expected_tick,event_id,actor,p_reason,p_source_ref);
  INSERT INTO sw_police.resource_work_order_event(
    work_order_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_work_order_id,wo.asset_id,'accepted',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_accept_work_order$;

REVOKE ALL ON sw_police.resource_asset_defect_status,sw_police.resource_work_order,
  sw_police.resource_work_order_event FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_defect_status,sw_police.resource_work_order,
  sw_police.resource_work_order_event TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.initialize_resource_defect_status(),
  sw_police.guard_resource_defect_status(),sw_police.guard_resource_work_order_change()
  FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_open_work_order(uuid,uuid,text,bigint,text,text,text,text,text,text,text),
  sw_police.bp09_start_work_order(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_complete_work_order(uuid,uuid,text,bigint,text,text,text,text,text),
  sw_police.bp09_accept_work_order(uuid,uuid,text,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_open_work_order(uuid,uuid,text,bigint,text,text,text,text,text,text,text),
  sw_police.bp09_start_work_order(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_complete_work_order(uuid,uuid,text,bigint,text,text,text,text,text),
  sw_police.bp09_accept_work_order(uuid,uuid,text,bigint,text,text,text,text,text)
  TO sw_game_command;

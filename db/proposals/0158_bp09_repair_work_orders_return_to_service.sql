-- BP09 controlled repair work orders and return-to-service acceptance.
-- Proposal only: not a production migration and not applied to Neon.
-- Work completion alone never restores availability. A passed post-repair
-- inspection, defect clearance and separate BP30 acceptance are required.
BEGIN;

CREATE TABLE sw_police.resource_work_order (
  work_order_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  defect_id text REFERENCES sw_police.resource_asset_defect(defect_id),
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
  acceptance_inspection_id text REFERENCES sw_police.resource_asset_inspection(inspection_id),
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
  work_order_id text NOT NULL REFERENCES sw_police.resource_work_order(work_order_id),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  event_kind text NOT NULL CHECK(event_kind IN
    ('opened','started','completed','accepted','cancelled','defect_resolved')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_work_order_history_idx
  ON sw_police.resource_work_order_event(asset_id,work_order_event_id);

CREATE FUNCTION sw_police.guard_resource_work_order_event()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
  RAISE EXCEPTION 'resource work-order events are append-only';
END
$bp09$;
CREATE TRIGGER resource_work_order_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_work_order_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_work_order_event();

CREATE FUNCTION sw_police.guard_resource_work_order_update()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'resource work orders cannot be deleted';
  END IF;
  IF OLD.work_order_id<>NEW.work_order_id OR OLD.asset_id<>NEW.asset_id
     OR OLD.defect_id IS DISTINCT FROM NEW.defect_id
     OR OLD.work_type<>NEW.work_type OR OLD.priority<>NEW.priority
     OR OLD.opened_tick<>NEW.opened_tick OR OLD.opened_by_ref<>NEW.opened_by_ref
     OR OLD.opening_decision_id<>NEW.opening_decision_id
     OR OLD.opening_reason<>NEW.opening_reason
     OR OLD.opening_source_ref<>NEW.opening_source_ref THEN
    RAISE EXCEPTION 'resource work-order origin facts are immutable';
  END IF;
  IF NOT (
    (OLD.work_state='open' AND NEW.work_state IN ('in_progress','cancelled'))
    OR (OLD.work_state='in_progress' AND NEW.work_state IN ('completed_pending_acceptance','cancelled'))
    OR (OLD.work_state='completed_pending_acceptance' AND NEW.work_state='accepted')
  ) THEN
    RAISE EXCEPTION 'invalid resource work-order state transition';
  END IF;
  RETURN NEW;
END
$bp09$;
CREATE TRIGGER resource_work_order_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_work_order
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_work_order_update();

-- The earlier defect-report proposal permits open -> work_ordered, but
-- resolution must also permit work_ordered -> resolved and resolved -> closed.
CREATE OR REPLACE FUNCTION sw_police.guard_resource_defect_history()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'resource defects cannot be deleted';
  END IF;
  IF OLD.defect_id<>NEW.defect_id OR OLD.asset_id<>NEW.asset_id
     OR OLD.severity<>NEW.severity OR OLD.description<>NEW.description
     OR OLD.reported_tick<>NEW.reported_tick OR OLD.reported_by_ref<>NEW.reported_by_ref
     OR OLD.decision_id<>NEW.decision_id OR OLD.source_ref<>NEW.source_ref
     OR OLD.source_event_id<>NEW.source_event_id THEN
    RAISE EXCEPTION 'resource defect report facts are immutable';
  END IF;
  IF NOT (
    (OLD.defect_state='open' AND NEW.defect_state IN ('work_ordered','resolved','closed'))
    OR (OLD.defect_state='work_ordered' AND NEW.defect_state IN ('resolved','closed'))
    OR (OLD.defect_state='resolved' AND NEW.defect_state='closed')
  ) THEN
    RAISE EXCEPTION 'invalid resource defect state transition';
  END IF;
  RETURN NEW;
END
$bp09$;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_WORK_ORDER_OPENED','Repair or maintenance work order opened'),
 ('RESOURCE_WORK_ORDER_STARTED','Repair or maintenance work commenced'),
 ('RESOURCE_WORK_ORDER_COMPLETED','Repair or maintenance work completed pending acceptance'),
 ('RESOURCE_WORK_ORDER_ACCEPTED','Repair accepted and asset returned to service'),
 ('RESOURCE_DEFECT_RESOLVED','Recorded resource defect resolved after repair evidence')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.open_resource_work_order(
 p_asset_id text,p_defect_id text,p_work_type text,p_priority text,
 p_actor_ref text,p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_open_wo$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_wo_id text;
 v_prior sw_core.simulation_event%ROWTYPE; v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR p_work_type IS NULL OR p_work_type NOT IN ('repair','preventive_maintenance','calibration','safety_check','diagnostic')
 OR p_priority IS NULL OR p_priority NOT IN ('routine','urgent','critical')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 work order requires valid asset, work type, priority, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:WORK:OPEN:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_work_order_open','asset_id',p_asset_id,
  'defect_id',p_defect_id,'work_type',p_work_type,'priority',p_priority,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:WORK:OPEN:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref <> p_asset_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 work-order idempotency conflict';
  END IF;
  RETURN 'SWPS-WO-'||md5('BP09:WORK:OPEN:'||p_idempotency_key);
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
 IF v_asset.lifecycle_state IN ('lost','retired','disposed') THEN
  RAISE EXCEPTION 'lost, retired or disposed asset cannot enter maintenance';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody c
   WHERE c.asset_id=p_asset_id AND c.returned_tick IS NULL) THEN
  RAISE EXCEPTION 'asset must be returned from personnel custody before work order opening';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_work_order w
   WHERE w.asset_id=p_asset_id AND w.work_state IN ('open','in_progress','completed_pending_acceptance')) THEN
  RAISE EXCEPTION 'asset already has an active work order';
 END IF;
 IF p_defect_id IS NOT NULL AND NOT EXISTS(
   SELECT 1 FROM sw_police.resource_asset_defect d
   WHERE d.defect_id=p_defect_id AND d.asset_id=p_asset_id
     AND d.defect_state IN ('open','work_ordered')) THEN
  RAISE EXCEPTION 'linked defect must be open and belong to this asset';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
   'resource.work_order.open','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit opening this work order';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_WORK_ORDER_OPENED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  p_asset_id,p_source_ref,v_attributes,'BP09:WORK:OPEN:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 v_wo_id:='SWPS-WO-'||md5('BP09:WORK:OPEN:'||p_idempotency_key);
 INSERT INTO sw_police.resource_work_order(work_order_id,asset_id,defect_id,work_type,
  priority,work_state,opened_tick,opened_by_ref,opening_decision_id,opening_reason,
  opening_source_ref)
 VALUES(v_wo_id,p_asset_id,p_defect_id,p_work_type,p_priority,'open',v_tick,
  p_actor_ref,p_decision_id,p_reason,p_source_ref);
 IF p_defect_id IS NOT NULL THEN
  UPDATE sw_police.resource_asset_defect SET defect_state='work_ordered'
  WHERE defect_id=p_defect_id;
 END IF;
 UPDATE sw_police.resource_asset SET lifecycle_state='maintenance'
 WHERE asset_id=p_asset_id;
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(p_asset_id,'maintenance_started',v_asset.lifecycle_state,'maintenance',
  v_asset.serviceability_state,v_asset.serviceability_state,v_tick,v_event_id,
  p_actor_ref,p_reason,p_source_ref);
 INSERT INTO sw_police.resource_work_order_event(work_order_id,asset_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(v_wo_id,p_asset_id,'opened',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_wo_id;
END
$bp09_open_wo$;

CREATE FUNCTION sw_police.start_resource_work_order(
 p_work_order_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_start_wo$
DECLARE
 v_tick bigint; v_wo sw_police.resource_work_order%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_work_order_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 work-order start requires authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:WORK:START:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_work_order_start',
  'work_order_id',p_work_order_id,'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:WORK:START:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_work_order' OR v_prior.subject_ref <> p_work_order_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 work-order start idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
 WHERE work_order_id=p_work_order_id FOR UPDATE;
 IF v_wo.work_state<>'open' THEN RAISE EXCEPTION 'only open work orders can start'; END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.work_order.start','resource_work_order',p_work_order_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit work-order start';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_WORK_ORDER_STARTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_work_order',NULL,
  p_work_order_id,p_source_ref,v_attributes,'BP09:WORK:START:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_work_order SET work_state='in_progress',started_tick=v_tick
 WHERE work_order_id=p_work_order_id;
 INSERT INTO sw_police.resource_work_order_event(work_order_id,asset_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_work_order_id,v_wo.asset_id,'started',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$bp09_start_wo$;

CREATE FUNCTION sw_police.complete_resource_work_order(
 p_work_order_id text,p_work_performed text,p_actor_ref text,p_decision_id text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_complete_wo$
DECLARE
 v_tick bigint; v_wo sw_police.resource_work_order%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_work_order_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_work_performed,''))) NOT BETWEEN 5 AND 4000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 work-order completion requires work evidence, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:WORK:COMPLETE:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_work_order_complete',
  'work_order_id',p_work_order_id,'work_performed',p_work_performed,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:WORK:COMPLETE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_work_order' OR v_prior.subject_ref <> p_work_order_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 work-order completion idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
 WHERE work_order_id=p_work_order_id FOR UPDATE;
 IF v_wo.work_state<>'in_progress' THEN RAISE EXCEPTION 'only in-progress work orders can complete'; END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.work_order.complete','resource_work_order',p_work_order_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit work-order completion';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_WORK_ORDER_COMPLETED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_work_order',NULL,
  p_work_order_id,p_source_ref,v_attributes,'BP09:WORK:COMPLETE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_work_order SET work_state='completed_pending_acceptance',
  completed_tick=v_tick,completed_by_ref=p_actor_ref,completion_decision_id=p_decision_id,
  work_performed=p_work_performed,result_source_ref=p_source_ref
 WHERE work_order_id=p_work_order_id;
 INSERT INTO sw_police.resource_work_order_event(work_order_id,asset_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_work_order_id,v_wo.asset_id,'completed',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(v_wo.asset_id,'maintenance_completed','maintenance','maintenance',
  (SELECT serviceability_state FROM sw_police.resource_asset WHERE asset_id=v_wo.asset_id),
  (SELECT serviceability_state FROM sw_police.resource_asset WHERE asset_id=v_wo.asset_id),
  v_tick,v_event_id,p_actor_ref,'Work complete; asset remains unavailable pending acceptance.',p_source_ref);
 RETURN v_event_id;
END
$bp09_complete_wo$;

CREATE FUNCTION sw_police.resolve_resource_asset_defect(
 p_defect_id text,p_work_order_id text,p_inspection_id text,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_resolve_defect$
DECLARE
 v_tick bigint; v_defect sw_police.resource_asset_defect%ROWTYPE;
 v_wo sw_police.resource_work_order%ROWTYPE; v_ins sw_police.resource_asset_inspection%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE; v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_defect_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_work_order_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_inspection_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 defect resolution requires work order, passed inspection, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:DEFECT:RESOLVE:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_defect_resolve','defect_id',p_defect_id,
  'work_order_id',p_work_order_id,'inspection_id',p_inspection_id,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:DEFECT:RESOLVE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset_defect' OR v_prior.subject_ref <> p_defect_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 defect-resolution idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_defect FROM sw_police.resource_asset_defect
 WHERE defect_id=p_defect_id FOR UPDATE;
 SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
 WHERE work_order_id=p_work_order_id FOR UPDATE;
 SELECT * INTO STRICT v_ins FROM sw_police.resource_asset_inspection
 WHERE inspection_id=p_inspection_id;
 IF v_wo.asset_id<>v_defect.asset_id OR v_wo.defect_id IS DISTINCT FROM p_defect_id
 OR v_wo.work_state<>'completed_pending_acceptance'
 OR v_ins.asset_id<>v_defect.asset_id OR v_ins.inspection_kind<>'post_repair'
 OR v_ins.outcome<>'passed' OR v_ins.inspected_tick<v_wo.completed_tick THEN
  RAISE EXCEPTION 'defect resolution requires its completed work order and a later passed post-repair inspection';
 END IF;
 IF v_defect.defect_state NOT IN ('open','work_ordered') THEN
  RAISE EXCEPTION 'only open or work-ordered defects can be resolved';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.defect.resolve','resource_asset_defect',p_defect_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit defect resolution';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_DEFECT_RESOLVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset_defect',NULL,
  p_defect_id,p_source_ref,v_attributes,'BP09:DEFECT:RESOLVE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_asset_defect SET defect_state='resolved'
 WHERE defect_id=p_defect_id;
 INSERT INTO sw_police.resource_work_order_event(work_order_id,asset_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_work_order_id,v_defect.asset_id,'defect_resolved',v_tick,p_actor_ref,
  p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$bp09_resolve_defect$;

CREATE FUNCTION sw_police.accept_resource_work_order(
 p_work_order_id text,p_inspection_id text,p_actor_ref text,p_decision_id text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_accept_wo$
DECLARE
 v_tick bigint; v_wo sw_police.resource_work_order%ROWTYPE;
 v_ins sw_police.resource_asset_inspection%ROWTYPE; v_asset sw_police.resource_asset%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb; v_next_lifecycle text;
BEGIN
 IF length(btrim(coalesce(p_work_order_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_inspection_id,''))) NOT BETWEEN 1 AND 180
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'BP09 work-order acceptance requires inspection, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:WORK:ACCEPT:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_work_order_accept',
  'work_order_id',p_work_order_id,'inspection_id',p_inspection_id,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:WORK:ACCEPT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_work_order' OR v_prior.subject_ref <> p_work_order_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'BP09 acceptance idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_wo FROM sw_police.resource_work_order
 WHERE work_order_id=p_work_order_id FOR UPDATE;
 SELECT * INTO STRICT v_ins FROM sw_police.resource_asset_inspection
 WHERE inspection_id=p_inspection_id;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=v_wo.asset_id FOR UPDATE;
 IF v_wo.work_state<>'completed_pending_acceptance'
 OR v_ins.asset_id<>v_wo.asset_id OR v_ins.inspection_kind<>'post_repair'
 OR v_ins.outcome<>'passed' OR v_ins.inspected_tick<v_wo.completed_tick THEN
  RAISE EXCEPTION 'acceptance requires a passed post-repair inspection after work completion';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_defect d
   WHERE d.asset_id=v_asset.asset_id AND d.defect_state IN ('open','work_ordered')) THEN
  RAISE EXCEPTION 'all open defects must be resolved before return to service';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody c
   WHERE c.asset_id=v_asset.asset_id AND c.returned_tick IS NULL) THEN
  RAISE EXCEPTION 'asset remains in personnel custody and cannot return to unit availability';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.work_order.accept','resource_work_order',p_work_order_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit return-to-service acceptance';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_allocation ra
   WHERE ra.asset_id=v_asset.asset_id AND ra.status='active'
    AND ra.effective_from_tick<=v_tick AND ra.effective_to_tick IS NULL) THEN
  v_next_lifecycle:='allocated';
 ELSE
  v_next_lifecycle:='available';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_WORK_ORDER_ACCEPTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_work_order',NULL,
  p_work_order_id,p_source_ref,v_attributes,'BP09:WORK:ACCEPT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_work_order SET work_state='accepted',accepted_tick=v_tick,
  accepted_by_ref=p_actor_ref,acceptance_decision_id=p_decision_id,
  acceptance_inspection_id=p_inspection_id,accepted_source_ref=p_source_ref
 WHERE work_order_id=p_work_order_id;
 UPDATE sw_police.resource_asset SET lifecycle_state=v_next_lifecycle,
  serviceability_state='serviceable'
 WHERE asset_id=v_asset.asset_id;
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(v_asset.asset_id,'maintenance_completed',v_asset.lifecycle_state,v_next_lifecycle,
  v_asset.serviceability_state,'serviceable',v_tick,v_event_id,p_actor_ref,p_reason,p_source_ref);
 INSERT INTO sw_police.resource_work_order_event(work_order_id,asset_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_work_order_id,v_asset.asset_id,'accepted',v_tick,p_actor_ref,p_decision_id,
  p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$bp09_accept_wo$;

REVOKE ALL ON sw_police.resource_work_order,sw_police.resource_work_order_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_work_order,sw_police.resource_work_order_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.open_resource_work_order(text,text,text,text,text,text,text,text,text),
 sw_police.start_resource_work_order(text,text,text,text,text,text),
 sw_police.complete_resource_work_order(text,text,text,text,text,text,text),
 sw_police.resolve_resource_asset_defect(text,text,text,text,text,text,text,text),
 sw_police.accept_resource_work_order(text,text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.open_resource_work_order(text,text,text,text,text,text,text,text,text),
 sw_police.start_resource_work_order(text,text,text,text,text,text),
 sw_police.complete_resource_work_order(text,text,text,text,text,text,text),
 sw_police.resolve_resource_asset_defect(text,text,text,text,text,text,text,text),
 sw_police.accept_resource_work_order(text,text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.complete_resource_work_order(text,text,text,text,text,text,text) IS
 'Work completion is not return-to-service; the asset remains in maintenance pending post-repair inspection and separate BP30 acceptance.';
COMMENT ON FUNCTION sw_police.accept_resource_work_order(text,text,text,text,text,text,text) IS
 'BP09 return-to-service gate: requires a later passed post-repair inspection, no unresolved defects, no open personnel custody and BP30 acceptance authority.';

COMMIT;

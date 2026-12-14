-- BP09 traceable recall controls for serialized assets and stock lots.
-- Proposal only: not applied to Neon and not acceptance-tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_RECALL_ACTION_RECORDED','Controlled police resource recall action recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_recall (
 recall_id text PRIMARY KEY,
 recall_code text NOT NULL UNIQUE,
 recall_scope text NOT NULL CHECK(recall_scope IN ('model','stock_item','asset','stock_lot')),
 target_ref text NOT NULL,
 recall_reason text NOT NULL CHECK(length(btrim(recall_reason))>=10),
 severity text NOT NULL CHECK(severity IN ('advisory','major','safety_critical')),
 recall_state text NOT NULL CHECK(recall_state IN ('active','closed')),
 opened_tick bigint NOT NULL CHECK(opened_tick>=0),
 closed_tick bigint,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK((recall_state='active' AND closed_tick IS NULL)
    OR (recall_state='closed' AND closed_tick>=opened_tick))
);
CREATE INDEX resource_recall_target_idx
 ON sw_police.resource_recall(recall_scope,target_ref,recall_state);

CREATE TABLE sw_police.resource_recall_target (
 recall_target_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 recall_id text NOT NULL REFERENCES sw_police.resource_recall(recall_id),
 target_kind text NOT NULL CHECK(target_kind IN ('asset','stock_lot')),
 target_id text NOT NULL,
 applied_tick bigint NOT NULL CHECK(applied_tick>=0),
 prior_lifecycle_state text,
 resulting_lifecycle_state text,
 prior_serviceability_state text,
 resulting_serviceability_state text,
 prior_lot_state text,
 resulting_lot_state text,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 UNIQUE(recall_id,target_kind,target_id)
);
CREATE INDEX resource_recall_target_history
 ON sw_police.resource_recall_target(target_kind,target_id,applied_tick);

CREATE FUNCTION sw_police.reject_resource_recall_history()
RETURNS trigger LANGUAGE plpgsql AS $recall$
BEGIN
 RAISE EXCEPTION 'resource recall history is append-only';
END
$recall$;
CREATE TRIGGER resource_recall_target_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_recall_target
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_recall_history();

CREATE FUNCTION sw_police.apply_resource_recall(
 p_recall_id text,p_recall_code text,p_recall_scope text,p_target_ref text,
 p_target_kind text,p_target_id text,p_severity text,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $apply_recall$
DECLARE
 v_tick bigint; v_action text; v_event_type smallint; v_event_id bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
 v_asset sw_police.resource_asset%ROWTYPE;
 v_lot sw_police.stock_lot%ROWTYPE;
 v_prior_lifecycle text; v_result_lifecycle text;
 v_prior_service text; v_result_service text;
 v_prior_lot_state text; v_result_lot_state text;
BEGIN
 IF length(btrim(coalesce(p_recall_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_recall_code,''))) NOT BETWEEN 1 AND 100
 OR p_recall_scope NOT IN ('model','stock_item','asset','stock_lot')
 OR p_target_kind NOT IN ('asset','stock_lot')
 OR length(btrim(coalesce(p_target_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_target_id,''))) NOT BETWEEN 1 AND 160
 OR p_severity NOT IN ('advisory','major','safety_critical')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'recall action requires valid target, severity, authority, reason and provenance';
 END IF;
 IF (p_recall_scope IN ('model','asset') AND p_target_kind<>'asset')
 OR (p_recall_scope IN ('stock_item','stock_lot') AND p_target_kind<>'stock_lot') THEN
  RAISE EXCEPTION 'recall scope and target kind do not match';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECALL:'||p_idempotency_key,9010));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_apply_recall','recall_id',p_recall_id,
  'recall_code',p_recall_code,'recall_scope',p_recall_scope,
  'target_ref',p_target_ref,'target_kind',p_target_kind,'target_id',p_target_id,
  'severity',p_severity,'actor_ref',p_actor_ref,'decision_id',p_decision_id,
  'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECALL:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'recall idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 v_action:=CASE WHEN p_severity='safety_critical'
  THEN 'resource.recall.safety_critical' ELSE 'resource.recall.apply' END;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,v_action,
  'resource_recall_target',p_target_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this recall action';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_RECALL_ACTION_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,p_target_kind,NULL,
  p_target_id,p_source_ref,v_attrs,'BP09:RECALL:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;

 INSERT INTO sw_police.resource_recall(
  recall_id,recall_code,recall_scope,target_ref,recall_reason,severity,
  recall_state,opened_tick,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_recall_id,p_recall_code,p_recall_scope,p_target_ref,p_reason,
  p_severity,'active',v_tick,p_actor_ref,p_decision_id,
  p_source_ref||':campaign',v_event_id)
 ON CONFLICT(recall_id) DO NOTHING;
 IF NOT EXISTS(SELECT 1 FROM sw_police.resource_recall
  WHERE recall_id=p_recall_id AND recall_code=p_recall_code
   AND recall_scope=p_recall_scope AND target_ref=p_target_ref
   AND severity=p_severity AND recall_state='active') THEN
  RAISE EXCEPTION 'recall campaign identity conflicts with existing campaign';
 END IF;

 IF p_target_kind='asset' THEN
  SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
  WHERE asset_id=p_target_id FOR UPDATE;
  IF p_recall_scope='model' AND v_asset.resource_model_id<>p_target_ref THEN
   RAISE EXCEPTION 'asset does not belong to the recalled model';
  END IF;
  IF p_recall_scope='asset' AND p_target_ref<>p_target_id THEN
   RAISE EXCEPTION 'asset recall target reference must match the asset';
  END IF;
  IF v_asset.lifecycle_state IN ('retired','disposed') THEN
   RAISE EXCEPTION 'retired or disposed asset cannot be newly quarantined by recall';
  END IF;
  v_prior_lifecycle:=v_asset.lifecycle_state;
  v_prior_service:=v_asset.serviceability_state;
  v_result_lifecycle:='quarantined';
  v_result_service:=CASE WHEN p_severity='advisory'
    THEN v_asset.serviceability_state ELSE 'unserviceable' END;
  UPDATE sw_police.resource_asset SET lifecycle_state=v_result_lifecycle,
   serviceability_state=v_result_service WHERE asset_id=p_target_id;
  INSERT INTO sw_police.resource_asset_event(
   asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
   prior_serviceability_state,resulting_serviceability_state,effective_tick,
   source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_target_id,'lifecycle_changed',v_prior_lifecycle,v_result_lifecycle,
   v_prior_service,v_result_service,v_tick,v_event_id,p_actor_ref,p_reason,p_source_ref);
  INSERT INTO sw_police.resource_recall_target(
   recall_id,target_kind,target_id,applied_tick,prior_lifecycle_state,
   resulting_lifecycle_state,prior_serviceability_state,resulting_serviceability_state,
   source_event_id
  ) VALUES(p_recall_id,'asset',p_target_id,v_tick,v_prior_lifecycle,
   v_result_lifecycle,v_prior_service,v_result_service,v_event_id);
 ELSE
  SELECT * INTO STRICT v_lot FROM sw_police.stock_lot
  WHERE stock_lot_id=p_target_id FOR UPDATE;
  IF p_recall_scope='stock_item' AND v_lot.stock_item_id<>p_target_ref THEN
   RAISE EXCEPTION 'stock lot does not belong to the recalled stock item';
  END IF;
  IF p_recall_scope='stock_lot' AND p_target_ref<>p_target_id THEN
   RAISE EXCEPTION 'stock-lot recall target reference must match the lot';
  END IF;
  v_prior_lot_state:=v_lot.lot_state;
  IF v_prior_lot_state='depleted' THEN
   RAISE EXCEPTION 'depleted stock lot cannot be recalled as available stock';
  END IF;
  v_result_lot_state:='recalled';
  UPDATE sw_police.stock_lot SET lot_state=v_result_lot_state
  WHERE stock_lot_id=p_target_id;
  INSERT INTO sw_police.resource_recall_target(
   recall_id,target_kind,target_id,applied_tick,prior_lot_state,
   resulting_lot_state,source_event_id
  ) VALUES(p_recall_id,'stock_lot',p_target_id,v_tick,
   v_prior_lot_state,v_result_lot_state,v_event_id);
 END IF;
 RETURN v_event_id;
END
$apply_recall$;

REVOKE ALL ON sw_police.resource_recall,sw_police.resource_recall_target
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_recall,sw_police.resource_recall_target
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.apply_resource_recall(
 text,text,text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.apply_resource_recall(
 text,text,text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.apply_resource_recall(
 text,text,text,text,text,text,text,text,text,text,text,text
) IS 'BP30-authorised, BP37-timed recall application to an individual serialized asset or stock lot. Assets are quarantined; stock lots are blocked from issue; campaign and target history is retained.';

COMMIT;

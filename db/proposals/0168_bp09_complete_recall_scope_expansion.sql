-- BP09 complete, auditable expansion of model-wide and stock-item recalls.
-- Captures the eligible asset/lot population at expansion time and prevents closure
-- until every target in that immutable snapshot has a recall action.
-- Proposal only; not applied to Neon and not acceptance-tested.
BEGIN;

CREATE TABLE sw_police.resource_recall_scope_snapshot (
 recall_id text PRIMARY KEY REFERENCES sw_police.resource_recall(recall_id),
 snapshot_tick bigint NOT NULL CHECK(snapshot_tick>=0),
 target_count integer NOT NULL CHECK(target_count>0),
 target_kind text NOT NULL CHECK(target_kind IN ('asset','stock_lot')),
 target_scope_ref text NOT NULL,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE FUNCTION sw_police.reject_recall_scope_snapshot_mutation()
RETURNS trigger LANGUAGE plpgsql AS $snapshot$
BEGIN
 RAISE EXCEPTION 'recall scope snapshots are immutable';
END
$snapshot$;
CREATE TRIGGER resource_recall_scope_snapshot_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_recall_scope_snapshot
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_recall_scope_snapshot_mutation();

CREATE FUNCTION sw_police.guard_recall_target_population()
RETURNS trigger LANGUAGE plpgsql AS $population$
BEGIN
 IF EXISTS(SELECT 1 FROM sw_police.resource_recall_scope_snapshot
  WHERE recall_id=NEW.recall_id) THEN
  RAISE EXCEPTION 'recall target population is frozen after scope snapshot';
 END IF;
 RETURN NEW;
END
$population$;
CREATE TRIGGER resource_recall_target_population_guard
BEFORE INSERT ON sw_police.resource_recall_target
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_recall_target_population();

CREATE FUNCTION sw_police.guard_recall_closure_completeness()
RETURNS trigger LANGUAGE plpgsql AS $closure_guard$
DECLARE v_expected integer; v_actual integer;
BEGIN
 IF OLD.recall_state='active' AND NEW.recall_state='closed' THEN
  SELECT target_count INTO v_expected
   FROM sw_police.resource_recall_scope_snapshot
   WHERE recall_id=OLD.recall_id;
  IF NOT FOUND THEN
   RAISE EXCEPTION 'recall cannot close before its target population is snapshotted';
  END IF;
  SELECT count(*)::integer INTO v_actual
   FROM sw_police.resource_recall_target
   WHERE recall_id=OLD.recall_id;
  IF v_actual<>v_expected THEN
   RAISE EXCEPTION 'recall cannot close: target actions do not match frozen population';
  END IF;
 END IF;
 RETURN NEW;
END
$closure_guard$;
CREATE TRIGGER resource_recall_closure_completeness_guard
BEFORE UPDATE OF recall_state ON sw_police.resource_recall
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_recall_closure_completeness();

CREATE FUNCTION sw_police.expand_resource_recall_scope(
 p_recall_id text,p_recall_code text,p_recall_scope text,p_target_ref text,
 p_severity text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $expand_recall$
DECLARE
 v_tick bigint; v_kind text; v_count integer:=0;
 v_source text; v_key text; v_suffix text; v_event_type smallint; v_event_id bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
 v_recall sw_police.resource_recall%ROWTYPE;
 r record;
BEGIN
 IF p_recall_scope NOT IN ('model','stock_item')
 OR length(btrim(coalesce(p_recall_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_recall_code,''))) NOT BETWEEN 1 AND 100
 OR length(btrim(coalesce(p_target_ref,''))) NOT BETWEEN 1 AND 160
 OR p_severity NOT IN ('advisory','major','safety_critical')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 80
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 80 THEN
  RAISE EXCEPTION 'scope expansion requires model or stock item, valid campaign, severity, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECALL:EXPAND:'||p_idempotency_key,9014));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_kind:=CASE p_recall_scope WHEN 'model' THEN 'asset' ELSE 'stock_lot' END;
 v_attrs:=jsonb_build_object('operation','bp09_expand_recall_scope',
  'recall_id',p_recall_id,'recall_code',p_recall_code,
  'recall_scope',p_recall_scope,'target_ref',p_target_ref,
  'severity',p_severity,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECALL:EXPAND:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'recall scope expansion idempotency conflict';
  END IF;
  SELECT target_count INTO STRICT v_count
   FROM sw_police.resource_recall_scope_snapshot
   WHERE recall_id=p_recall_id;
  RETURN v_count;
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.recall.expand','resource_recall',p_recall_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit recall scope expansion';
 END IF;
 IF p_recall_scope='model' THEN
  PERFORM 1 FROM sw_police.resource_model
   WHERE resource_model_id=p_target_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'resource model not found'; END IF;
  FOR r IN SELECT asset_id FROM sw_police.resource_asset
   WHERE resource_model_id=p_target_ref
    AND lifecycle_state NOT IN ('retired','disposed')
   ORDER BY asset_id
  LOOP
   v_suffix:=md5('asset:'||r.asset_id);
   v_source:=p_source_ref||':asset:'||v_suffix;
   v_key:=p_idempotency_key||':asset:'||v_suffix;
   PERFORM sw_police.apply_resource_recall(
    p_recall_id,p_recall_code,'model',p_target_ref,'asset',r.asset_id,
    p_severity,p_actor_ref,p_decision_id,p_reason,v_source,v_key);
   v_count:=v_count+1;
  END LOOP;
 ELSE
  PERFORM 1 FROM sw_police.stock_item WHERE stock_item_id=p_target_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'stock item not found'; END IF;
  FOR r IN SELECT stock_lot_id FROM sw_police.stock_lot
   WHERE stock_item_id=p_target_ref AND lot_state<>'depleted'
   ORDER BY stock_lot_id
  LOOP
   v_suffix:=md5('lot:'||r.stock_lot_id);
   v_source:=p_source_ref||':lot:'||v_suffix;
   v_key:=p_idempotency_key||':lot:'||v_suffix;
   PERFORM sw_police.apply_resource_recall(
    p_recall_id,p_recall_code,'stock_item',p_target_ref,'stock_lot',
    r.stock_lot_id,p_severity,p_actor_ref,p_decision_id,p_reason,
    v_source,v_key);
   v_count:=v_count+1;
  END LOOP;
 END IF;
 IF v_count=0 THEN
  RAISE EXCEPTION 'recall scope contains no eligible assets or stock lots; no empty campaign created';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_RECALL_ACTION_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_recall',NULL,p_recall_id,
  p_source_ref||':snapshot',v_attrs,'BP09:RECALL:EXPAND:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_recall_scope_snapshot(
  recall_id,snapshot_tick,target_count,target_kind,target_scope_ref,
  actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_recall_id,v_tick,v_count,v_kind,p_target_ref,p_actor_ref,
  p_decision_id,p_source_ref||':snapshot',v_event_id);
 RETURN v_count;
END
$expand_recall$;

REVOKE ALL ON sw_police.resource_recall_scope_snapshot
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_recall_scope_snapshot
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.expand_resource_recall_scope(
 text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.expand_resource_recall_scope(
 text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;
COMMENT ON FUNCTION sw_police.expand_resource_recall_scope(
 text,text,text,text,text,text,text,text,text,text
) IS 'Expands a BP30-authorised, BP37-timed model or stock-item recall to every eligible serialized asset or stock lot, snapshots the target count, and blocks closure until all frozen targets have recall actions.';
COMMIT;

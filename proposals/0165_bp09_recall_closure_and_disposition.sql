-- BP09 controlled closure of resource recall campaigns.
-- Closing a campaign records disposition; it never automatically restores an asset
-- or makes a recalled stock lot available.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_RECALL_CLOSED','Resource recall campaign formally closed after documented disposition')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_recall_closure (
 recall_closure_id text PRIMARY KEY,
 recall_id text NOT NULL UNIQUE REFERENCES sw_police.resource_recall(recall_id),
 closed_tick bigint NOT NULL CHECK(closed_tick>=0),
 closure_outcome text NOT NULL CHECK(closure_outcome IN
  ('all_targets_disposed','all_targets_cleared','residual_risk_accepted','superseded')),
 closure_reason text NOT NULL CHECK(length(btrim(closure_reason))>=20),
 clearance_evidence_ref text NOT NULL,
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE FUNCTION sw_police.reject_resource_recall_closure_mutation()
RETURNS trigger LANGUAGE plpgsql AS $closure$
BEGIN
 RAISE EXCEPTION 'resource recall closure record is append-only';
END
$closure$;
CREATE TRIGGER resource_recall_closure_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_recall_closure
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_recall_closure_mutation();

CREATE FUNCTION sw_police.close_resource_recall(
 p_recall_id text,p_closure_id text,p_outcome text,p_reason text,
 p_clearance_evidence_ref text,p_actor_ref text,p_decision_id text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $close_recall$
DECLARE
 v_tick bigint; v_recall sw_police.resource_recall%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_recall_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_closure_id,''))) NOT BETWEEN 1 AND 160
 OR p_outcome NOT IN ('all_targets_disposed','all_targets_cleared','residual_risk_accepted','superseded')
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 20 AND 1000
 OR length(btrim(coalesce(p_clearance_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'recall closure requires outcome, reason, evidence, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECALL:CLOSE:'||p_idempotency_key,9011));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 SELECT * INTO STRICT v_recall FROM sw_police.resource_recall
 WHERE recall_id=p_recall_id FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_close_recall','recall_id',p_recall_id,
  'closure_id',p_closure_id,'outcome',p_outcome,'reason',p_reason,
  'clearance_evidence_ref',p_clearance_evidence_ref,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECALL:CLOSE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'recall closure idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF v_recall.recall_state<>'active' THEN
  RAISE EXCEPTION 'recall campaign is not active';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.recall.close','resource_recall',p_recall_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit recall closure';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.resource_recall_target
  WHERE recall_id=p_recall_id) THEN
  RAISE EXCEPTION 'recall campaign has no recorded target actions';
 END IF;
 IF p_outcome='all_targets_disposed' AND EXISTS(
  SELECT 1 FROM sw_police.resource_recall_target t
  LEFT JOIN sw_police.resource_asset a
   ON t.target_kind='asset' AND a.asset_id=t.target_id
  LEFT JOIN sw_police.stock_lot l
   ON t.target_kind='stock_lot' AND l.stock_lot_id=t.target_id
  WHERE t.recall_id=p_recall_id AND (
   (t.target_kind='asset' AND a.lifecycle_state<>'disposed')
   OR (t.target_kind='stock_lot' AND l.lot_state<>'depleted')
  )
 ) THEN RAISE EXCEPTION 'not all recalled targets are disposed or depleted'; END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_RECALL_CLOSED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_recall',NULL,
  p_recall_id,p_source_ref,v_attrs,'BP09:RECALL:CLOSE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_recall_closure(
  recall_closure_id,recall_id,closed_tick,closure_outcome,closure_reason,
  clearance_evidence_ref,actor_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_closure_id,p_recall_id,v_tick,p_outcome,p_reason,
  p_clearance_evidence_ref,p_actor_ref,p_decision_id,p_source_ref,v_event_id);
 UPDATE sw_police.resource_recall SET recall_state='closed',closed_tick=v_tick
 WHERE recall_id=p_recall_id;
 RETURN v_event_id;
END
$close_recall$;

REVOKE ALL ON sw_police.resource_recall_closure FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_recall_closure TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.close_resource_recall(
 text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.close_resource_recall(
 text,text,text,text,text,text,text,text,text
) TO sw_game_command;
COMMENT ON FUNCTION sw_police.close_resource_recall(
 text,text,text,text,text,text,text,text,text
) IS 'BP30-authorised, BP37-timed recall closure with recorded disposition and evidence. Campaign closure never changes asset quarantine/serviceability or releases recalled stock.';
COMMIT;

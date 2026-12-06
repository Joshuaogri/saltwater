-- BP09 evidence-backed inspection gate for staged physical-asset receipts.
-- Prevents caller-supplied inspection_outcome from substituting for an inspection record.
-- Proposal only; not applied to Neon and not acceptance-tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_RECEIPT_INSPECTION_RECORDED','Evidence-backed inspection of a received asset before register acceptance')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_asset_receipt_inspection (
 receipt_inspection_id text PRIMARY KEY,
 receipt_id text NOT NULL REFERENCES sw_police.resource_asset_receipt(receipt_id),
 inspection_kind text NOT NULL CHECK(inspection_kind IN ('identity','condition','safety','technical','acceptance')),
 outcome text NOT NULL CHECK(outcome IN ('passed','failed','restricted','quarantined')),
 checklist_version text NOT NULL CHECK(length(btrim(checklist_version)) BETWEEN 1 AND 120),
 findings text NOT NULL CHECK(length(btrim(findings)) BETWEEN 5 AND 4000),
 inspected_tick bigint NOT NULL CHECK(inspected_tick>=0),
 inspector_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_receipt_inspection_history_idx
 ON sw_police.resource_asset_receipt_inspection(receipt_id,inspected_tick DESC,receipt_inspection_id);

CREATE TRIGGER resource_asset_receipt_inspection_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_receipt_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE FUNCTION sw_police.record_resource_asset_receipt_inspection(
 p_inspection_id text,p_receipt_id text,p_inspection_kind text,p_outcome text,
 p_checklist_version text,p_findings text,p_inspector_ref text,p_decision_id text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $record_receipt_inspection$
DECLARE
 v_tick bigint; v_receipt sw_police.resource_asset_receipt%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_inspection_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_receipt_id,''))) NOT BETWEEN 1 AND 160
 OR p_inspection_kind NOT IN ('identity','condition','safety','technical','acceptance')
 OR p_outcome NOT IN ('passed','failed','restricted','quarantined')
 OR length(btrim(coalesce(p_checklist_version,''))) NOT BETWEEN 1 AND 120
 OR length(btrim(coalesce(p_findings,''))) NOT BETWEEN 5 AND 4000
 OR length(btrim(coalesce(p_inspector_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'receipt inspection requires receipt, kind, outcome, checklist, findings, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RECEIPT:INSPECT:'||p_idempotency_key,9018));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_receipt_inspection',
  'inspection_id',p_inspection_id,'receipt_id',p_receipt_id,
  'inspection_kind',p_inspection_kind,'outcome',p_outcome,
  'checklist_version',p_checklist_version,'findings',p_findings,
  'inspector_ref',p_inspector_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RECEIPT:INSPECT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'receipt inspection idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_receipt FROM sw_police.resource_asset_receipt
 WHERE receipt_id=p_receipt_id FOR UPDATE;
 IF v_receipt.receipt_state<>'pending_acceptance' THEN
  RAISE EXCEPTION 'only pending receipts may be inspected';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_inspector_ref,
  'resource.asset.inspect_receipt','resource_asset_receipt',p_receipt_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit receipt inspection';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_RECEIPT_INSPECTION_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset_receipt',
  NULL,p_receipt_id,p_source_ref,v_attrs,'BP09:RECEIPT:INSPECT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_asset_receipt_inspection(
  receipt_inspection_id,receipt_id,inspection_kind,outcome,checklist_version,
  findings,inspected_tick,inspector_ref,decision_id,source_ref,source_event_id
 ) VALUES(p_inspection_id,p_receipt_id,p_inspection_kind,p_outcome,p_checklist_version,
  p_findings,v_tick,p_inspector_ref,p_decision_id,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$record_receipt_inspection$;

CREATE FUNCTION sw_police.guard_receipt_acceptance_inspection()
RETURNS trigger LANGUAGE plpgsql AS $receipt_acceptance_gate$
DECLARE v_passed boolean;
BEGIN
 IF OLD.receipt_state='pending_acceptance' AND NEW.receipt_state='accepted' THEN
  SELECT EXISTS(
   SELECT 1 FROM sw_police.resource_asset_receipt_inspection i
   WHERE i.receipt_id=OLD.receipt_id
    AND i.outcome='passed'
    AND i.inspected_tick<=(
      SELECT world_tick FROM sw_runtime.state WHERE singleton=1
    )
    AND NOT EXISTS(
      SELECT 1 FROM sw_police.resource_asset_receipt_inspection later
      WHERE later.receipt_id=i.receipt_id
       AND (later.inspected_tick>i.inspected_tick
        OR later.inspected_tick=i.inspected_tick
          AND later.source_event_id>i.source_event_id)
    )
  ) INTO v_passed;
  IF NOT coalesce(v_passed,false) THEN
   RAISE EXCEPTION 'receipt acceptance requires the latest evidence-backed receipt inspection to have passed';
  END IF;
 END IF;
 RETURN NEW;
END
$receipt_acceptance_gate$;
CREATE TRIGGER resource_asset_receipt_acceptance_inspection_gate
BEFORE UPDATE OF receipt_state ON sw_police.resource_asset_receipt
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_receipt_acceptance_inspection();

CREATE VIEW sw_police.resource_asset_receipt_inspection_status AS
SELECT r.receipt_id,r.receipt_state,
 (SELECT i.receipt_inspection_id FROM sw_police.resource_asset_receipt_inspection i
  WHERE i.receipt_id=r.receipt_id
  ORDER BY i.inspected_tick DESC,i.source_event_id DESC LIMIT 1) AS latest_inspection_id,
 (SELECT i.outcome FROM sw_police.resource_asset_receipt_inspection i
  WHERE i.receipt_id=r.receipt_id
  ORDER BY i.inspected_tick DESC,i.receipt_inspection_id DESC LIMIT 1) AS latest_inspection_outcome,
 (SELECT i.inspected_tick FROM sw_police.resource_asset_receipt_inspection i
  WHERE i.receipt_id=r.receipt_id
  ORDER BY i.inspected_tick DESC,i.receipt_inspection_id DESC LIMIT 1) AS latest_inspection_tick
FROM sw_police.resource_asset_receipt r;

GRANT SELECT ON sw_police.resource_asset_receipt_inspection,
 sw_police.resource_asset_receipt_inspection_status TO sw_game_readonly,sw_game_command;
REVOKE ALL ON sw_police.resource_asset_receipt_inspection FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset_receipt_inspection TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_asset_receipt_inspection(
 text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_asset_receipt_inspection(
 text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.resource_asset_receipt_inspection IS
 'BP09 pre-registration inspection evidence. A passed latest inspection is mandatory before receipt acceptance; caller-supplied receipt status alone is insufficient.';
COMMIT;

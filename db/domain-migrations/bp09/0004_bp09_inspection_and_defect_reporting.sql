-- BP09 controlled inspection and defect reporting.
-- Passing inspection is evidence only; it never silently clears defects or restores serviceability.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 inspection and defect writers require the authorized lifecycle foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_inspection (
  inspection_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  inspection_kind text NOT NULL CHECK(inspection_kind IN
    ('routine','pre_use','post_repair','post_incident','calibration','safety')),
  outcome text NOT NULL CHECK(outcome IN ('passed','failed','restricted','quarantined')),
  checklist_version text NOT NULL CHECK(length(btrim(checklist_version)) BETWEEN 1 AND 120),
  findings text NOT NULL CHECK(length(btrim(findings)) BETWEEN 1 AND 4000),
  inspected_tick bigint NOT NULL CHECK(inspected_tick>=0),
  next_due_tick bigint CHECK(next_due_tick IS NULL OR next_due_tick>inspected_tick),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_inspection_history_idx
  ON sw_police.resource_asset_inspection(asset_id,inspected_tick DESC);

CREATE TABLE sw_police.resource_asset_defect (
  defect_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  severity text NOT NULL CHECK(severity IN ('safety_critical','major','minor')),
  description text NOT NULL CHECK(length(btrim(description)) BETWEEN 5 AND 4000),
  reported_tick bigint NOT NULL CHECK(reported_tick>=0),
  reported_by_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_defect_history_idx
  ON sw_police.resource_asset_defect(asset_id,reported_tick DESC);

CREATE TABLE sw_police.resource_asset_defect_event (
  defect_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  defect_id text NOT NULL REFERENCES sw_police.resource_asset_defect(defect_id) ON DELETE RESTRICT,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('reported','work_ordered','resolved','closed')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_defect_event_history_idx
  ON sw_police.resource_asset_defect_event(asset_id,defect_event_id);

CREATE TRIGGER resource_asset_inspection_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_inspection_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_inspection
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_defect_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_defect
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_defect_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_defect
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_defect_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_defect_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_defect_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_defect_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_INSPECTED','Serialized police resource asset inspection recorded'),
 ('RESOURCE_ASSET_DEFECT_REPORTED','Defect reported against a serialized police resource asset')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_record_asset_inspection(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_inspection_kind text,p_outcome text,p_checklist_version text,
  p_findings text,p_next_due_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_inspection$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint;
  inspection_id text; attrs jsonb; next_lifecycle text; next_serviceability text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_inspection_kind IS NULL OR p_outcome IS NULL OR p_inspection_kind NOT IN ('routine','pre_use','post_repair','post_incident','calibration','safety')
     OR p_outcome NOT IN ('passed','failed','restricted','quarantined')
     OR p_checklist_version IS NULL OR length(btrim(p_checklist_version)) NOT BETWEEN 1 AND 120
     OR p_findings IS NULL OR length(btrim(p_findings)) NOT BETWEEN 1 AND 4000
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
     OR (p_next_due_tick IS NOT NULL AND p_next_due_tick<=p_expected_tick) THEN
    RAISE EXCEPTION 'BP09 inspection requires valid checklist, outcome, findings, reason and future review tick';
  END IF;
  inspection_id:='SWPS-INSP-'||md5(p_idempotency_key);
  attrs:=jsonb_build_object('operation','asset_inspection','asset_id',p_asset_id,
    'inspection_id',inspection_id,'inspection_kind',p_inspection_kind,'outcome',p_outcome,
    'checklist_version',p_checklist_version,'findings',p_findings,
    'next_due_tick',p_next_due_tick,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'inspection_id'=inspection_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'inspection_kind'=p_inspection_kind AND e.attributes->>'outcome'=p_outcome
        AND e.attributes->>'checklist_version'=p_checklist_version AND e.attributes->>'findings'=p_findings
        AND e.attributes->>'next_due_tick' IS NOT DISTINCT FROM p_next_due_tick::text
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 inspection idempotency key conflicts'; END IF;
    RETURN inspection_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state IN ('lost','retired','written_off','disposed') THEN
    RAISE EXCEPTION 'lost, retired, written-off or disposed assets cannot receive operational inspection';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_INSPECTED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_inspection(
    inspection_id,asset_id,inspection_kind,outcome,checklist_version,findings,
    inspected_tick,next_due_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(inspection_id,p_asset_id,p_inspection_kind,p_outcome,p_checklist_version,p_findings,
    p_expected_tick,p_next_due_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  next_lifecycle:=CASE WHEN p_outcome='failed' THEN 'maintenance'
    WHEN p_outcome='quarantined' THEN 'quarantined' ELSE asset.lifecycle_state END;
  next_serviceability:=CASE WHEN p_outcome='failed' THEN 'unserviceable'
    WHEN p_outcome='restricted' THEN 'restricted'
    WHEN p_outcome='quarantined' THEN 'unknown' ELSE asset.serviceability_state END;
  IF next_lifecycle<>asset.lifecycle_state OR next_serviceability<>asset.serviceability_state THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,
      serviceability_state=next_serviceability WHERE asset_id=p_asset_id;
  END IF;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'inspection_recorded',asset.lifecycle_state,next_lifecycle,
    asset.serviceability_state,next_serviceability,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN inspection_id;
END
$bp09_inspection$;

CREATE FUNCTION sw_police.bp09_report_asset_defect(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_severity text,p_description text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_defect$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint;
  defect_id text; attrs jsonb; next_lifecycle text; next_serviceability text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_severity IS NULL OR p_severity NOT IN ('safety_critical','major','minor')
     OR p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 5 AND 4000
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 defect report requires a valid severity, description and reason';
  END IF;
  defect_id:='SWPS-DEFECT-'||md5(p_idempotency_key);
  attrs:=jsonb_build_object('operation','asset_defect_report','asset_id',p_asset_id,
    'defect_id',defect_id,'severity',p_severity,'description',p_description,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'defect_id'=defect_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'severity'=p_severity AND e.attributes->>'description'=p_description
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 defect idempotency key conflicts'; END IF;
    RETURN defect_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state IN ('lost','retired','written_off','disposed') THEN
    RAISE EXCEPTION 'lost, retired, written-off or disposed assets cannot receive operational defect reports';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_DEFECT_REPORTED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_defect(
    defect_id,asset_id,severity,description,reported_tick,reported_by_ref,
    decision_id,reason,source_ref,source_event_id
  ) VALUES(defect_id,p_asset_id,p_severity,p_description,p_expected_tick,actor,
    p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_defect_event(
    defect_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(defect_id,p_asset_id,'reported',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  next_lifecycle:=CASE WHEN p_severity IN ('safety_critical','major') THEN 'maintenance'
    ELSE asset.lifecycle_state END;
  next_serviceability:=CASE WHEN p_severity IN ('safety_critical','major') THEN 'unserviceable'
    ELSE asset.serviceability_state END;
  IF next_lifecycle<>asset.lifecycle_state OR next_serviceability<>asset.serviceability_state THEN
    PERFORM set_config('sw_police.bp09_writer','on',true);
    UPDATE sw_police.resource_asset SET lifecycle_state=next_lifecycle,
      serviceability_state=next_serviceability WHERE asset_id=p_asset_id;
  END IF;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'lifecycle_changed',asset.lifecycle_state,next_lifecycle,
    asset.serviceability_state,next_serviceability,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN defect_id;
END
$bp09_defect$;

REVOKE ALL ON sw_police.resource_asset_inspection,sw_police.resource_asset_defect,
  sw_police.resource_asset_defect_event FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_inspection,sw_police.resource_asset_defect,
  sw_police.resource_asset_defect_event TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_record_asset_inspection(uuid,uuid,text,bigint,text,text,text,text,text,bigint,text,text,text),
  sw_police.bp09_report_asset_defect(uuid,uuid,text,bigint,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_record_asset_inspection(uuid,uuid,text,bigint,text,text,text,text,text,bigint,text,text,text),
  sw_police.bp09_report_asset_defect(uuid,uuid,text,bigint,text,text,text,text,text,text)
  TO sw_game_command;

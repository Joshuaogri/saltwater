-- BP09 controlled inspection and defect reporting.
-- Proposal only; not a production migration and not applied to Neon.
-- A passing inspection records evidence but does not itself release quarantine,
-- clear a defect, or return a repaired asset to operational service.
BEGIN;

CREATE TABLE sw_police.resource_asset_inspection (
  inspection_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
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
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_inspection_history_idx
  ON sw_police.resource_asset_inspection(asset_id,inspected_tick DESC);

CREATE TABLE sw_police.resource_asset_defect (
  defect_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  severity text NOT NULL CHECK(severity IN ('safety_critical','major','minor')),
  description text NOT NULL CHECK(length(btrim(description)) BETWEEN 5 AND 4000),
  reported_tick bigint NOT NULL CHECK(reported_tick>=0),
  reported_by_ref text NOT NULL,
  decision_id text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  defect_state text NOT NULL DEFAULT 'open'
    CHECK(defect_state IN ('open','work_ordered','resolved','closed')),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_defect_open_idx
  ON sw_police.resource_asset_defect(asset_id,reported_tick DESC)
  WHERE defect_state IN ('open','work_ordered');

CREATE FUNCTION sw_police.guard_resource_inspection_immutable()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
  RAISE EXCEPTION 'resource inspections are append-only; record a new inspection';
END
$bp09$;
CREATE TRIGGER resource_asset_inspection_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_inspection
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_inspection_immutable();

CREATE FUNCTION sw_police.guard_resource_defect_history()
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
  IF OLD.defect_state<>'open' OR NEW.defect_state NOT IN ('work_ordered','resolved','closed') THEN
    RAISE EXCEPTION 'invalid resource defect state transition';
  END IF;
  RETURN NEW;
END
$bp09$;
CREATE TRIGGER resource_asset_defect_history_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_defect
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_defect_history();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_INSPECTED','Serialized police resource asset inspection recorded'),
 ('RESOURCE_ASSET_DEFECT_REPORTED','Defect reported against a serialized police resource asset')
ON CONFLICT(event_code) DO NOTHING;

CREATE OR REPLACE FUNCTION sw_police.record_resource_asset_inspection(
  p_asset_id text,
  p_inspection_kind text,
  p_outcome text,
  p_checklist_version text,
  p_findings text,
  p_next_due_tick bigint,
  p_actor_ref text,
  p_decision_id text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_inspection$
DECLARE
  v_tick bigint;
  v_asset sw_police.resource_asset%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_inspection_id text;
  v_prior sw_core.simulation_event%ROWTYPE;
  v_attributes jsonb;
  v_serviceability text;
  v_lifecycle text;
BEGIN
  IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
     OR p_inspection_kind IS NULL
     OR p_inspection_kind NOT IN ('routine','pre_use','post_repair','post_incident','calibration','safety')
     OR p_outcome IS NULL
     OR p_outcome NOT IN ('passed','failed','restricted','quarantined')
     OR length(btrim(coalesce(p_checklist_version,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_findings,''))) NOT BETWEEN 1 AND 4000
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 inspection requires valid asset, checklist, outcome, actor and provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP09:ASSET:INSPECT:'||p_idempotency_key,9009));
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  IF p_next_due_tick IS NOT NULL AND p_next_due_tick<=v_tick THEN
    RAISE EXCEPTION 'next inspection tick must be in the future';
  END IF;

  v_attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_inspection','asset_id',p_asset_id,
    'inspection_kind',p_inspection_kind,'outcome',p_outcome,
    'checklist_version',p_checklist_version,'findings',p_findings,
    'next_due_tick',p_next_due_tick,'actor_ref',p_actor_ref,
    'decision_id',p_decision_id,'reason',p_reason
  );
  SELECT * INTO v_prior FROM sw_core.simulation_event
  WHERE idempotency_key='BP09:ASSET:INSPECT:'||p_idempotency_key;
  IF FOUND THEN
    IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref <> p_asset_id
       OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
      RAISE EXCEPTION 'BP09 inspection idempotency key conflicts with a different request';
    END IF;
    RETURN 'SWPS-INSP-'||md5('BP09:ASSET:INSPECT:'||p_idempotency_key);
  END IF;

  SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id FOR UPDATE;
  IF v_asset.lifecycle_state IN ('lost','retired','disposed') THEN
    RAISE EXCEPTION 'lost, retired or disposed assets cannot receive an operational inspection';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.inspect',
    'resource_asset',p_asset_id,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this inspection';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='RESOURCE_ASSET_INSPECTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
    p_asset_id,p_source_ref,v_attributes,'BP09:ASSET:INSPECT:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_inspection_id:='SWPS-INSP-'||md5('BP09:ASSET:INSPECT:'||p_idempotency_key);
  INSERT INTO sw_police.resource_asset_inspection(
    inspection_id,asset_id,inspection_kind,outcome,checklist_version,findings,
    inspected_tick,next_due_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES (
    v_inspection_id,p_asset_id,p_inspection_kind,p_outcome,p_checklist_version,
    p_findings,v_tick,p_next_due_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id
  );

  v_serviceability:=CASE p_outcome
    WHEN 'failed' THEN 'unserviceable'
    WHEN 'restricted' THEN 'restricted'
    WHEN 'quarantined' THEN 'unknown'
    ELSE v_asset.serviceability_state
  END;
  v_lifecycle:=CASE
    WHEN p_outcome='failed' THEN 'maintenance'
    WHEN p_outcome='quarantined' THEN 'quarantined'
    ELSE v_asset.lifecycle_state
  END;

  IF v_serviceability<>v_asset.serviceability_state
     OR v_lifecycle<>v_asset.lifecycle_state THEN
    UPDATE sw_police.resource_asset
    SET serviceability_state=v_serviceability,lifecycle_state=v_lifecycle
    WHERE asset_id=p_asset_id;
  END IF;

  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES (
    p_asset_id,
    CASE WHEN v_serviceability<>v_asset.serviceability_state
           OR v_lifecycle<>v_asset.lifecycle_state
         THEN 'serviceability_changed' ELSE 'inspection_recorded' END,
    v_asset.lifecycle_state,v_lifecycle,
    v_asset.serviceability_state,v_serviceability,v_tick,
    v_event_id,p_actor_ref,p_reason,p_source_ref
  );
  RETURN v_inspection_id;
END
$bp09_inspection$;

CREATE OR REPLACE FUNCTION sw_police.report_resource_asset_defect(
  p_asset_id text,
  p_severity text,
  p_description text,
  p_actor_ref text,
  p_decision_id text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_defect$
DECLARE
  v_tick bigint;
  v_asset sw_police.resource_asset%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_defect_id text;
  v_prior sw_core.simulation_event%ROWTYPE;
  v_attributes jsonb;
  v_serviceability text;
  v_lifecycle text;
BEGIN
  IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
     OR p_severity IS NULL OR p_severity NOT IN ('safety_critical','major','minor')
     OR length(btrim(coalesce(p_description,''))) NOT BETWEEN 5 AND 4000
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 defect report requires asset, severity, description, actor and provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP09:ASSET:DEFECT:'||p_idempotency_key,9009));
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  v_attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_defect','asset_id',p_asset_id,
    'severity',p_severity,'description',p_description,
    'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason
  );
  SELECT * INTO v_prior FROM sw_core.simulation_event
  WHERE idempotency_key='BP09:ASSET:DEFECT:'||p_idempotency_key;
  IF FOUND THEN
    IF v_prior.subject_kind<>'resource_asset' OR v_prior.subject_ref <> p_asset_id
       OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
      RAISE EXCEPTION 'BP09 defect idempotency key conflicts with a different request';
    END IF;
    RETURN 'SWPS-DEFECT-'||md5('BP09:ASSET:DEFECT:'||p_idempotency_key);
  END IF;

  SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id FOR UPDATE;
  IF v_asset.lifecycle_state IN ('lost','retired','disposed') THEN
    RAISE EXCEPTION 'lost, retired or disposed assets require recovery/disposal handling, not an operational defect';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.report_defect',
    'resource_asset',p_asset_id,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this defect report';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='RESOURCE_ASSET_DEFECT_REPORTED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
    p_asset_id,p_source_ref,v_attributes,'BP09:ASSET:DEFECT:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_defect_id:='SWPS-DEFECT-'||md5('BP09:ASSET:DEFECT:'||p_idempotency_key);
  INSERT INTO sw_police.resource_asset_defect(
    defect_id,asset_id,severity,description,reported_tick,reported_by_ref,
    decision_id,source_ref,source_event_id
  ) VALUES (
    v_defect_id,p_asset_id,p_severity,p_description,v_tick,p_actor_ref,
    p_decision_id,p_source_ref,v_event_id
  );

  v_serviceability:=CASE
    WHEN p_severity='safety_critical' THEN 'unserviceable'
    ELSE 'restricted'
  END;
  v_lifecycle:=CASE
    WHEN p_severity='safety_critical' THEN 'maintenance'
    ELSE v_asset.lifecycle_state
  END;
  UPDATE sw_police.resource_asset
  SET serviceability_state=v_serviceability,lifecycle_state=v_lifecycle
  WHERE asset_id=p_asset_id;

  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES (
    p_asset_id,'serviceability_changed',v_asset.lifecycle_state,v_lifecycle,
    v_asset.serviceability_state,v_serviceability,v_tick,
    v_event_id,p_actor_ref,p_reason,p_source_ref
  );
  RETURN v_defect_id;
END
$bp09_defect$;

REVOKE ALL ON sw_police.resource_asset_inspection,
  sw_police.resource_asset_defect FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset_inspection,
  sw_police.resource_asset_defect TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_asset_inspection(text,text,text,text,text,bigint,text,text,text,text,text),
  sw_police.report_resource_asset_defect(text,text,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_asset_inspection(text,text,text,text,text,bigint,text,text,text,text,text),
  sw_police.report_resource_asset_defect(text,text,text,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_resource_asset_inspection(text,text,text,text,text,bigint,text,text,text,text,text) IS
  'BP09 controlled inspection record. Failed inspection blocks operational serviceability; quarantine remains quarantined after a passing inspection until separately authorised release.';
COMMENT ON FUNCTION sw_police.report_resource_asset_defect(text,text,text,text,text,text,text,text) IS
  'BP09 defect report. Safety-critical defects immediately mark assets unserviceable and in maintenance; major/minor defects restrict use pending controlled assessment and repair.';

COMMIT;

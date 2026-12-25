-- BP09 temporary emergency diversion of an allocated resource between units.
-- Ownership/allocation remains unchanged; BP10 consumes the effective assignment projection.
DO $preflight$
BEGIN
 IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
  OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL
  OR to_regclass('sw_police.resource_allocation') IS NULL THEN
  RAISE EXCEPTION 'BP09 emergency diversion requires the canonical allocation and writer foundation';
 END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_diversion (
 diversion_id text PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
 origin_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
 receiving_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
 start_tick bigint NOT NULL CHECK(start_tick>=0),
 expected_return_tick bigint,
 diversion_state text NOT NULL CHECK(diversion_state IN ('active','returned')),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 evidence_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 returned_tick bigint,
 returned_by_ref text,
 return_decision_id text,
 return_reason text,
 return_evidence_ref text,
 return_source_ref text UNIQUE,
 return_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
 CHECK(expected_return_tick IS NULL OR expected_return_tick>start_tick),
 CHECK((diversion_state='active' AND returned_tick IS NULL AND return_event_id IS NULL)
   OR (diversion_state='returned' AND returned_tick IS NOT NULL AND returned_by_ref IS NOT NULL
    AND return_decision_id IS NOT NULL AND return_reason IS NOT NULL
    AND return_evidence_ref IS NOT NULL AND return_source_ref IS NOT NULL
    AND return_event_id IS NOT NULL AND returned_tick>=start_tick))
);
CREATE UNIQUE INDEX resource_asset_one_active_diversion
 ON sw_police.resource_asset_diversion(asset_id) WHERE diversion_state='active';
CREATE INDEX resource_asset_diversion_unit_idx
 ON sw_police.resource_asset_diversion(receiving_unit_id,diversion_state);

CREATE TABLE sw_police.resource_asset_diversion_event (
 diversion_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 diversion_id text NOT NULL REFERENCES sw_police.resource_asset_diversion(diversion_id) ON DELETE RESTRICT,
 event_kind text NOT NULL CHECK(event_kind IN ('diverted','returned')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 evidence_ref text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT
);

CREATE FUNCTION sw_police.guard_resource_asset_diversion_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
 IF current_user<>'sw_police_owner' OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
  RAISE EXCEPTION 'BP09 diversion changes require an owner-controlled writer';
 END IF;
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 diversion records cannot be deleted'; END IF;
 IF (OLD.diversion_id,OLD.asset_id,OLD.origin_unit_id,OLD.receiving_unit_id,OLD.start_tick,
     OLD.expected_return_tick,OLD.actor_ref,OLD.decision_id,OLD.reason,OLD.evidence_ref,
     OLD.source_ref,OLD.source_event_id)
    IS DISTINCT FROM
    (NEW.diversion_id,NEW.asset_id,NEW.origin_unit_id,NEW.receiving_unit_id,NEW.start_tick,
     NEW.expected_return_tick,NEW.actor_ref,NEW.decision_id,NEW.reason,NEW.evidence_ref,
     NEW.source_ref,NEW.source_event_id)
    OR OLD.diversion_state<>'active' OR NEW.diversion_state<>'returned' THEN
  RAISE EXCEPTION 'BP09 diversion origin is immutable and may return only once';
 END IF;
 RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_diversion_guard BEFORE UPDATE OR DELETE ON sw_police.resource_asset_diversion
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_asset_diversion_change();
CREATE TRIGGER resource_asset_diversion_no_truncate BEFORE TRUNCATE ON sw_police.resource_asset_diversion
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_diversion_event_immutable BEFORE UPDATE OR DELETE ON sw_police.resource_asset_diversion_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_diversion_event_no_truncate BEFORE TRUNCATE ON sw_police.resource_asset_diversion_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_DIVERTED','Police resource temporarily diverted to another unit'),
 ('RESOURCE_ASSET_DIVERSION_RETURNED','Police resource returned from temporary unit diversion')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_divert_asset(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_diversion_id text,p_asset_id text,p_origin_unit_id text,p_receiving_unit_id text,
 p_expected_return_tick bigint,p_reason text,p_evidence_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $divert_asset$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_diversion',p_diversion_id,p_expected_tick);
 IF p_origin_unit_id=p_receiving_unit_id OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
  OR p_evidence_ref IS NULL OR p_expected_return_tick IS NOT NULL AND p_expected_return_tick<=p_expected_tick THEN
  RAISE EXCEPTION 'BP09 diversion requires distinct units, a valid return horizon, reason and evidence';
 END IF;
 SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
 attrs:=jsonb_build_object('operation','asset_diversion','diversion_id',p_diversion_id,
  'asset_id',p_asset_id,'origin_unit_id',p_origin_unit_id,'receiving_unit_id',p_receiving_unit_id,
  'expected_return_tick',p_expected_return_tick,'decision_id',p_decision_id,
  'reason',p_reason,'evidence_ref',p_evidence_ref);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'diversion_id'=p_diversion_id AND e.attributes->>'asset_id'=p_asset_id
   AND e.attributes->>'origin_unit_id'=p_origin_unit_id AND e.attributes->>'receiving_unit_id'=p_receiving_unit_id
   AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
   AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 diversion idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 IF asset.lifecycle_state<>'allocated' OR asset.serviceability_state<>'serviceable'
  OR NOT EXISTS(SELECT 1 FROM sw_police.resource_allocation
    WHERE asset_id=p_asset_id AND unit_id=p_origin_unit_id AND status='active')
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_diversion WHERE asset_id=p_asset_id AND diversion_state='active')
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_recall_status WHERE asset_id=p_asset_id)
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_defect_status ds
    JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
    WHERE d.asset_id=p_asset_id AND ds.defect_state IN ('open','work_ordered'))
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_custody WHERE asset_id=p_asset_id AND returned_tick IS NULL)
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_external_loan WHERE asset_id=p_asset_id AND loan_state='open')
  OR EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation WHERE asset_id=p_asset_id AND reservation_state='reserved')
  OR EXISTS(SELECT 1 FROM sw_police.resource_work_order WHERE asset_id=p_asset_id
    AND work_state IN ('open','in_progress','completed_pending_acceptance')) THEN
  RAISE EXCEPTION 'BP09 diversion requires an allocated, serviceable asset free of custody, loan, recall, reservation, defect and repair blockers';
 END IF;
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_DIVERTED',p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
 INSERT INTO sw_police.resource_asset_diversion(
  diversion_id,asset_id,origin_unit_id,receiving_unit_id,start_tick,expected_return_tick,
  diversion_state,actor_ref,decision_id,reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_diversion_id,p_asset_id,p_origin_unit_id,p_receiving_unit_id,p_expected_tick,
  p_expected_return_tick,'active',actor,p_decision_id,p_reason,p_evidence_ref,p_source_ref,event_id);
 INSERT INTO sw_police.resource_asset_diversion_event(
  diversion_id,event_kind,effective_tick,actor_ref,decision_id,reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_diversion_id,'diverted',p_expected_tick,actor,p_decision_id,p_reason,p_evidence_ref,p_source_ref,event_id);
 RETURN event_id;
END
$divert_asset$;

CREATE FUNCTION sw_police.bp09_return_diverted_asset(
 p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
 p_diversion_id text,p_reason text,p_evidence_ref text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $return_diverted_asset$
DECLARE actor text; diversion sw_police.resource_asset_diversion%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
 actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
  'bp09.resources.manage','resource_asset_diversion',p_diversion_id,p_expected_tick);
 IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
  SELECT e.event_id INTO event_id FROM sw_core.simulation_event e WHERE e.idempotency_key=p_idempotency_key
   AND e.source_ref=p_source_ref AND e.world_tick=p_expected_tick
   AND e.attributes->>'diversion_id'=p_diversion_id AND e.attributes->>'actor_ref'=actor
   AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
  IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 diversion return idempotency conflict'; END IF;
  RETURN event_id;
 END IF;
 SELECT * INTO STRICT diversion FROM sw_police.resource_asset_diversion WHERE diversion_id=p_diversion_id FOR UPDATE;
 IF diversion.diversion_state<>'active' OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
  OR p_evidence_ref IS NULL THEN
  RAISE EXCEPTION 'BP09 diversion return requires an active diversion, evidence and reason';
 END IF;
 event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_DIVERSION_RETURNED',p_expected_tick,actor,p_source_ref,p_idempotency_key,
  jsonb_build_object('operation','asset_diversion_return','diversion_id',p_diversion_id,
   'asset_id',diversion.asset_id,'decision_id',p_decision_id,'reason',p_reason,'evidence_ref',p_evidence_ref));
 PERFORM set_config('sw_police.bp09_writer','on',true);
 UPDATE sw_police.resource_asset_diversion SET diversion_state='returned',returned_tick=p_expected_tick,
  returned_by_ref=actor,return_decision_id=p_decision_id,return_reason=p_reason,
  return_evidence_ref=p_evidence_ref,return_source_ref=p_source_ref,return_event_id=event_id
  WHERE diversion_id=p_diversion_id;
 INSERT INTO sw_police.resource_asset_diversion_event(
  diversion_id,event_kind,effective_tick,actor_ref,decision_id,reason,evidence_ref,source_ref,source_event_id
 ) VALUES(p_diversion_id,'returned',p_expected_tick,actor,p_decision_id,p_reason,p_evidence_ref,p_source_ref,event_id);
 RETURN event_id;
END
$return_diverted_asset$;

CREATE VIEW sw_police.resource_asset_effective_assignment AS
SELECT a.asset_id,
 COALESCE(d.receiving_unit_id,al.unit_id) AS effective_unit_id,
 al.unit_id AS owning_unit_id,
 (d.diversion_id IS NOT NULL) AS temporarily_diverted,
 d.diversion_id,d.expected_return_tick,d.diversion_state
FROM sw_police.resource_asset a
LEFT JOIN sw_police.resource_allocation al ON al.asset_id=a.asset_id AND al.status='active'
LEFT JOIN sw_police.resource_asset_diversion d ON d.asset_id=a.asset_id AND d.diversion_state='active';

ALTER TABLE sw_police.resource_asset_diversion OWNER TO sw_police_owner;
ALTER TABLE sw_police.resource_asset_diversion_event OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.guard_resource_asset_diversion_change() OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_divert_asset(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text,text) OWNER TO sw_police_owner;
ALTER FUNCTION sw_police.bp09_return_diverted_asset(uuid,uuid,text,bigint,text,text,text,text,text) OWNER TO sw_police_owner;
REVOKE ALL ON sw_police.resource_asset_diversion,sw_police.resource_asset_diversion_event,
 sw_police.resource_asset_effective_assignment FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_diversion,sw_police.resource_asset_diversion_event,
 sw_police.resource_asset_effective_assignment TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_asset_diversion_change(),
 sw_police.bp09_divert_asset(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text,text),
 sw_police.bp09_return_diverted_asset(uuid,uuid,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_divert_asset(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text,text),
 sw_police.bp09_return_diverted_asset(uuid,uuid,text,bigint,text,text,text,text,text)
 TO sw_game_command;

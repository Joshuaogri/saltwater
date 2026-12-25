-- BP09 controlled loss, damage, recovery, write-off and disposal.
-- Proposal only: not applied to Neon and not acceptance-tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_EXCEPTION_RECORDED','Controlled BP09 asset loss, damage, recovery, write-off or disposal recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_exception_case (
  exception_case_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  case_kind text NOT NULL CHECK (case_kind IN
    ('loss','theft','damage','recovery','write_off','disposal')),
  case_state text NOT NULL CHECK (case_state IN
    ('open','recovered_pending_inspection','written_off','disposed','closed')),
  prior_lifecycle_state text NOT NULL,
  resulting_lifecycle_state text NOT NULL,
  prior_serviceability_state text NOT NULL,
  resulting_serviceability_state text NOT NULL,
  discovered_tick bigint NOT NULL CHECK(discovered_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  related_incident_ref text,
  evidence_ref text,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_exception_asset_history
 ON sw_police.resource_exception_case(asset_id,discovered_tick,exception_case_id);

CREATE FUNCTION sw_police.reject_resource_exception_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp09_exception$
BEGIN
 RAISE EXCEPTION 'resource exception history is append-only';
END
$bp09_exception$;
CREATE TRIGGER resource_exception_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_exception_case
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_exception_mutation();

CREATE OR REPLACE FUNCTION sw_police.record_resource_exception(
 p_exception_case_id text,
 p_asset_id text,
 p_case_kind text,
 p_actor_ref text,
 p_decision_id text,
 p_reason text,
 p_related_incident_ref text,
 p_evidence_ref text,
 p_source_ref text,
 p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_exception$
DECLARE
 v_tick bigint;
 v_asset sw_police.resource_asset%ROWTYPE;
 v_prior sw_core.simulation_event%ROWTYPE;
 v_event_type smallint;
 v_event_id bigint;
 v_prior_lifecycle text;
 v_result_lifecycle text;
 v_prior_serviceability text;
 v_result_serviceability text;
 v_case_state text;
 v_event_kind text;
 v_action text;
 v_attributes jsonb;
BEGIN
 IF length(btrim(coalesce(p_exception_case_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR p_case_kind IS NULL OR p_case_kind NOT IN
  ('loss','theft','damage','recovery','write_off','disposal')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'resource exception requires valid case, asset, action, authority, reason and provenance';
 END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:EXCEPTION:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick
 FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

 v_attributes:=jsonb_build_object(
  'operation','bp09_resource_exception','exception_case_id',p_exception_case_id,
  'asset_id',p_asset_id,'case_kind',p_case_kind,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason,
  'related_incident_ref',p_related_incident_ref,'evidence_ref',p_evidence_ref);

 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:EXCEPTION:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'resource_asset' OR v_prior.attributes->>'asset_id' <> p_asset_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'resource exception idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;

 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_asset_id FOR UPDATE;
 v_prior_lifecycle:=v_asset.lifecycle_state;
 v_prior_serviceability:=v_asset.serviceability_state;

 CASE p_case_kind
 WHEN 'loss' THEN
  IF v_prior_lifecycle IN ('lost','retired','disposed') THEN
   RAISE EXCEPTION 'asset is already lost or permanently out of service';
  END IF;
  v_result_lifecycle:='lost'; v_result_serviceability:='unserviceable';
  v_case_state:='open'; v_event_kind:='lost'; v_action:='resource.asset.report_loss';
 WHEN 'theft' THEN
  IF v_prior_lifecycle IN ('lost','retired','disposed') THEN
   RAISE EXCEPTION 'asset is already lost or permanently out of service';
  END IF;
  v_result_lifecycle:='lost'; v_result_serviceability:='unserviceable';
  v_case_state:='open'; v_event_kind:='lost'; v_action:='resource.asset.report_theft';
 WHEN 'damage' THEN
  IF v_prior_lifecycle IN ('lost','retired','disposed') THEN
   RAISE EXCEPTION 'lost, retired or disposed asset cannot be marked damaged';
  END IF;
  v_result_lifecycle:='quarantined'; v_result_serviceability:='unserviceable';
  v_case_state:='open'; v_event_kind:='serviceability_changed'; v_action:='resource.asset.report_damage';
 WHEN 'recovery' THEN
  IF v_prior_lifecycle<>'lost' THEN
   RAISE EXCEPTION 'only a lost asset can be recovered';
  END IF;
  v_result_lifecycle:='quarantined'; v_result_serviceability:='unknown';
  v_case_state:='recovered_pending_inspection'; v_event_kind:='recovered';
  v_action:='resource.asset.recover';
 WHEN 'write_off' THEN
  IF v_prior_lifecycle IN ('retired','disposed') THEN
   RAISE EXCEPTION 'asset is already retired or disposed';
  END IF;
  v_result_lifecycle:='retired'; v_result_serviceability:='unserviceable';
  v_case_state:='written_off'; v_event_kind:='retired'; v_action:='resource.asset.write_off';
 WHEN 'disposal' THEN
  IF v_prior_lifecycle<>'retired' THEN
   RAISE EXCEPTION 'only a retired or written-off asset may be disposed';
  END IF;
  v_result_lifecycle:='disposed'; v_result_serviceability:='unserviceable';
  v_case_state:='disposed'; v_event_kind:='lifecycle_changed'; v_action:='resource.asset.dispose';
 END CASE;

 IF NOT sw_governance.decision_authorises(
  p_decision_id,p_actor_ref,v_action,'resource_asset',p_asset_id,v_tick
 ) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this resource exception';
 END IF;

 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_EXCEPTION_RECORDED';
 INSERT INTO sw_core.simulation_event(
  event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
 ) VALUES (
  v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  p_asset_id,p_source_ref,v_attributes,'BP09:EXCEPTION:'||p_idempotency_key
 ) RETURNING event_id INTO v_event_id;

 UPDATE sw_police.resource_asset
 SET lifecycle_state=v_result_lifecycle,
     serviceability_state=v_result_serviceability
 WHERE asset_id=p_asset_id;

 INSERT INTO sw_police.resource_asset_event(
  asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
  prior_serviceability_state,resulting_serviceability_state,effective_tick,
  source_event_id,actor_ref,reason,source_ref
 ) VALUES (
  p_asset_id,v_event_kind,v_prior_lifecycle,v_result_lifecycle,
  v_prior_serviceability,v_result_serviceability,v_tick,v_event_id,
  p_actor_ref,p_reason,p_source_ref
 );

 INSERT INTO sw_police.resource_exception_case(
  exception_case_id,asset_id,case_kind,case_state,
  prior_lifecycle_state,resulting_lifecycle_state,
  prior_serviceability_state,resulting_serviceability_state,
  discovered_tick,actor_ref,decision_id,reason,related_incident_ref,
  evidence_ref,source_ref,source_event_id
 ) VALUES (
  p_exception_case_id,p_asset_id,p_case_kind,v_case_state,
  v_prior_lifecycle,v_result_lifecycle,
  v_prior_serviceability,v_result_serviceability,
  v_tick,p_actor_ref,p_decision_id,p_reason,p_related_incident_ref,
  p_evidence_ref,p_source_ref,v_event_id
 );
 RETURN v_event_id;
END
$bp09_exception$;

REVOKE ALL ON sw_police.resource_exception_case FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_exception_case TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_resource_exception(
 text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_resource_exception(
 text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_resource_exception(
 text,text,text,text,text,text,text,text,text,text
) IS 'BP30-authorised, BP37-timed and idempotent loss/theft/damage/recovery/write-off/disposal writer. Recovery remains quarantined pending inspection; write-off and disposal never reactivate an asset.';

COMMIT;

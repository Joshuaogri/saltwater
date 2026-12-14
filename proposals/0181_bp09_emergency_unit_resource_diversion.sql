-- BP09 emergency inter-unit diversion of a serialized unit-pool asset.
-- A diversion temporarily lends operational use; it does not transfer ownership
-- or rewrite the canonical home-unit allocation.
-- Proposal only: not applied to Neon and acceptance tests remain deferred.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_RESOURCE_UNIT_DIVERTED','Police resource temporarily diverted to another unit for an emergency'),
 ('POLICE_RESOURCE_UNIT_DIVERSION_RETURNED','Temporarily diverted police resource returned to its home unit')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_unit_diversion (
 diversion_id text PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
 home_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 receiving_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 home_location_ref text NOT NULL,
 diversion_reason text NOT NULL CHECK(length(btrim(diversion_reason)) BETWEEN 10 AND 1200),
 operational_need_ref text NOT NULL,
 start_tick bigint NOT NULL CHECK(start_tick>=0),
 expected_return_tick bigint NOT NULL CHECK(expected_return_tick>start_tick),
 diversion_state text NOT NULL CHECK(diversion_state IN ('active','returned')),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 returned_tick bigint,
 return_actor_ref text,
 return_decision_id text,
 return_reason text,
 return_source_ref text UNIQUE,
 return_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 CHECK(home_unit_id<>receiving_unit_id),
 CHECK((diversion_state='active' AND returned_tick IS NULL AND return_actor_ref IS NULL
   AND return_decision_id IS NULL AND return_reason IS NULL AND return_source_ref IS NULL
   AND return_event_id IS NULL)
  OR (diversion_state='returned' AND returned_tick IS NOT NULL AND return_actor_ref IS NOT NULL
   AND return_decision_id IS NOT NULL AND return_reason IS NOT NULL
   AND return_source_ref IS NOT NULL AND return_event_id IS NOT NULL
   AND returned_tick>=start_tick))
);
CREATE UNIQUE INDEX resource_asset_one_open_unit_diversion
 ON sw_police.resource_unit_diversion(asset_id) WHERE diversion_state='active';
CREATE INDEX resource_unit_diversion_history_idx
 ON sw_police.resource_unit_diversion(home_unit_id,receiving_unit_id,start_tick DESC);

CREATE TABLE sw_police.resource_unit_diversion_event (
 diversion_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 diversion_id text NOT NULL REFERENCES sw_police.resource_unit_diversion(diversion_id),
 event_kind text NOT NULL CHECK(event_kind IN ('diverted','returned')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE TRIGGER resource_unit_diversion_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_unit_diversion_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE FUNCTION sw_police.guard_resource_unit_diversion_update()
RETURNS trigger LANGUAGE plpgsql AS $diversion_guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'diversion records cannot be deleted'; END IF;
 IF (to_jsonb(NEW)-ARRAY['diversion_state','returned_tick','return_actor_ref',
   'return_decision_id','return_reason','return_source_ref','return_event_id'])
  IS DISTINCT FROM
  (to_jsonb(OLD)-ARRAY['diversion_state','returned_tick','return_actor_ref',
   'return_decision_id','return_reason','return_source_ref','return_event_id']) THEN
  RAISE EXCEPTION 'diversion grant facts are immutable';
 END IF;
 IF OLD.diversion_state<>'active' OR NEW.diversion_state<>'returned' THEN
  RAISE EXCEPTION 'only an active diversion may be returned';
 END IF;
 RETURN NEW;
END
$diversion_guard$;
CREATE TRIGGER resource_unit_diversion_update_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_unit_diversion
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_unit_diversion_update();

CREATE FUNCTION sw_police.divert_resource_asset_to_unit(
 p_diversion_id text,p_asset_id text,p_receiving_unit_id text,
 p_operational_need_ref text,p_expected_return_tick bigint,
 p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $divert_resource$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_alloc sw_police.resource_allocation%ROWTYPE;
 v_event_type smallint; v_event_id bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_diversion_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_receiving_unit_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_operational_need_ref,''))) NOT BETWEEN 1 AND 200
 OR p_expected_return_tick IS NULL
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'emergency diversion requires asset, receiving unit, operational need, return tick, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:UNIT-DIVERT:'||p_idempotency_key,9181));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_expected_return_tick<=v_tick THEN
  RAISE EXCEPTION 'expected return tick must be in the future';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_emergency_unit_diversion',
  'diversion_id',p_diversion_id,'asset_id',p_asset_id,
  'receiving_unit_id',p_receiving_unit_id,'operational_need_ref',p_operational_need_ref,
  'expected_return_tick',p_expected_return_tick,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:UNIT-DIVERT:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'unit diversion idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_asset_id FOR UPDATE;
 SELECT * INTO STRICT v_alloc FROM sw_police.resource_allocation
 WHERE asset_id=p_asset_id AND status='active' AND effective_to_tick IS NULL
  AND allocation_type='unit_pool' FOR UPDATE;
 PERFORM 1 FROM sw_police.unit_profile WHERE unit_id=p_receiving_unit_id FOR SHARE;
 IF NOT FOUND OR p_receiving_unit_id=v_alloc.unit_id THEN
  RAISE EXCEPTION 'receiving unit must exist and differ from the home unit';
 END IF;
 IF v_asset.lifecycle_state<>'allocated' OR v_asset.serviceability_state<>'serviceable'
 OR v_asset.location_ref<>'SWPS-UNIT-POOL:'||v_alloc.unit_id THEN
  RAISE EXCEPTION 'only serviceable assets physically available in their home unit pool may be diverted';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_custody c
  WHERE c.asset_id=p_asset_id AND c.returned_tick IS NULL) THEN
  RAISE EXCEPTION 'asset under named personnel custody cannot be diverted';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation r
  WHERE r.asset_id=p_asset_id AND r.reservation_state='active'
   AND r.effective_from_tick<=v_tick AND r.expires_tick>v_tick) THEN
  RAISE EXCEPTION 'reserved asset cannot be diverted; release reservation first';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_external_loan x
  WHERE x.asset_id=p_asset_id AND x.loan_state='open') THEN
  RAISE EXCEPTION 'externally loaned asset cannot be diverted';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.emergency_divert','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit emergency asset diversion';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='POLICE_RESOURCE_UNIT_DIVERTED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  p_asset_id,p_source_ref,v_attrs,'BP09:UNIT-DIVERT:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_unit_diversion(diversion_id,asset_id,home_unit_id,
  receiving_unit_id,home_location_ref,diversion_reason,operational_need_ref,
  start_tick,expected_return_tick,diversion_state,actor_ref,decision_id,
  source_ref,source_event_id)
 VALUES(p_diversion_id,p_asset_id,v_alloc.unit_id,p_receiving_unit_id,
  v_asset.location_ref,p_reason,p_operational_need_ref,v_tick,p_expected_return_tick,
  'active',p_actor_ref,p_decision_id,p_source_ref,v_event_id);
 INSERT INTO sw_police.resource_unit_diversion_event(diversion_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_diversion_id,'diverted',v_tick,p_actor_ref,p_decision_id,p_reason,
  p_source_ref||':EVENT',v_event_id);
 UPDATE sw_police.resource_asset SET location_ref='SWPS-UNIT-DIVERSION:'||p_diversion_id
 WHERE asset_id=p_asset_id;
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(p_asset_id,'moved',v_asset.lifecycle_state,v_asset.lifecycle_state,
  v_asset.serviceability_state,v_asset.serviceability_state,v_tick,v_event_id,
  p_actor_ref,p_reason,p_source_ref);
 RETURN v_event_id;
END
$divert_resource$;

CREATE FUNCTION sw_police.return_diverted_resource_asset(
 p_diversion_id text,p_actor_ref text,p_decision_id text,p_reason text,
 p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $return_diverted_resource$
DECLARE
 v_tick bigint; v_diversion sw_police.resource_unit_diversion%ROWTYPE;
 v_asset sw_police.resource_asset%ROWTYPE;
 v_event_type smallint; v_event_id bigint;
 v_prior sw_core.simulation_event%ROWTYPE; v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_diversion_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'diversion return requires record, reason, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:UNIT-DIVERT-RETURN:'||p_idempotency_key,9182));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_return_unit_diversion',
  'diversion_id',p_diversion_id,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:UNIT-DIVERT-RETURN:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'diversion return idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_diversion FROM sw_police.resource_unit_diversion
 WHERE diversion_id=p_diversion_id FOR UPDATE;
 IF v_diversion.diversion_state<>'active' THEN
  RAISE EXCEPTION 'diversion is already closed';
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=v_diversion.asset_id FOR UPDATE;
 IF v_asset.lifecycle_state<>'allocated'
 OR v_asset.location_ref<>'SWPS-UNIT-DIVERSION:'||p_diversion_id THEN
  RAISE EXCEPTION 'asset state or location changed during diversion; reconcile before return';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.emergency_divert.return','resource_asset',v_asset.asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit diversion return';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='POLICE_RESOURCE_UNIT_DIVERSION_RETURNED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  v_asset.asset_id,p_source_ref,v_attrs,'BP09:UNIT-DIVERT-RETURN:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_unit_diversion SET diversion_state='returned',
  returned_tick=v_tick,return_actor_ref=p_actor_ref,return_decision_id=p_decision_id,
  return_reason=p_reason,return_source_ref=p_source_ref,return_event_id=v_event_id
 WHERE diversion_id=p_diversion_id;
 INSERT INTO sw_police.resource_unit_diversion_event(diversion_id,event_kind,
  effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_diversion_id,'returned',v_tick,p_actor_ref,p_decision_id,p_reason,
  p_source_ref||':EVENT',v_event_id);
 UPDATE sw_police.resource_asset SET location_ref=v_diversion.home_location_ref
 WHERE asset_id=v_asset.asset_id;
 INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,
  prior_lifecycle_state,resulting_lifecycle_state,prior_serviceability_state,
  resulting_serviceability_state,effective_tick,source_event_id,actor_ref,reason,source_ref)
 VALUES(v_asset.asset_id,'moved',v_asset.lifecycle_state,v_asset.lifecycle_state,
  v_asset.serviceability_state,v_asset.serviceability_state,v_tick,v_event_id,
  p_actor_ref,p_reason,p_source_ref);
 RETURN v_event_id;
END
$return_diverted_resource$;

CREATE VIEW sw_police.resource_unit_diversion_status AS
SELECT d.diversion_id,d.asset_id,d.home_unit_id,d.receiving_unit_id,
 d.start_tick,d.expected_return_tick,d.diversion_state,s.world_tick,
 CASE WHEN d.diversion_state='returned' THEN 'returned'
  WHEN d.expected_return_tick<=s.world_tick THEN 'overdue'
  ELSE 'active' END AS effective_status
FROM sw_police.resource_unit_diversion d
CROSS JOIN sw_runtime.state s WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_unit_diversion,
 sw_police.resource_unit_diversion_event,sw_police.resource_unit_diversion_status
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_unit_diversion,
 sw_police.resource_unit_diversion_event,sw_police.resource_unit_diversion_status
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.divert_resource_asset_to_unit(
 text,text,text,text,bigint,text,text,text,text,text
),sw_police.return_diverted_resource_asset(text,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.divert_resource_asset_to_unit(
 text,text,text,text,bigint,text,text,text,text,text
),sw_police.return_diverted_resource_asset(text,text,text,text,text,text)
 TO sw_game_command;

COMMENT ON TABLE sw_police.resource_unit_diversion IS
 'Temporary emergency operational use by another unit. Canonical home-unit allocation and ownership remain unchanged; overdue status is derived from BP37 world tick.';
COMMIT;

-- BP09 controlled serialized-asset movement.
-- Proposal only: not a production migration and not applied to Neon.
-- Uses BP30 authority, BP37 world time and the existing BP09 append-only asset event ledger.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.move_resource_asset(
  p_asset_id text,
  p_destination_ref text,
  p_actor_ref text,
  p_decision_id text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_move$
DECLARE
  v_tick bigint;
  v_asset sw_police.resource_asset%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_prior_event sw_core.simulation_event%ROWTYPE;
  v_attributes jsonb;
BEGIN
  IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_destination_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 asset movement requires asset, destination, authorised actor, decision and provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP09:ASSET:MOVE:'||p_idempotency_key,9009)
  );

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;

  v_attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_move',
    'asset_id',p_asset_id,
    'destination_ref',p_destination_ref,
    'actor_ref',p_actor_ref,
    'decision_id',p_decision_id,
    'reason',p_reason
  );

  SELECT * INTO v_prior_event
  FROM sw_core.simulation_event
  WHERE idempotency_key='BP09:ASSET:MOVE:'||p_idempotency_key;

  IF FOUND THEN
    IF v_prior_event.subject_kind<>'resource_asset'
       OR v_prior_event.subject_ref <> p_asset_id
       OR v_prior_event.source_ref<>p_source_ref
       OR v_prior_event.attributes<>v_attributes THEN
      RAISE EXCEPTION 'BP09 asset movement idempotency key conflicts with a different request';
    END IF;
    RETURN v_prior_event.event_id;
  END IF;

  SELECT * INTO STRICT v_asset
  FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id
  FOR UPDATE;

  IF v_asset.lifecycle_state IN ('lost','retired','disposed') THEN
    RAISE EXCEPTION 'lost, retired or disposed assets cannot be moved as operational resources';
  END IF;
  IF v_asset.location_ref=p_destination_ref THEN
    RAISE EXCEPTION 'resource asset is already recorded at the requested destination';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.move',
    'resource_asset',p_asset_id,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this asset movement';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='RESOURCE_ASSET_MOVED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
    p_asset_id,p_source_ref,v_attributes,'BP09:ASSET:MOVE:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  UPDATE sw_police.resource_asset
  SET location_ref=p_destination_ref
  WHERE asset_id=p_asset_id;

  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,
    prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,
    effective_tick,source_event_id,actor_ref,reason,source_ref
  ) VALUES (
    p_asset_id,'moved',
    v_asset.lifecycle_state,v_asset.lifecycle_state,
    v_asset.serviceability_state,v_asset.serviceability_state,
    v_tick,v_event_id,p_actor_ref,p_reason,p_source_ref
  );

  RETURN v_event_id;
END
$bp09_move$;

REVOKE INSERT,UPDATE,DELETE,TRUNCATE ON sw_police.resource_asset,
  sw_police.resource_asset_event
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset,
  sw_police.resource_asset_event
  TO sw_game_readonly,sw_game_command;

REVOKE ALL ON FUNCTION sw_police.move_resource_asset(
  text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.move_resource_asset(
  text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.move_resource_asset(
  text,text,text,text,text,text,text
) IS
  'Controlled BP09 serialized asset movement. Requires a running player-present simulation and a current BP30 decision scoped to the asset. Updates the current location and appends a simulation event plus immutable BP09 asset history in one transaction. Idempotent; no direct table write is granted.';

COMMIT;

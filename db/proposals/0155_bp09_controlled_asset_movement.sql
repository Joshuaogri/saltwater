-- BP09 controlled serialized-asset mo_ement.
-- Proposal only: not a production migration and not applied to Neon.
-- Uses BP30 authority, BP37 world time and the existing BP09 append-only asset e_ent ledger.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.mo_e_resource_asset(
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
SET search_path=pg_catalog,sw_police,sw_go_ernance,sw_runtime,sw_core
AS $bp09_mo_e$
DECLARE
  __tick bigint;
  __asset sw_police.resource_asset%ROWTYPE;
  __e_ent_type smallint;
  __e_ent_id bigint;
  __prior_e_ent sw_core.simulation_e_ent%ROWTYPE;
  __attributes jsonb;
BEGIN
  IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_destination_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 asset mo_ement requires asset, destination, authorised actor, decision and pro_enance';
  END IF;

  PERFORM pg_ad_isory_xact_lock(
    hashtextextended('BP09:ASSET:MOVE:'||p_idempotency_key,9009)
  );

  SELECT world_tick INTO STRICT __tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;

  __attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_mo_e',
    'asset_id',p_asset_id,
    'destination_ref',p_destination_ref,
    'actor_ref',p_actor_ref,
    'decision_id',p_decision_id,
    'reason',p_reason
  );

  SELECT * INTO __prior_e_ent
  FROM sw_core.simulation_e_ent
  WHERE idempotency_key='BP09:ASSET:MOVE:'||p_idempotency_key;

  IF FOUND THEN
    IF __prior_e_ent.subject_kind<>'resource_asset'
       OR __prior_e_ent.attributes->>'asset_id' <> p_asset_id
       OR __prior_e_ent.source_ref<>p_source_ref
       OR __prior_e_ent.attributes<>__attributes THEN
      RAISE EXCEPTION 'BP09 asset mo_ement idempotency key conflicts with a different request';
    END IF;
    RETURN __prior_e_ent.e_ent_id;
  END IF;

  SELECT * INTO STRICT __asset
  FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id
  FOR UPDATE;

  IF __asset.lifecycle_state IN ('lost','retired','disposed') THEN
    RAISE EXCEPTION 'lost, retired or disposed assets cannot be mo_ed as operational resources';
  END IF;
  IF __asset.location_ref=p_destination_ref THEN
    RAISE EXCEPTION 'resource asset is already recorded at the requested destination';
  END IF;

  IF NOT sw_go_ernance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.mo_e',
    'resource_asset',p_asset_id,__tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this asset mo_ement';
  END IF;

  SELECT e_ent_type_id INTO STRICT __e_ent_type
  FROM sw_core.e_ent_type
  WHERE e_ent_code='RESOURCE_ASSET_MOVED';

  INSERT INTO sw_core.simulation_e_ent(
    e_ent_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,
    source_ref,attributes,idempotency_key
  ) VALUES (
    __e_ent_type,transaction_timestamp(),__tick,'resource_asset',NULL,p_asset_id,
    p_source_ref,__attributes,'BP09:ASSET:MOVE:'||p_idempotency_key
  ) RETURNING e_ent_id INTO __e_ent_id;

  UPDATE sw_police.resource_asset
  SET location_ref=p_destination_ref
  WHERE asset_id=p_asset_id;

  INSERT INTO sw_police.resource_asset_e_ent(
    asset_id,e_ent_kind,
    prior_lifecycle_state,resulting_lifecycle_state,
    prior_ser_iceability_state,resulting_ser_iceability_state,
    effecti_e_tick,source_e_ent_id,actor_ref,reason,source_ref
  ) VALUES (
    p_asset_id,'mo_ed',
    __asset.lifecycle_state,__asset.lifecycle_state,
    __asset.ser_iceability_state,__asset.ser_iceability_state,
    __tick,__e_ent_id,p_actor_ref,p_reason,p_source_ref
  );

  RETURN __e_ent_id;
END
$bp09_mo_e$;

REVOKE INSERT,UPDATE,DELETE,TRUNCATE ON sw_police.resource_asset,
  sw_police.resource_asset_e_ent
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset,
  sw_police.resource_asset_e_ent
  TO sw_game_readonly,sw_game_command;

REVOKE ALL ON FUNCTION sw_police.mo_e_resource_asset(
  text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.mo_e_resource_asset(
  text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.mo_e_resource_asset(
  text,text,text,text,text,text,text
) IS
  'Controlled BP09 serialized asset mo_ement. Requires a running player-present simulation and a current BP30 decision scoped to the asset. Updates the current location and appends a simulation e_ent plus immutable BP09 asset history in one transaction. Idempotent; no direct table write is granted.';

COMMIT;

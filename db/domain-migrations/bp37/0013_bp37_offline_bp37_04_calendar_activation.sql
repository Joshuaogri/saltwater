-- Allow the specifically user-approved BP37-04 Gregorian UTC calendar to be
-- activated at stopped, player-absent tick zero without advancing the world.
BEGIN;
CREATE OR REPLACE FUNCTION sw_runtime.activate_temporal_configuration(p_configuration_id text, p_configuration_version integer, p_expected_world_tick bigint, p_idempotency_key text, p_actor_ref text, p_approval_ref text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_runtime', 'sw_core'
AS $function$
DECLARE
  state_row sw_runtime.state%ROWTYPE;
  config_row sw_runtime.temporal_configuration%ROWTYPE;
  prior sw_runtime.temporal_configuration_activation%ROWTYPE;
  event_type smallint;
  new_event_id bigint;
BEGIN
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR NOT (
    (state_row.state=2 AND state_row.player_present AND NOT state_row.bootstrap_open)
    OR (
      state_row.state=0 AND NOT state_row.player_present
      AND NOT state_row.bootstrap_open AND state_row.world_tick=0
      AND p_configuration_id='saltwater-gregorian'
      AND p_configuration_version=1
      AND p_actor_ref='domain:opening-establishment'
      AND p_approval_ref='BP30:OPENING:DECISION:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1'
    )
  ) THEN
    RAISE EXCEPTION 'temporal configuration activation requires running player-present runtime or the approved stopped, player-absent BP37-04 tick-zero calendar activation';
  END IF;
  IF p_idempotency_key IS NULL OR length(p_idempotency_key) NOT BETWEEN 1 AND 128
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'activation idempotency key and provenance are required';
  END IF;
  SELECT * INTO config_row FROM sw_runtime.temporal_configuration
    WHERE configuration_id=p_configuration_id
      AND configuration_version=p_configuration_version;
  IF NOT FOUND OR config_row.content_sha256<>
      encode(public.digest(convert_to(config_row.canonical_payload,'UTF8'),'sha256'),'hex') THEN
    RAISE EXCEPTION 'temporal configuration is missing or its fingerprint is invalid';
  END IF;
  SELECT * INTO prior FROM sw_runtime.temporal_configuration_activation
    WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF (prior.configuration_id,prior.configuration_version,prior.content_sha256,
        prior.activated_tick,prior.actor_ref,prior.approval_ref)
       IS DISTINCT FROM
       (p_configuration_id,p_configuration_version,config_row.content_sha256,
        p_expected_world_tick,p_actor_ref,p_approval_ref) THEN
      RAISE EXCEPTION 'activation idempotency key conflicts with prior activation';
    END IF;
    RETURN prior.activation_event_id;
  END IF;
  IF p_expected_world_tick IS NULL OR p_expected_world_tick<>state_row.world_tick THEN
    RAISE EXCEPTION 'temporal configuration activation tick is stale';
  END IF;
  IF NOT sw_governance.decision_authorises(
       p_approval_ref,p_actor_ref,'activate_temporal_configuration',
       'temporal_configuration',p_configuration_id||':'||p_configuration_version::text,
       state_row.world_tick
     ) THEN
    RAISE EXCEPTION 'temporal configuration activation requires an approved BP30 decision';
  END IF;
  SELECT event_type_id INTO event_type FROM sw_core.event_type
    WHERE event_code='TEMPORAL_CONFIGURATION_ACTIVATED';
  IF event_type IS NULL THEN RAISE EXCEPTION 'temporal activation event type is missing'; END IF;
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,source_ref,attributes
  ) VALUES (
    event_type,transaction_timestamp(),state_row.world_tick,
    'temporal-config:'||p_idempotency_key,'bp37.temporal-configuration',
    jsonb_build_object('configuration_id',p_configuration_id,
      'configuration_version',p_configuration_version,
      'content_sha256',config_row.content_sha256)
  ) RETURNING event_id INTO new_event_id;
  PERFORM set_config('sw_runtime.temporal_configuration_authorized','on',true);
  INSERT INTO sw_runtime.active_temporal_configuration(
    singleton,configuration_id,configuration_version,activated_tick,
    activation_event_id,actor_ref,approval_ref
  ) VALUES (1,p_configuration_id,p_configuration_version,state_row.world_tick,
    new_event_id,p_actor_ref,p_approval_ref)
  ON CONFLICT(singleton) DO UPDATE SET
    configuration_id=EXCLUDED.configuration_id,
    configuration_version=EXCLUDED.configuration_version,
    activated_tick=EXCLUDED.activated_tick,
    activation_event_id=EXCLUDED.activation_event_id,
    actor_ref=EXCLUDED.actor_ref,
    approval_ref=EXCLUDED.approval_ref;
  PERFORM set_config('sw_runtime.temporal_configuration_authorized','off',true);
  INSERT INTO sw_runtime.temporal_configuration_activation(
    idempotency_key,configuration_id,configuration_version,content_sha256,
    activated_tick,activation_event_id,actor_ref,approval_ref
  ) VALUES (
    p_idempotency_key,p_configuration_id,p_configuration_version,
    config_row.content_sha256,state_row.world_tick,new_event_id,p_actor_ref,p_approval_ref
  );
  UPDATE sw_runtime.state SET last_event_id=new_event_id WHERE singleton=1;
  RETURN new_event_id;
END
$function$
;
COMMIT;

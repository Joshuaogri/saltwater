-- BP37-03 temporal configuration registry and activation acceptance.
-- Disposable PostgreSQL only. All fixtures roll back.
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

DO $bp37$
DECLARE
  cfg jsonb := jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id','fixture-temporal',
    'configuration_version',1,
    'epoch_tick',0,
    'ticks_per_day',100,
    'calendar',jsonb_build_object('calendar_id','fixture-calendar','version',1,
      'epoch_year',100,'month_cycle',jsonb_build_array(jsonb_build_array(30,30,30))),
    'timezone',jsonb_build_object('timezone_id','fixture-zone','version',1,
      'initial_offset_ticks',0,'transitions','[]'::jsonb)
  );
  fingerprint text;
  replay_fingerprint text;
  v_event_id bigint;
  v2_event_id bigint;
  replay_event_id bigint;
  v_checkpoint_id uuid;
  checkpoint_report jsonb;
  tick bigint;
  blocked boolean:=false;
BEGIN
  UPDATE sw_runtime.state SET state=1,player_present=false
    WHERE singleton=1 AND state IN (0,4,5);
  UPDATE sw_runtime.state SET bootstrap_open=false
    WHERE singleton=1 AND bootstrap_open=true;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  SELECT world_tick INTO tick FROM sw_runtime.state WHERE singleton=1;
  BEGIN
    PERFORM sw_runtime.capture_checkpoint_manifest(
      'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP37-03'
    );
    RAISE EXCEPTION 'checkpoint capture accepted a missing active calendar';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='checkpoint capture accepted a missing active calendar' THEN RAISE; END IF;
    IF SQLERRM<>'checkpoint capture requires a valid active temporal configuration' THEN RAISE; END IF;
  END;

  fingerprint:=sw_runtime.register_temporal_configuration(
    'fixture-temporal',1,cfg,'test:operator','approval:BP37-03','fixture:source'
  );
  replay_fingerprint:=sw_runtime.register_temporal_configuration(
    'fixture-temporal',1,cfg,'test:operator','approval:BP37-03','fixture:source'
  );
  IF fingerprint<>replay_fingerprint OR length(fingerprint)<>64 THEN
    RAISE EXCEPTION 'configuration registration is not fingerprint-stable and idempotent';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.temporal_configuration
      WHERE configuration_id='fixture-temporal' AND configuration_version=1)<>1 THEN
    RAISE EXCEPTION 'idempotent registration created duplicate configuration rows';
  END IF;

  BEGIN
    PERFORM sw_runtime.register_temporal_configuration(
      'fixture-temporal',1,cfg||jsonb_build_object('epoch_tick',1),
      'test:operator','approval:BP37-03','fixture:conflict'
    );
    RAISE EXCEPTION 'conflicting configuration version was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='conflicting configuration version was accepted' THEN RAISE; END IF;
  END;

  v_event_id:=sw_runtime.activate_temporal_configuration(
    'fixture-temporal',1,tick,'bp37-fixture-activation',
    'test:operator','approval:BP37-03'
  );
  replay_event_id:=sw_runtime.activate_temporal_configuration(
    'fixture-temporal',1,tick,'bp37-fixture-activation',
    'test:operator','approval:BP37-03'
  );
  IF v_event_id<>replay_event_id THEN RAISE EXCEPTION 'activation replay created a second event'; END IF;
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>tick THEN
    RAISE EXCEPTION 'configuration activation advanced the simulation clock';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.active_temporal_configuration a
    WHERE a.singleton=1 AND a.configuration_id='fixture-temporal'
      AND a.configuration_version=1 AND a.activated_tick=tick
      AND a.activation_event_id=v_event_id) THEN
    RAISE EXCEPTION 'active temporal configuration reference is incorrect';
  END IF;
  IF (SELECT count(*) FROM sw_runtime.temporal_configuration_activation
      WHERE idempotency_key='bp37-fixture-activation')<>1 THEN
    RAISE EXCEPTION 'activation history is not idempotent';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.get_active_temporal_configuration() a
      WHERE a.configuration_id='fixture-temporal' AND a.configuration_version=1
        AND a.content_sha256=fingerprint AND a.activation_event_id=v_event_id) THEN
    RAISE EXCEPTION 'active configuration reader did not return verified configuration';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_core.simulation_event se
      WHERE se.event_id=v_event_id AND se.world_tick=tick
        AND event_type_id=(SELECT event_type_id FROM sw_core.event_type
          WHERE event_code='TEMPORAL_CONFIGURATION_ACTIVATED')) THEN
    RAISE EXCEPTION 'activation event was not recorded at the committed world tick';
  END IF;
  IF (SELECT last_event_id FROM sw_runtime.state WHERE singleton=1)<>v_event_id THEN
    RAISE EXCEPTION 'runtime event watermark was not advanced to activation event';
  END IF;
  v_checkpoint_id:=sw_runtime.capture_checkpoint_manifest(
    'disposable-ci','saltwater','main','saltwater_test','test:operator','approval:BP37-03'
  );
  checkpoint_report:=sw_runtime.validate_checkpoint_manifest(v_checkpoint_id);
  IF checkpoint_report->'gates'->'temporal_configuration'->>'status'<>'pass' THEN
    RAISE EXCEPTION 'checkpoint did not pin the active temporal configuration: %',checkpoint_report;
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_runtime.checkpoint_manifest m
      WHERE m.checkpoint_id=v_checkpoint_id
        AND m.temporal_configuration_id='fixture-temporal'
        AND m.temporal_configuration_version=1
        AND m.temporal_configuration_sha256=fingerprint
        AND m.temporal_configuration_activated_tick=tick
        AND m.temporal_configuration_activation_event_id=v_event_id) THEN
    RAISE EXCEPTION 'checkpoint manifest omitted temporal configuration identity';
  END IF;
  PERFORM sw_runtime.register_temporal_configuration(
    'fixture-temporal',2,
    jsonb_set(cfg,'{configuration_version}','2'::jsonb),
    'test:operator','approval:BP37-03','fixture:source-v2'
  );
  v2_event_id:=sw_runtime.activate_temporal_configuration(
    'fixture-temporal',2,tick,'bp37-fixture-activation-v2',
    'test:operator','approval:BP37-03'
  );
  checkpoint_report:=sw_runtime.validate_checkpoint_manifest(v_checkpoint_id);
  IF checkpoint_report->'gates'->'temporal_configuration'->>'status'<>'fail' THEN
    RAISE EXCEPTION 'checkpoint did not reject a different active calendar version: %',checkpoint_report;
  END IF;
  BEGIN
    PERFORM sw_runtime.activate_temporal_configuration(
      'fixture-temporal',1,tick+1,'bp37-stale-tick-activation',
      'test:operator','approval:BP37-03'
    );
    RAISE EXCEPTION 'stale activation tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='stale activation tick was accepted' THEN RAISE; END IF;
    IF SQLERRM<>'temporal configuration activation tick is stale' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_runtime.temporal_configuration SET actor_ref='tampered'
      WHERE configuration_id='fixture-temporal' AND configuration_version=1;
    RAISE EXCEPTION 'registered temporal configuration was mutable';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='registered temporal configuration was mutable' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE sw_runtime.active_temporal_configuration SET configuration_version=2
      WHERE singleton=1;
    RAISE EXCEPTION 'active temporal configuration accepted an uncontrolled write';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='active temporal configuration accepted an uncontrolled write' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_runtime.temporal_configuration_activation
      WHERE idempotency_key='bp37-fixture-activation';
    RAISE EXCEPTION 'activation history was mutable';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='activation history was mutable' THEN RAISE; END IF;
  END;

  UPDATE sw_runtime.state SET state=3 WHERE singleton=1;
  BEGIN
    PERFORM sw_runtime.activate_temporal_configuration(
      'fixture-temporal',1,tick,'bp37-paused-activation',
      'test:operator','approval:BP37-03'
    );
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='temporal configuration activation requires running player-present runtime' THEN
      blocked:=true;
    ELSE RAISE; END IF;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'activation was not blocked while paused'; END IF;
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  replay_event_id:=sw_runtime.activate_temporal_configuration(
    'fixture-temporal',2,tick,'bp37-fixture-activation-v2',
    'test:operator','approval:BP37-03'
  );
  IF replay_event_id<>v2_event_id THEN
    RAISE EXCEPTION 'activation idempotency failed after the world tick advanced';
  END IF;
END
$bp37$;

SELECT relname,pg_relation_size(c.oid) AS heap_bytes,
  pg_indexes_size(c.oid) AS index_bytes,
  pg_total_relation_size(c.oid) AS total_bytes
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='sw_runtime'
  AND c.relname IN ('temporal_configuration','active_temporal_configuration',
                    'temporal_configuration_activation')
ORDER BY c.relname;

ROLLBACK;

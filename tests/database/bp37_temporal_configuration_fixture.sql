\set ON_ERROR_STOP on
-- Deterministic disposable-only calendar fixture for BP05 Chief-term tests.
SET ROLE sw_runtime_owner;
DO $fixture$
DECLARE
  v_payload jsonb;
  v_canonical text;
  v_hash text;
  v_event_type smallint;
  v_event_id bigint;
BEGIN
  v_payload:=jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id','saltwater.test.360day',
    'configuration_version',1,
    'epoch_tick',0,
    'ticks_per_day',24,
    'calendar',jsonb_build_object(
      'calendar_id','SW-360-DAY',
      'version',1,
      'epoch_year',1,
      'month_cycle',jsonb_build_array(
        jsonb_build_array(30,30,30,30,30,30,30,30,30,30,30,30)
      )
    ),
    'timezone',jsonb_build_object('initial_offset_ticks',0,'transitions',jsonb_build_array())
  );
  v_canonical:=v_payload::text;
  v_hash:=encode(public.digest(convert_to(v_canonical,'UTF8'),'sha256'),'hex');
  INSERT INTO sw_runtime.temporal_configuration(
    configuration_id,configuration_version,payload,canonical_payload,content_sha256,
    actor_ref,approval_ref,source_ref
  ) VALUES (
    'saltwater.test.360day',1,v_payload,v_canonical,v_hash,
    'fixture:bp37','BP37-DISPOSABLE-FIXTURE','tests/database/bp37_temporal_configuration_fixture.sql'
  );
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='TEMPORAL_CONFIGURATION_ACTIVATED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,source_ref,attributes
  ) VALUES (
    v_event_type,transaction_timestamp(),0,'fixture:bp37:calendar:activated',
    'bp37.disposable.fixture',
    jsonb_build_object('configuration_id','saltwater.test.360day','configuration_version',1,'content_sha256',v_hash)
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_runtime.temporal_configuration_activation(
    idempotency_key,configuration_id,configuration_version,content_sha256,
    activated_tick,activation_event_id,actor_ref,approval_ref
  ) VALUES (
    'fixture:bp37:calendar:activation','saltwater.test.360day',1,v_hash,
    0,v_event_id,'fixture:bp37','BP37-DISPOSABLE-FIXTURE'
  );
END
$fixture$;
RESET ROLE;

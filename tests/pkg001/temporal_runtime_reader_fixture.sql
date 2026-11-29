-- Persist a synthetic active calendar for the disposable runtime-reader integration test.
-- This database is created for CI and is discarded after the workflow.
BEGIN;

UPDATE sw_runtime.state SET state=1,player_present=false
  WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;

DO $bp37$
DECLARE
  tick bigint;
  cfg jsonb:=jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id','ci-runtime-calendar',
    'configuration_version',1,
    'epoch_tick',0,
    'ticks_per_day',100,
    'calendar',jsonb_build_object(
      'calendar_id','ci-calendar','version',1,'epoch_year',100,
      'month_cycle',jsonb_build_array(jsonb_build_array(30,30,30))
    ),
    'timezone',jsonb_build_object(
      'timezone_id','ci-zone','version',1,'initial_offset_ticks',0,
      'transitions','[]'::jsonb
    )
  );
BEGIN
  SELECT world_tick INTO tick FROM sw_runtime.state WHERE singleton=1;
  PERFORM sw_runtime.register_temporal_configuration(
    'ci-runtime-calendar',1,cfg,'npc:ci-fixture','game:bp37-test','fixture:runtime-reader'
  );
  PERFORM sw_runtime.activate_temporal_configuration(
    'ci-runtime-calendar',1,tick,'ci-runtime-calendar-activation',
    'npc:ci-fixture','game:bp37-test'
  );
END
$bp37$;

COMMIT;

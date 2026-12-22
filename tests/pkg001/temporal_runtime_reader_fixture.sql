-- Deterministic approved Saltwater Gregorian calendar fixture for disposable CI only.
-- World tick 0 is 2026-01-01 00:00; one world tick represents one fictional minute.
-- UTC+0 has no daylight-saving transitions. No production calendar is activated here.
BEGIN;

UPDATE sw_runtime.state SET state=1,player_present=false
  WHERE singleton=1 AND state IN (0,4,5);
UPDATE sw_runtime.state SET bootstrap_open=false
  WHERE singleton=1 AND bootstrap_open=true;
UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;

DO $bp37_gregorian_fixture$
DECLARE
  tick bigint;
  cycle jsonb;
  cfg jsonb;
BEGIN
  SELECT world_tick INTO STRICT tick FROM sw_runtime.state WHERE singleton=1;
  SELECT jsonb_agg(months ORDER BY y)
    INTO cycle
  FROM generate_series(2026,2425) AS years(y)
  CROSS JOIN LATERAL (
    SELECT jsonb_agg(
      CASE
        WHEN m=2 THEN CASE WHEN (y%4=0 AND (y%100<>0 OR y%400=0)) THEN 29 ELSE 28 END
        WHEN m IN (4,6,9,11) THEN 30
        ELSE 31
      END ORDER BY m
    ) AS months
    FROM generate_series(1,12) AS months(m)
  ) month_shapes;
  cfg:=jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id','saltwater-gregorian',
    'configuration_version',1,
    'epoch_tick',0,
    'ticks_per_day',1440,
    'calendar',jsonb_build_object(
      'calendar_id','saltwater-gregorian','version',1,'epoch_year',2026,
      'month_cycle',cycle,
      'weekday_names',jsonb_build_array('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'),
      'weekday_epoch_index',3
    ),
    'timezone',jsonb_build_object(
      'timezone_id','UTC','version',1,'initial_offset_ticks',0,'transitions','[]'::jsonb
    )
  );
  PERFORM sw_runtime.register_temporal_configuration(
    'saltwater-gregorian',1,cfg,'npc:calendar-configuration',
    'game:calendar-approval-2026-12-04','fixture:approved-gregorian-calendar'
  );
  PERFORM sw_runtime.activate_temporal_configuration(
    'saltwater-gregorian',1,tick,'saltwater-gregorian-fixture-activation',
    'npc:calendar-configuration','game:calendar-approval-2026-12-04'
  );
END
$bp37_gregorian_fixture$;

COMMIT;

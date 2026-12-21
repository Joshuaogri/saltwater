-- BP37 migration 0004: resolve exact calendar anniversaries through the active versioned configuration.
BEGIN;

CREATE FUNCTION sw_runtime.anniversary_tick(p_utc_tick bigint,p_years integer)
RETURNS bigint
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37_anniversary$
DECLARE
  v_date jsonb;
  v_payload jsonb;
  v_configuration_id text;
  v_configuration_version integer;
  v_epoch_tick bigint;
  v_ticks_per_day bigint;
  v_epoch_year integer;
  v_month_cycle jsonb;
  v_timezone jsonb;
  v_initial_offset bigint;
  v_cycle_years integer;
  v_cycle_days bigint;
  v_target_year integer;
  v_year_offset integer;
  v_cycle_count bigint;
  v_year_index integer;
  v_shape jsonb;
  v_month integer;
  v_day integer;
  v_tick_of_day bigint;
  v_month_length bigint;
  v_days_before_year bigint;
  v_days_before_month bigint;
  v_target_day_index bigint;
  v_target_tick bigint;
BEGIN
  IF p_utc_tick IS NULL OR p_utc_tick<0 OR p_years IS NULL OR p_years<0 THEN
    RAISE EXCEPTION 'BP37 anniversary requires a non-negative tick and whole calendar-year interval';
  END IF;
  v_date:=sw_runtime.world_date_at_tick(p_utc_tick);
  v_configuration_id:=v_date->>'configuration_id';
  v_configuration_version:=(v_date->>'configuration_version')::integer;
  SELECT payload INTO STRICT v_payload
  FROM sw_runtime.temporal_configuration
  WHERE configuration_id=v_configuration_id
    AND configuration_version=v_configuration_version;
  v_epoch_tick:=(v_payload->>'epoch_tick')::bigint;
  v_ticks_per_day:=(v_payload->>'ticks_per_day')::bigint;
  v_epoch_year:=(v_payload->'calendar'->>'epoch_year')::integer;
  v_month_cycle:=v_payload->'calendar'->'month_cycle';
  v_timezone:=v_payload->'timezone';
  v_initial_offset:=(v_timezone->>'initial_offset_ticks')::bigint;
  IF v_ticks_per_day IS NULL OR v_ticks_per_day<1
     OR v_epoch_year IS NULL OR jsonb_typeof(v_month_cycle) IS DISTINCT FROM 'array'
     OR jsonb_array_length(v_month_cycle)<1
     OR jsonb_typeof(v_timezone) IS DISTINCT FROM 'object'
     OR v_timezone->>'initial_offset_ticks' IS NULL THEN
    RAISE EXCEPTION 'BP37 active temporal configuration is incomplete';
  END IF;
  IF jsonb_typeof(v_timezone->'transitions')='array'
     AND jsonb_array_length(v_timezone->'transitions')>0 THEN
    RAISE EXCEPTION 'BP37 SQL anniversary reader requires a fixed-offset timezone; use the temporal runtime for transition zones';
  ELSIF v_timezone->'transitions' IS NOT NULL
        AND jsonb_typeof(v_timezone->'transitions') NOT IN ('array','null') THEN
    RAISE EXCEPTION 'BP37 timezone transitions must be an array';
  END IF;

  v_cycle_years:=jsonb_array_length(v_month_cycle);
  v_target_year:=(v_date->>'year')::integer+p_years;
  v_year_offset:=v_target_year-v_epoch_year;
  IF v_year_offset<0 THEN
    RAISE EXCEPTION 'BP37 anniversary precedes configured calendar epoch';
  END IF;
  v_cycle_count:=floor(v_year_offset::numeric/v_cycle_years)::bigint;
  v_year_index:=mod(v_year_offset,v_cycle_years);
  SELECT sum((m.value#>>'{}')::bigint)
    INTO v_cycle_days
  FROM jsonb_array_elements(v_month_cycle) AS y(value)
  CROSS JOIN LATERAL jsonb_array_elements(y.value) AS m(value);
  v_shape:=v_month_cycle->v_year_index;
  v_month:=(v_date->>'month')::integer;
  v_day:=(v_date->>'day')::integer;
  v_tick_of_day:=(v_date->>'tick_of_day')::bigint;
  IF v_month<1 OR v_month>jsonb_array_length(v_shape) THEN
    RAISE EXCEPTION 'BP37 anniversary month is outside target calendar year';
  END IF;
  v_month_length:=(v_shape->>(v_month-1))::bigint;
  IF v_day>v_month_length THEN
    RAISE EXCEPTION 'BP37 anniversary date does not exist in target calendar year';
  END IF;

  SELECT COALESCE(sum((m.value#>>'{}')::bigint),0)
    INTO v_days_before_year
  FROM jsonb_array_elements(v_month_cycle) WITH ORDINALITY AS y(value,ordinality)
  CROSS JOIN LATERAL jsonb_array_elements(y.value) AS m(value)
  WHERE y.ordinality<=v_year_index;
  SELECT COALESCE(sum((m.value#>>'{}')::bigint),0)
    INTO v_days_before_month
  FROM jsonb_array_elements(v_shape) WITH ORDINALITY AS m(value,ordinality)
  WHERE m.ordinality<v_month;
  v_target_day_index:=v_cycle_count*v_cycle_days+v_days_before_year
                      +v_days_before_month+v_day-1;
  v_target_tick:=v_epoch_tick+v_target_day_index*v_ticks_per_day
                 +v_tick_of_day-v_initial_offset;
  IF v_target_tick<p_utc_tick THEN
    RAISE EXCEPTION 'BP37 anniversary resolves before its source tick';
  END IF;
  RETURN v_target_tick;
END
$bp37_anniversary$;

REVOKE ALL ON FUNCTION sw_runtime.anniversary_tick(bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.anniversary_tick(bigint,integer) TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_runtime.world_date_at_tick(bigint) TO sw_police_owner;

DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_police_owner','sw_runtime.anniversary_tick(bigint,integer)','EXECUTE')
     OR NOT has_function_privilege('sw_police_owner','sw_runtime.world_date_at_tick(bigint)','EXECUTE')
     OR has_function_privilege('sw_game_command','sw_runtime.anniversary_tick(bigint,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'BP37 anniversary reader must be BP05-owner-only';
  END IF;
END
$verify$;

COMMIT;
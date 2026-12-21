-- BP37 migration 0002: read-only projection from canonical tick to active historical calendar date.
-- Uses activation history, not the current active-configuration singleton, so past
-- admission/appointment dates remain resolvable after a later calendar activation.
BEGIN;

DO $bp37_preflight$
BEGIN
  IF to_regclass('sw_runtime.temporal_configuration') IS NULL
     OR to_regclass('sw_runtime.temporal_configuration_activation') IS NULL
     OR to_regclass('sw_runtime.active_temporal_configuration') IS NULL THEN
    RAISE EXCEPTION 'BP37 world-date reader requires the persisted temporal configuration registry';
  END IF;
  IF to_regprocedure('sw_runtime.world_date_at_tick(bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'BP37 world-date reader already exists; reconcile before proposal 0113';
  END IF;
END
$bp37_preflight$;

CREATE FUNCTION sw_runtime.world_date_at_tick(p_tick bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37_world_date$
DECLARE
  v_payload jsonb;
  v_configuration_id text;
  v_configuration_version integer;
  v_epoch_tick bigint;
  v_ticks_per_day bigint;
  v_epoch_year integer;
  v_calendar_id text;
  v_calendar_version integer;
  v_month_cycle jsonb;
  v_cycle_years integer;
  v_cycle_days bigint;
  v_offset bigint;
  v_local_tick bigint;
  v_day_index bigint;
  v_cycles bigint;
  v_remainder bigint;
  v_year bigint;
  v_year_index integer;
  v_shape jsonb;
  v_year_length bigint;
  v_month integer:=1;
  v_month_length bigint;
  v_day integer;
  v_tick_of_day bigint;
  v_item jsonb;
BEGIN
  IF p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'BP37 world-date lookup requires a non-negative canonical tick';
  END IF;

  SELECT tc.payload,ta.configuration_id,ta.configuration_version
    INTO STRICT v_payload,v_configuration_id,v_configuration_version
  FROM sw_runtime.temporal_configuration_activation ta
  JOIN sw_runtime.temporal_configuration tc
    ON tc.configuration_id=ta.configuration_id
   AND tc.configuration_version=ta.configuration_version
  WHERE ta.activated_tick<=p_tick
  ORDER BY ta.activated_tick DESC,ta.activation_id DESC
  LIMIT 1;

  v_epoch_tick:=(v_payload->>'epoch_tick')::bigint;
  v_ticks_per_day:=(v_payload->>'ticks_per_day')::bigint;
  v_calendar_id:=v_payload->'calendar'->>'calendar_id';
  v_calendar_version:=(v_payload->'calendar'->>'version')::integer;
  v_epoch_year:=(v_payload->'calendar'->>'epoch_year')::integer;
  v_month_cycle:=v_payload->'calendar'->'month_cycle';
  IF v_epoch_tick IS NULL OR v_ticks_per_day IS NULL OR v_ticks_per_day<1
     OR v_calendar_id IS NULL OR length(btrim(v_calendar_id))=0
     OR v_calendar_version IS NULL OR v_calendar_version<1
     OR v_epoch_year IS NULL
     OR jsonb_typeof(v_month_cycle) IS DISTINCT FROM 'array'
     OR jsonb_array_length(v_month_cycle)<1
     OR jsonb_typeof(v_payload->'timezone') IS DISTINCT FROM 'object'
     OR v_payload->'timezone'->>'initial_offset_ticks' IS NULL THEN
    RAISE EXCEPTION 'BP37 active calendar or timezone configuration is invalid';
  END IF;

  v_cycle_years:=jsonb_array_length(v_month_cycle);
  SELECT sum((m.value#>>'{}')::bigint)
    INTO v_cycle_days
  FROM jsonb_array_elements(v_month_cycle) AS y(value)
  CROSS JOIN LATERAL jsonb_array_elements(y.value) AS m(value);
  IF v_cycle_days IS NULL OR v_cycle_days<1 THEN
    RAISE EXCEPTION 'BP37 calendar cycle has no valid month lengths';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_month_cycle) AS y(value)
    WHERE jsonb_typeof(y.value) IS DISTINCT FROM 'array'
  ) THEN
    RAISE EXCEPTION 'BP37 calendar year cycle entries must be arrays';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_month_cycle) AS y(value)
    WHERE jsonb_array_length(y.value)<1
  ) OR EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_month_cycle) AS y(value)
    CROSS JOIN LATERAL jsonb_array_elements(y.value) AS m(value)
    WHERE jsonb_typeof(m.value) IS DISTINCT FROM 'number'
       OR (m.value#>>'{}')::bigint<1
  ) THEN
    RAISE EXCEPTION 'BP37 calendar month cycle contains invalid month lengths';
  END IF;

  v_offset:=(v_payload->'timezone'->>'initial_offset_ticks')::bigint;
  IF jsonb_typeof(v_payload->'timezone'->'transitions')='array' THEN
    IF EXISTS(
      SELECT 1 FROM jsonb_array_elements(v_payload->'timezone'->'transitions') AS t(item)
      WHERE jsonb_typeof(t.item) IS DISTINCT FROM 'object'
         OR t.item->>'at_utc_tick' IS NULL
         OR t.item->>'offset_after_ticks' IS NULL
    ) THEN
      RAISE EXCEPTION 'BP37 timezone transition is incomplete';
    END IF;
    IF EXISTS(
      SELECT 1 FROM (
        SELECT (t.item->>'at_utc_tick')::bigint AS at_tick,
          lag((t.item->>'at_utc_tick')::bigint) OVER (ORDER BY t.ordinality) AS prior_tick
        FROM jsonb_array_elements(v_payload->'timezone'->'transitions')
          WITH ORDINALITY AS t(item,ordinality)
      ) ordered_transitions
      WHERE prior_tick IS NOT NULL AND at_tick<=prior_tick
    ) THEN
      RAISE EXCEPTION 'BP37 timezone transitions must be strictly increasing';
    END IF;
    FOR v_item IN
      SELECT item
      FROM jsonb_array_elements(v_payload->'timezone'->'transitions') WITH ORDINALITY AS t(item,ordinality)
      ORDER BY ordinality
    LOOP
      IF (v_item->>'at_utc_tick')::bigint<=p_tick THEN
        v_offset:=(v_item->>'offset_after_ticks')::bigint;
      END IF;
    END LOOP;
  ELSIF v_payload->'timezone'->'transitions' IS NOT NULL
        AND jsonb_typeof(v_payload->'timezone'->'transitions')<>'null' THEN
    RAISE EXCEPTION 'BP37 timezone transitions must be an array';
  END IF;

  v_local_tick:=p_tick+v_offset;
  v_day_index:=floor((v_local_tick-v_epoch_tick)::numeric/v_ticks_per_day)::bigint;
  v_tick_of_day:=v_local_tick-v_epoch_tick-v_day_index*v_ticks_per_day;
  v_cycles:=floor(v_day_index::numeric/v_cycle_days)::bigint;
  v_remainder:=v_day_index-v_cycles*v_cycle_days;
  v_year:=v_epoch_year+v_cycles*v_cycle_years;

  LOOP
    v_year_index:=((v_year-v_epoch_year)%v_cycle_years+v_cycle_years)%v_cycle_years;
    v_shape:=v_month_cycle->v_year_index;
    SELECT sum((m.value#>>'{}')::bigint)
      INTO v_year_length
    FROM jsonb_array_elements(v_shape) AS m(value);
    EXIT WHEN v_remainder<v_year_length;
    v_remainder:=v_remainder-v_year_length;
    v_year:=v_year+1;
  END LOOP;

  v_month:=1;
  FOR v_item IN SELECT m.value FROM jsonb_array_elements(v_shape) AS m(value)
  LOOP
    v_month_length:=(v_item#>>'{}')::bigint;
    IF v_remainder<v_month_length THEN
      v_day:=v_remainder::integer+1;
      EXIT;
    END IF;
    v_remainder:=v_remainder-v_month_length;
    v_month:=v_month+1;
  END LOOP;
  IF v_day IS NULL THEN RAISE EXCEPTION 'BP37 calendar date conversion failed'; END IF;

  RETURN jsonb_build_object(
    'world_tick',p_tick,
    'configuration_id',v_configuration_id,
    'configuration_version',v_configuration_version,
    'calendar_id',v_calendar_id,
    'calendar_version',v_calendar_version,
    'year',v_year,
    'month',v_month,
    'day',v_day,
    'tick_of_day',v_tick_of_day
  );
END
$bp37_world_date$;

REVOKE ALL ON FUNCTION sw_runtime.world_date_at_tick(bigint)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_runtime.world_date_at_tick(bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;

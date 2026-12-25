-- BP37 owner contract: serialize BP09 mutations against the committed world tick.
BEGIN;
DO $preflight$
BEGIN
  IF to_regclass('sw_runtime.state') IS NULL OR to_regrole('sw_police_owner') IS NULL THEN
    RAISE EXCEPTION 'BP37 BP09 committed-tick prerequisites are missing';
  END IF;
END
$preflight$;
CREATE FUNCTION sw_runtime.lock_committed_world_tick(p_expected_tick bigint)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37$
DECLARE v_tick bigint;
BEGIN
  IF p_expected_tick IS NULL OR p_expected_tick<0 THEN
    RAISE EXCEPTION 'BP09 mutation requires a non-negative expected world tick';
  END IF;
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1
  FOR UPDATE;
  IF v_tick<>p_expected_tick THEN
    RAISE EXCEPTION 'stale world tick: expected %, current %',p_expected_tick,v_tick
      USING ERRCODE='40001';
  END IF;
  RETURN v_tick;
END
$bp37$;
ALTER FUNCTION sw_runtime.lock_committed_world_tick(bigint) OWNER TO sw_runtime_owner;
GRANT USAGE ON SCHEMA sw_runtime TO sw_police_owner;
GRANT SELECT ON sw_runtime.state TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_runtime.lock_committed_world_tick(bigint) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_runtime.lock_committed_world_tick(bigint) TO sw_police_owner;
COMMIT;

-- BP03 historical life/scope eligibility projection for time-dependent domain decisions.
-- Reads immutable population history, not the mutable current-state projection.
BEGIN;

CREATE OR REPLACE FUNCTION sw_people.population_state_at_tick(
  p_person_id integer,
  p_world_tick bigint
)
RETURNS TABLE(person_id integer,life_status smallint,scope_status smallint,effective_tick bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $bp03$
BEGIN
  IF p_person_id IS NULL OR p_person_id<1
     OR p_world_tick IS NULL OR p_world_tick<0 THEN
    RAISE EXCEPTION 'historical population lookup requires a positive person ID and non-negative world tick';
  END IF;
  RETURN QUERY
  SELECT h.person_id,h.new_life_status,h.new_scope_status,h.effective_tick
  FROM sw_people.population_history h
  WHERE h.person_id=p_person_id AND h.effective_tick<=p_world_tick
  ORDER BY h.effective_tick DESC,h.event_id DESC
  LIMIT 1;
END
$bp03$;

REVOKE ALL ON FUNCTION sw_people.population_state_at_tick(integer,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_people.population_state_at_tick(integer,bigint)
  TO sw_game_command;

COMMENT ON FUNCTION sw_people.population_state_at_tick(integer,bigint) IS
  'BP03 historical life/scope projection at a simulation tick, resolved from append-only population_history with event-ID tie-breaking. Missing history returns no row; callers must fail closed.';
COMMIT;

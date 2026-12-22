-- BP05 structural changes must execute only at the committed simulation tick.
-- FOR SHARE stabilises the tick without granting BP05 UPDATE on BP37 runtime state.
-- The event insert is the final write in the existing atomic structure-change
-- writer; rejecting here rolls back every preceding version/link write.
BEGIN;

CREATE FUNCTION sw_police.guard_structure_change_runtime()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp05$
DECLARE
  v_state smallint;
  v_player_present boolean;
  v_world_tick bigint;
BEGIN
  SELECT state,player_present,world_tick
    INTO v_state,v_player_present,v_world_tick
  FROM sw_runtime.state
  WHERE singleton=1
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'structural changes require the runtime state singleton';
  END IF;
  IF v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'structural changes are frozen unless the simulation is running and the player is present';
  END IF;
  IF NEW.effective_tick<>v_world_tick THEN
    RAISE EXCEPTION 'structural changes must take effect at the committed simulation tick (requested %, current %)',
      NEW.effective_tick,v_world_tick;
  END IF;
  RETURN NEW;
END
$bp05$;

CREATE TRIGGER structure_change_runtime_guard
BEFORE INSERT ON sw_police.structure_change_event
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_structure_change_runtime();

REVOKE ALL ON FUNCTION sw_police.guard_structure_change_runtime()
  FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;

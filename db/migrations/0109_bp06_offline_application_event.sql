-- Saltwater migration 0109: permit authenticated personnel-file application intake
-- to be recorded while the game world is not running.
BEGIN;

CREATE OR REPLACE FUNCTION sw_runtime.guard_event_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  runtime_state smallint;
  present boolean;
  current_tick bigint;
  event_code text;
BEGIN
  SELECT state, player_present, world_tick
    INTO runtime_state, present, current_tick
    FROM sw_runtime.state
    WHERE singleton = 1
    FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'runtime state singleton is missing';
  END IF;

  SELECT et.event_code INTO event_code
    FROM sw_core.event_type et
    WHERE et.event_type_id = NEW.event_type_id;

  IF event_code IS NULL THEN
    RAISE EXCEPTION 'unknown event type';
  END IF;

  IF NEW.world_tick <> current_tick THEN
    RAISE EXCEPTION 'event world_tick must equal the committed runtime tick';
  END IF;

  -- A recruit application is an external personnel transaction, not a
  -- simulation action. Permit only this specifically sourced intake event
  -- while the world is stopped, ready or paused; never during safe-halt/recovery.
  IF event_code='RECRUIT_INTAKE_REQUESTED'
     AND NEW.source_ref='bp06:personnel-file-application'
     AND runtime_state IN (0,1,3)
     AND NOT present THEN
    RETURN NEW;
  END IF;

  IF event_code IN ('RUNTIME_READY','RUNTIME_START','RUNTIME_PAUSE','RUNTIME_RESUME','RUNTIME_STOP','RUNTIME_RECOVERY') THEN
    RETURN NEW;
  END IF;

  IF runtime_state = 1 AND current_tick = 0
     AND (SELECT bootstrap_open FROM sw_runtime.state WHERE singleton = 1)
     AND event_code IN ('GEO_CREATED','GEO_VERSIONED','PERSON_CREATED',
                        'POPULATION_STATE_CHANGED','RESIDENCE_CHANGED') THEN
    RETURN NEW;
  END IF;

  IF NOT (runtime_state = 2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;

  RETURN NEW;
END
$$;

COMMENT ON FUNCTION sw_runtime.guard_event_insert() IS
  'Enforces simulation event clock/state rules; narrowly permits BP06 recruit-application intake events while stopped, ready or paused.';

COMMIT;

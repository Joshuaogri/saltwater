-- BP05 organisational command handover scheduling through BP35 event dispatch.
-- The handover is recorded now, while its effective transition is queued for
-- its canonical simulation tick. The generic dispatcher owns claiming/retries.
BEGIN;

CREATE FUNCTION sw_police.enqueue_organisation_command_handover_event()
RETURNS trigger LANGUAGE plpgsql AS $bp05$
DECLARE
  v_created_tick bigint;
BEGIN
  IF length(NEW.idempotency_key) NOT BETWEEN 1 AND 128 THEN
    RAISE EXCEPTION 'organisational handover idempotency key must fit the BP35 event-work contract';
  END IF;

  SELECT world_tick INTO STRICT v_created_tick
  FROM sw_core.simulation_event
  WHERE event_id=NEW.source_event_id;

  INSERT INTO sw_runtime.event_work(
    event_id,owner_domain,handler_key,handler_version,schema_version,
    due_tick,priority,idempotency_key,actor_ref,source_division,source_ref,
    visibility_class,max_attempts,created_tick
  ) VALUES (
    NEW.source_event_id,'police',
    'sw_police.organisation_command_handover_effective',1,1,
    NEW.effective_tick,50,NEW.idempotency_key,NEW.prepared_by_ref,
    'police_architecture',NEW.source_ref,'command_confidential',5,v_created_tick
  );
  RETURN NEW;
END
$bp05$;

CREATE TRIGGER organisation_command_handover_event_work
AFTER INSERT ON sw_police.organisation_command_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.enqueue_organisation_command_handover_event();

COMMIT;

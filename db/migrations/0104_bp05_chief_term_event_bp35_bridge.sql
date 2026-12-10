-- BP05 Chief-term lifecycle events are reconciled through BP35 before BP41 notification.
-- The trigger preserves atomicity with the canonical BP05 lifecycle writer.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.enqueue_chief_term_event_work()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $function$
DECLARE
  v_queued integer;
BEGIN
  SELECT sw_runtime.submit_event_work(
    'CHIEF_TERM_LIFECYCLE_RECORDED',
    'police',
    'bp05:chief:term:lifecycle',
    1,
    1,
    NEW.effective_tick,
    0,
    'bp05:chief-term:work:'||NEW.source_event_id,
    NEW.actor_ref,
    'bp05',
    'chief-term-event:'||NEW.chief_term_event_id,
    NEW.source_event_id,
    NULL,
    'internal',
    5
  ) INTO v_queued;

  IF v_queued IS NULL OR v_queued < 1 THEN
    RAISE EXCEPTION 'BP35 Chief-term lifecycle work was not queued';
  END IF;
  RETURN NEW;
END
$function$;

DROP TRIGGER IF EXISTS chief_term_event_bp35_enqueue ON sw_police.chief_term_event;
CREATE TRIGGER chief_term_event_bp35_enqueue
AFTER INSERT ON sw_police.chief_term_event
FOR EACH ROW EXECUTE FUNCTION sw_police.enqueue_chief_term_event_work();

REVOKE ALL ON FUNCTION sw_police.enqueue_chief_term_event_work() FROM PUBLIC;

COMMENT ON FUNCTION sw_police.enqueue_chief_term_event_work() IS
  'Atomically queues each canonical BP05 Chief-term lifecycle event for BP35 reconciliation.';

COMMIT;

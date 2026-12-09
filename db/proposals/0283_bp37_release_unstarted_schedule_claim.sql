-- BP37-02: release a schedule claim that was acquired but never handed to its owner.
-- Disposable PostgreSQL proposal only. No production database writes are authorised.
-- A claim released at the pause boundary is operational bookkeeping, not a domain action.
BEGIN;

CREATE OR REPLACE FUNCTION sw_runtime.guard_schedule_write() RETURNS trigger
LANGUAGE plpgsql AS $bp37$
DECLARE
  runtime_row sw_runtime.state%ROWTYPE;
BEGIN
  SELECT * INTO runtime_row FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'runtime state is unavailable';
  END IF;

  IF TG_OP = 'UPDATE' AND
     ROW(NEW.owner_domain, NEW.subject_ref, NEW.interval_ticks, NEW.priority,
         NEW.expires_at_tick, NEW.idempotency_key, NEW.created_tick, NEW.created_at)
     IS DISTINCT FROM
     ROW(OLD.owner_domain, OLD.subject_ref, OLD.interval_ticks, OLD.priority,
         OLD.expires_at_tick, OLD.idempotency_key, OLD.created_tick, OLD.created_at) THEN
    RAISE EXCEPTION 'schedule identity and definition are immutable';
  END IF;

  IF runtime_row.state <> 2 OR NOT runtime_row.player_present THEN
    -- The only permitted paused-state write is releasing a claim before its
    -- owner handler has been invoked. Preserve due/retry/history fields and
    -- undo the claim-attempt increment; the occurrence remains pending.
    IF TG_OP = 'UPDATE'
       AND OLD.status = 'claimed' AND NEW.status = 'pending'
       AND NEW.due_tick = OLD.due_tick
       AND NEW.retry_after_tick = OLD.retry_after_tick
       AND NEW.attempt_count = OLD.attempt_count - 1
       AND NEW.claim_token IS NULL AND NEW.claimed_at_tick IS NULL
       AND NEW.completed_at_tick IS NOT DISTINCT FROM OLD.completed_at_tick
       AND NEW.last_event_id = OLD.last_event_id
       AND NEW.last_error_code IS NOT DISTINCT FROM OLD.last_error_code THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'schedule writes require running player-present runtime';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.created_tick <> runtime_row.world_tick OR NEW.due_tick < runtime_row.world_tick THEN
      RAISE EXCEPTION 'schedule creation must use the committed world tick';
    END IF;
    RETURN NEW;
  END IF;

  IF NOT (
       (OLD.status IN ('pending','failed') AND NEW.status='claimed')
    OR (OLD.status='claimed' AND NEW.status IN ('completed','failed'))
    OR (OLD.status='claimed' AND NEW.status='expired' AND OLD.interval_ticks IS NOT NULL
        AND OLD.expires_at_tick IS NOT NULL
        AND OLD.expires_at_tick < runtime_row.world_tick + OLD.interval_ticks)
    OR (OLD.status='claimed' AND NEW.status='pending' AND OLD.interval_ticks IS NOT NULL
        AND NEW.due_tick = runtime_row.world_tick + OLD.interval_ticks)
    OR (OLD.status IN ('pending','failed') AND NEW.status='expired')
  ) THEN
    RAISE EXCEPTION 'invalid schedule lifecycle transition';
  END IF;
  IF NEW.status='claimed' AND NEW.attempt_count <> OLD.attempt_count + 1 THEN
    RAISE EXCEPTION 'schedule claim must increment attempt count exactly once';
  END IF;
  IF NEW.status<>'claimed' AND NEW.claim_token IS NOT NULL THEN
    RAISE EXCEPTION 'only claimed schedules may hold a claim token';
  END IF;
  RETURN NEW;
END
$bp37$;

CREATE FUNCTION sw_runtime.release_unstarted_schedule_claim(
  p_schedule_id bigint,
  p_claim_token uuid
) RETURNS boolean
LANGUAGE plpgsql AS $bp37$
DECLARE
  runtime_row sw_runtime.state%ROWTYPE;
  selected sw_runtime.schedule%ROWTYPE;
BEGIN
  SELECT * INTO runtime_row FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR (runtime_row.state = 2 AND runtime_row.player_present) THEN
    RETURN false;
  END IF;

  SELECT * INTO selected FROM sw_runtime.schedule
    WHERE schedule_id=p_schedule_id FOR UPDATE;
  IF NOT FOUND OR selected.status <> 'claimed'
     OR selected.claim_token IS DISTINCT FROM p_claim_token THEN
    RETURN false;
  END IF;

  -- No event is emitted: the owner handler has not run and no world fact
  -- occurred. This only removes a transient dispatch lease after pause.
  UPDATE sw_runtime.schedule
     SET status='pending',
         attempt_count=attempt_count-1,
         claim_token=NULL,
         claimed_at_tick=NULL
   WHERE schedule_id=p_schedule_id
     AND status='claimed'
     AND claim_token=p_claim_token;
  RETURN FOUND;
END
$bp37$;

COMMIT;

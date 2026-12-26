-- BP11 records text capture gaps without inventing audio, transcripts or missing content.
-- Unresolved gaps are exposed to the NPC Director restart reconciliation queue.
BEGIN;

CREATE TABLE sw_comms.text_record_capture_gap (
  gap_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_type text NOT NULL CHECK(length(btrim(source_type)) BETWEEN 1 AND 80),
  gap_kind text NOT NULL CHECK(gap_kind IN (
    'capture_failed','capture_started_late','missing_interval','source_unavailable'
  )),
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  end_tick bigint,
  actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(end_tick IS NULL OR end_tick>=start_tick),
  CHECK(gap_kind<>'missing_interval' OR end_tick IS NOT NULL),
  CHECK(start_tick<=effective_tick),
  CHECK(end_tick IS NULL OR end_tick<=effective_tick)
);

CREATE FUNCTION sw_comms.reject_text_capture_gap_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP11 text capture gap history is append-only';
END
$guard$;
CREATE TRIGGER text_capture_gap_append_only
BEFORE UPDATE OR DELETE ON sw_comms.text_record_capture_gap
FOR EACH ROW EXECUTE FUNCTION sw_comms.reject_text_capture_gap_mutation();

CREATE FUNCTION sw_comms.record_text_capture_gap(
  p_source_ref text,p_source_type text,p_gap_kind text,
  p_start_tick bigint,p_end_tick bigint,p_actor_ref text,
  p_effective_tick bigint,p_reason text,p_idempotency_key text
) RETURNS TABLE(gap_id uuid,gap_kind text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_comms
AS $gap$
DECLARE
  v_existing sw_comms.text_record_capture_gap%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 text capture gap writer role denied';
  END IF;
  IF p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_source_type IS NULL OR length(btrim(p_source_type)) NOT BETWEEN 1 AND 80
    OR p_gap_kind NOT IN ('capture_failed','capture_started_late','missing_interval','source_unavailable')
    OR p_start_tick IS NULL OR p_start_tick<0
    OR (p_end_tick IS NOT NULL AND p_end_tick<p_start_tick)
    OR (p_gap_kind='missing_interval' AND p_end_tick IS NULL)
    OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
    OR p_effective_tick IS NULL OR p_effective_tick<0
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 500
    OR p_idempotency_key IS NULL
    OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
    OR p_start_tick>p_effective_tick
    OR (p_end_tick IS NOT NULL AND p_end_tick>p_effective_tick) THEN
    RAISE EXCEPTION 'invalid BP11 text capture gap';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
    OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP11 text capture gap requires the current running player-present tick';
  END IF;
  SELECT * INTO v_existing FROM sw_comms.text_record_capture_gap g
  WHERE g.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.source_ref<>p_source_ref OR v_existing.source_type<>p_source_type
      OR v_existing.gap_kind<>p_gap_kind OR v_existing.start_tick<>p_start_tick
      OR v_existing.end_tick IS DISTINCT FROM p_end_tick
      OR v_existing.actor_ref<>p_actor_ref OR v_existing.effective_tick<>p_effective_tick
      OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'BP11 text capture gap idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.gap_id,v_existing.gap_kind,true;
    RETURN;
  END IF;
  INSERT INTO sw_comms.text_record_capture_gap(
    source_ref,source_type,gap_kind,start_tick,end_tick,actor_ref,
    effective_tick,reason,idempotency_key
  ) VALUES (
    p_source_ref,p_source_type,p_gap_kind,p_start_tick,p_end_tick,p_actor_ref,
    p_effective_tick,p_reason,p_idempotency_key
  ) RETURNING text_record_capture_gap.gap_id INTO v_id;
  RETURN QUERY SELECT v_id,p_gap_kind,false;
END
$gap$;

REVOKE ALL ON sw_comms.text_record_capture_gap FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_comms.record_text_capture_gap(text,text,text,bigint,bigint,text,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_comms.record_text_capture_gap(text,text,text,bigint,bigint,text,bigint,text,text) TO sw_game_command;

CREATE VIEW sw_comms.bp11_recovery_work_item_extended AS
SELECT * FROM sw_comms.bp11_recovery_work_item
UNION ALL
SELECT 'text_capture_gap'::text,g.gap_id::text,g.actor_ref,g.gap_kind,
       g.effective_tick,'review_gap_and_link_recovered_text_record'::text,g.source_ref
FROM sw_comms.text_record_capture_gap g;

REVOKE ALL ON sw_comms.bp11_recovery_work_item_extended FROM PUBLIC;
GRANT SELECT ON sw_comms.bp11_recovery_work_item_extended TO sw_game_command,sw_game_readonly;
COMMENT ON VIEW sw_comms.bp11_recovery_work_item_extended IS
 'Read-only extension of the canonical BP11 restart queue. It adds append-only text-capture gaps without duplicating or shadowing the BP11 contact, dispatch, message, interagency, outage or console owner projections. The NPC Director must reconcile every item with its owner; no automatic replay or invented content occurs.';

COMMIT;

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

CREATE OR REPLACE VIEW sw_comms.bp11_recovery_work_item AS
SELECT 'contact'::text AS work_item_kind,c.contact_id::text AS work_item_ref,
       c.actor_ref,c.current_state AS work_state,c.received_tick AS effective_tick,
       'resume_or_handover_contact'::text AS recovery_action,c.source_ref
FROM sw_comms.contact c
WHERE c.current_state IN ('received','queued','answered','assessed','transfer_pending')
UNION ALL
SELECT 'dispatch'::text,d.deployment_id::text,NULL::text,d.status,d.start_tick,
       'reconcile_deployment_and_bp10_activity'::text,d.source_ref
FROM sw_police.unit_deployment d
WHERE d.deployment_type='incident'
  AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
UNION ALL
SELECT 'message'::text,m.message_id::text||':'||r.recipient_ref,m.actor_ref,
       r.delivery_state||':'||r.acknowledgement_state,m.effective_tick,
       'reconcile_delivery_and_acknowledgement'::text,m.idempotency_key
FROM sw_comms.message m JOIN sw_comms.message_recipient r USING(message_id)
WHERE r.delivery_state IN ('pending','delayed','partial','failed')
   OR r.acknowledgement_state<>'acknowledged'
UNION ALL
SELECT 'interagency_request'::text,r.request_id::text,r.actor_ref,
       r.state||CASE WHEN r.responsibility_transferred THEN ':transferred' ELSE ':not_transferred' END,
       r.effective_tick,'reconcile_acceptance_and_responsibility_transfer'::text,r.idempotency_key
FROM sw_comms.interagency_request r
WHERE r.state<>'accepted' OR NOT r.responsibility_transferred
UNION ALL
SELECT 'service_outage'::text,o.outage_id::text,o.actor_ref,o.state,o.effective_tick,
       'confirm_recovery_or_keep_degraded'::text,o.idempotency_key
FROM sw_comms.service_outage o WHERE o.state='open'
UNION ALL
SELECT 'operator_console'::text,s.session_id::text,s.actor_ref,s.state,s.opened_tick,
       'resume_or_sign_off_after_reconciliation'::text,s.open_idempotency_key
FROM sw_comms.operator_console_session s WHERE s.state='open'
UNION ALL
SELECT 'text_capture_gap'::text,g.gap_id::text,g.actor_ref,g.gap_kind,g.effective_tick,
       'review_gap_and_link_recovered_text_record'::text,g.source_ref
FROM sw_comms.text_record_capture_gap g;

REVOKE ALL ON sw_comms.bp11_recovery_work_item FROM PUBLIC;
GRANT SELECT ON sw_comms.bp11_recovery_work_item TO sw_game_command,sw_game_readonly;
COMMENT ON VIEW sw_comms.bp11_recovery_work_item IS
 'Read-only BP11 restart queue includes unfinished contacts, dispatch deployments, messages, interagency handovers, outages, open consoles and append-only text capture gaps. The NPC Director must reconcile each item with its owner; no automatic replay or invented content occurs.';

COMMIT;

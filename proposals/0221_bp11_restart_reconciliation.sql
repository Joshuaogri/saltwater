-- BP11 restart reconciliation projection.
-- Read-only: exposes durable unfinished work without auto-closing, replaying or inventing state.
-- The NPC Director must consult this view before resuming; it never performs an automatic recovery action.
BEGIN;

CREATE VIEW sw_comms.bp11_recovery_work_item AS
SELECT
  'contact'::text AS work_item_kind,
  c.contact_id::text AS work_item_ref,
  c.actor_ref,
  c.current_state AS work_state,
  c.received_tick AS effective_tick,
  'resume_or_handover_contact'::text AS recovery_action,
  c.source_ref
FROM sw_comms.contact c
WHERE c.current_state IN ('received','queued','answered','assessed','transfer_pending')

UNION ALL

SELECT
  'dispatch'::text,
  d.deployment_id::text,
  NULL::text,
  d.status,
  d.start_tick,
  'reconcile_deployment_and_bp10_activity'::text,
  d.source_ref
FROM sw_police.unit_deployment d
WHERE d.deployment_type='incident'
  AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')

UNION ALL

SELECT
  'message'::text,
  m.message_id::text||':'||r.recipient_ref,
  m.actor_ref,
  r.delivery_state||':'||r.acknowledgement_state,
  m.effective_tick,
  'reconcile_delivery_and_acknowledgement'::text,
  m.idempotency_key
FROM sw_comms.message m
JOIN sw_comms.message_recipient r USING(message_id)
WHERE r.delivery_state IN ('pending','delayed','partial','failed')
   OR r.acknowledgement_state<>'acknowledged'

UNION ALL

SELECT
  'interagency_request'::text,
  r.request_id::text,
  r.actor_ref,
  r.state||CASE WHEN r.responsibility_transferred THEN ':transferred' ELSE ':not_transferred' END,
  r.effective_tick,
  'reconcile_acceptance_and_responsibility_transfer'::text,
  r.idempotency_key
FROM sw_comms.interagency_request r
WHERE r.state<>'accepted' OR NOT r.responsibility_transferred

UNION ALL

SELECT
  'service_outage'::text,
  o.outage_id::text,
  o.actor_ref,
  o.state,
  o.effective_tick,
  'confirm_recovery_or_keep_degraded'::text,
  o.idempotency_key
FROM sw_comms.service_outage o
WHERE o.state='open'

UNION ALL

SELECT
  'operator_console'::text,
  s.session_id::text,
  s.actor_ref,
  s.state,
  s.opened_tick,
  'resume_or_sign_off_after_reconciliation'::text,
  s.open_idempotency_key
FROM sw_comms.operator_console_session s
WHERE s.state='open';

REVOKE ALL ON sw_comms.bp11_recovery_work_item FROM PUBLIC;
GRANT SELECT ON sw_comms.bp11_recovery_work_item TO sw_game_command,sw_game_readonly;
COMMENT ON VIEW sw_comms.bp11_recovery_work_item IS
 'Read-only BP11 restart reconciliation queue. It lists unfinished contacts, dispatch deployments, message acknowledgements, interagency handovers, open outages and open console sessions. It never mutates state or claims recovery; the NPC Director must reconcile each item against its owning blueprint before work resumes.';

COMMIT;

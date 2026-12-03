-- BP05 read-only funded-post consumer projection.
-- Combines structural post state with BP34's effective-tick assessment and
-- returns only the provenance needed by the BP05 consumer.
BEGIN;

CREATE FUNCTION sw_police.read_post_funding_assessment(
  p_post_id text,
  p_as_of_tick bigint
)
RETURNS TABLE(
  post_id text,
  post_status text,
  as_of_tick bigint,
  funding_state text,
  funding_decision_ref text,
  budget_version_ref text,
  appropriation_ref text,
  allocation_ref text,
  commitment_ref text,
  authority_ref text,
  effective_from_tick bigint,
  effective_to_tick bigint,
  source_watermark text,
  policy_version text,
  reason_code text,
  source_status text,
  source_status_watermark text,
  exception_ref text,
  exception_reason text,
  funding_actor_ref text,
  funding_authority_decision_ref text,
  funding_source_ref text,
  funding_idempotency_key text,
  funding_correlation_id text,
  commitment_actor_ref text,
  commitment_authority_decision_ref text,
  commitment_source_ref text,
  commitment_idempotency_key text,
  commitment_correlation_id text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_finance
AS $consumer$
  SELECT p.post_id,p.post_status,a.as_of_tick,a.funding_state,
    a.funding_decision_ref,a.budget_version_ref,a.appropriation_ref,
    a.allocation_ref,a.commitment_ref,a.authority_ref,
    a.effective_from_tick,a.effective_to_tick,a.source_watermark,
    a.policy_version,a.reason_code,a.source_status,a.source_status_watermark,
    a.exception_ref,a.exception_reason,
    f.actor_ref,f.authority_decision_ref,f.source_ref,f.idempotency_key,
    f.correlation_id,
    c.actor_ref,c.authority_decision_ref,c.source_ref,c.idempotency_key,
    c.correlation_id
  FROM sw_police.authorised_post p
  CROSS JOIN LATERAL sw_finance.assess_police_post_funding(
    p.post_id,p_as_of_tick
  ) a
  LEFT JOIN sw_finance.bp34_financial_audit_trace f
    ON f.event_type='FUNDING_DECISION'
   AND f.event_ref=a.funding_decision_ref
  LEFT JOIN sw_finance.bp34_financial_audit_trace c
    ON c.event_type='COMMITMENT_CREATED'
   AND c.event_ref=a.commitment_ref
  WHERE p.post_id=p_post_id
$consumer$;

REVOKE ALL ON FUNCTION sw_police.read_post_funding_assessment(text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.read_post_funding_assessment(text,bigint)
  TO sw_game_readonly,sw_game_command;

COMMENT ON FUNCTION sw_police.read_post_funding_assessment(text,bigint) IS
  'Read-only BP05 consumer projection. Preserves structural post status separately from BP34 funding state and exposes resolved effective-tick finance references plus funding/commitment audit provenance. No BP05 financial writes are permitted.';

COMMIT;

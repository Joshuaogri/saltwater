-- BP34 unified, read-only financial provenance trace.
-- The view normalises existing immutable source and lifecycle records; it does
-- not create a duplicate audit ledger or alter financial balances.
BEGIN;

CREATE OR REPLACE VIEW sw_finance.bp34_financial_audit_trace
WITH (security_barrier=true)
AS
SELECT
  'BUDGET_VERSION'::text AS event_type,
  b.budget_version_ref AS event_ref,
  'BUDGET_VERSION'::text AS subject_kind,
  b.budget_version_ref AS subject_ref,
  b.effective_from_tick AS effective_tick,
  b.approval_actor_ref AS actor_ref,
  b.approval_decision_ref AS authority_decision_ref,
  b.source_ref,
  NULL::text AS source_watermark,
  NULL::text AS policy_version,
  b.idempotency_key,
  b.recorded_at
FROM sw_finance.budget_version b
UNION ALL
SELECT 'APPROPRIATION',a.appropriation_ref,'APPROPRIATION',a.appropriation_ref,
  a.effective_from_tick,a.approval_actor_ref,a.authority_decision_ref,a.source_ref,
  NULL::text,NULL::text,a.idempotency_key,a.recorded_at
FROM sw_finance.appropriation a
UNION ALL
SELECT 'ALLOCATION',a.allocation_ref,'ALLOCATION',a.allocation_ref,
  a.effective_from_tick,a.approval_actor_ref,a.authority_decision_ref,a.source_ref,
  NULL::text,NULL::text,a.idempotency_key,a.recorded_at
FROM sw_finance.allocation a
UNION ALL
SELECT 'COMMITMENT_CREATED',c.commitment_ref,'COMMITMENT',c.commitment_ref,
  c.effective_tick,gd.approver_ref,c.authority_decision_ref,c.source_ref,
  NULL::text,NULL::text,NULL::text,c.recorded_at
FROM sw_finance.commitment c
LEFT JOIN sw_governance.governance_decision gd
  ON gd.decision_id=c.authority_decision_ref
UNION ALL
SELECT 'COMMITMENT_LIFECYCLE',e.commitment_event_ref,'COMMITMENT',e.commitment_ref,
  e.effective_tick,e.actor_ref,e.authority_decision_ref,e.source_ref,
  NULL::text,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.commitment_event e
UNION ALL
SELECT 'COMMITMENT_REPLACEMENT',e.replacement_event_ref,'COMMITMENT',e.original_commitment_ref,
  e.effective_tick,e.actor_ref,e.authority_decision_ref,e.source_ref,
  e.source_watermark,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.commitment_replacement_event e
UNION ALL
SELECT 'EXPENDITURE_RECOGNISED',e.expenditure_ref,'ALLOCATION',e.allocation_ref,
  e.recognised_tick,e.actor_ref,e.authority_decision_ref,e.source_ref,
  NULL::text,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.expenditure e
UNION ALL
SELECT 'EXPENDITURE_REVERSAL',e.reversal_event_ref,'EXPENDITURE',e.expenditure_ref,
  e.effective_tick,e.actor_ref,e.authority_decision_ref,e.source_ref,
  e.source_watermark,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.expenditure_reversal_event e
UNION ALL
SELECT 'FUNDING_DECISION',f.funding_decision_ref,'POLICE_POST',f.post_id,
  f.effective_from_tick,f.authority_actor_ref,f.authority_decision_ref,f.source_ref,
  f.source_watermark,f.policy_version,NULL::text,f.recorded_at
FROM sw_finance.police_post_funding f
UNION ALL
SELECT 'FUNDING_EXCEPTION',e.exception_ref,'POLICE_POST',e.post_id,
  e.effective_from_tick,e.authority_actor_ref,e.authority_decision_ref,e.source_ref,
  NULL::text,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.funding_exception e
UNION ALL
SELECT 'SOURCE_HEALTH',e.status_event_ref,'SOURCE_DOMAIN',e.source_domain_ref,
  e.effective_tick,e.actor_ref,NULL::text,e.source_ref,
  e.source_watermark,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.source_status_event e
UNION ALL
SELECT 'SOURCE_SUPERSESSION',e.supersession_event_ref,e.source_kind,e.original_ref,
  e.effective_tick,e.actor_ref,e.authority_decision_ref,e.source_ref,
  e.source_watermark,NULL::text,e.idempotency_key,e.recorded_at
FROM sw_finance.source_supersession_event e;

COMMENT ON VIEW sw_finance.bp34_financial_audit_trace IS
  'Read-only unified trace of BP34 source approvals, commitments, expenditure, funding and correction events. Commitment creator is resolved from the linked BP30 governance decision approver. Idempotency keys are request-replay identifiers, not a universal cross-domain correlation ID.';

REVOKE ALL ON sw_finance.bp34_financial_audit_trace FROM PUBLIC,sw_game_command;
GRANT SELECT ON sw_finance.bp34_financial_audit_trace TO sw_game_readonly;

COMMIT;

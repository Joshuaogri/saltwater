-- BP34 explicit caller-supplied commitment idempotency.
-- Additive and backwards-compatible: retain the existing nine-argument writer.
BEGIN;

ALTER TABLE sw_finance.commitment
  ADD COLUMN IF NOT EXISTS idempotency_key text;

CREATE UNIQUE INDEX IF NOT EXISTS commitment_idempotency_key_uq
  ON sw_finance.commitment(idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE FUNCTION sw_finance.create_commitment(
  p_commitment_ref text,
  p_allocation_ref text,
  p_obligation_kind text,
  p_obligation_ref text,
  p_amount_minor_units bigint,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_source_ref text,
  p_idempotency_key text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $bp34_idempotent$
DECLARE
  v_allocation sw_finance.allocation%ROWTYPE;
  v_appropriation sw_finance.appropriation%ROWTYPE;
  v_budget sw_finance.budget_version%ROWTYPE;
  v_prior sw_finance.commitment%ROWTYPE;
  v_reserved bigint;
  v_allocated bigint;
BEGIN
  IF p_commitment_ref IS NULL OR length(trim(p_commitment_ref))=0
     OR p_allocation_ref IS NULL OR length(trim(p_allocation_ref))=0
     OR p_obligation_kind IS NULL OR length(trim(p_obligation_kind))=0
     OR p_obligation_ref IS NULL OR length(trim(p_obligation_ref))=0
     OR p_amount_minor_units IS NULL OR p_amount_minor_units<=0
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR length(trim(p_authority_decision_ref))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))<8 THEN
    RAISE EXCEPTION 'invalid BP34 commitment request or idempotency key';
  END IF;

  -- Serialise retries using the same key even when they target different allocations.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_idempotency_key,3407));

  SELECT * INTO v_prior
    FROM sw_finance.commitment
   WHERE commitment_ref=p_commitment_ref
      OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.commitment_ref=p_commitment_ref
       AND v_prior.allocation_ref=p_allocation_ref
       AND v_prior.obligation_kind=p_obligation_kind
       AND v_prior.obligation_ref=p_obligation_ref
       AND v_prior.amount_minor_units=p_amount_minor_units
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.source_ref=p_source_ref
       AND v_prior.idempotency_key=p_idempotency_key THEN
      RETURN p_commitment_ref;
    END IF;
    RAISE EXCEPTION 'commitment idempotency key or reference conflicts with prior source record';
  END IF;

  SELECT * INTO v_allocation
    FROM sw_finance.allocation
   WHERE allocation_ref=p_allocation_ref
   FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown budget allocation'; END IF;

  SELECT * INTO v_appropriation
    FROM sw_finance.appropriation
   WHERE appropriation_ref=v_allocation.appropriation_ref;
  SELECT * INTO v_budget
    FROM sw_finance.budget_version
   WHERE budget_version_ref=v_appropriation.budget_version_ref;

  IF p_effective_tick<v_allocation.effective_from_tick
     OR (v_allocation.effective_to_tick IS NOT NULL AND p_effective_tick>=v_allocation.effective_to_tick)
     OR p_effective_tick<v_appropriation.effective_from_tick
     OR (v_appropriation.effective_to_tick IS NOT NULL AND p_effective_tick>=v_appropriation.effective_to_tick)
     OR p_effective_tick<v_budget.effective_from_tick
     OR (v_budget.effective_to_tick IS NOT NULL AND p_effective_tick>=v_budget.effective_to_tick) THEN
    RAISE EXCEPTION 'commitment is outside the effective budget, appropriation or allocation period';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'CREATE_BUDGET_COMMITMENT',
    'BUDGET_ALLOCATION',p_allocation_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this budget commitment';
  END IF;

  SELECT coalesce(sum(a.allocated_minor_units),0) INTO v_allocated
    FROM sw_finance.allocation a
   WHERE a.appropriation_ref=v_appropriation.appropriation_ref
     AND a.effective_from_tick<=p_effective_tick
     AND (a.effective_to_tick IS NULL OR p_effective_tick<a.effective_to_tick);
  IF v_allocated>v_appropriation.ceiling_minor_units
     OR v_allocation.allocated_minor_units>v_appropriation.ceiling_minor_units THEN
    RAISE EXCEPTION 'budget allocations exceed the approved appropriation ceiling';
  END IF;

  SELECT
    coalesce((SELECT sum(greatest(c.amount_minor_units - (
      SELECT coalesce(sum(ce.released_amount_minor_units),0)
        FROM sw_finance.commitment_event ce
       WHERE ce.commitment_ref=c.commitment_ref
         AND ce.effective_tick<=p_effective_tick),0))
      FROM sw_finance.commitment c
     WHERE c.allocation_ref=p_allocation_ref
       AND c.effective_tick<=p_effective_tick),0)
    + coalesce((SELECT sum(greatest(e.amount_minor_units - (
      SELECT coalesce(sum(er.reversed_amount_minor_units),0)
        FROM sw_finance.expenditure_reversal_event er
       WHERE er.expenditure_ref=e.expenditure_ref
         AND er.effective_tick<=p_effective_tick),0))
      FROM sw_finance.expenditure e
     WHERE e.allocation_ref=p_allocation_ref
       AND e.recognised_tick<=p_effective_tick),0)
  INTO v_reserved;

  IF v_reserved+p_amount_minor_units>v_allocation.allocated_minor_units THEN
    RAISE EXCEPTION 'budget commitment exceeds available allocation capacity';
  END IF;

  INSERT INTO sw_finance.commitment(
    commitment_ref,allocation_ref,obligation_kind,obligation_ref,
    amount_minor_units,effective_tick,authority_decision_ref,source_ref,idempotency_key
  ) VALUES (
    p_commitment_ref,p_allocation_ref,p_obligation_kind,p_obligation_ref,
    p_amount_minor_units,p_effective_tick,p_authority_decision_ref,p_source_ref,p_idempotency_key
  );
  RETURN p_commitment_ref;
END
$bp34_idempotent$;

-- Keep the legacy nine-argument API, but give every new legacy-path
-- commitment a deterministic key. Existing pre-migration rows remain immutable.
CREATE OR REPLACE FUNCTION sw_finance.create_commitment(
  p_commitment_ref text,
  p_allocation_ref text,
  p_obligation_kind text,
  p_obligation_ref text,
  p_amount_minor_units bigint,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $bp34_legacy_compat$
DECLARE
  v_prior sw_finance.commitment%ROWTYPE;
BEGIN
  SELECT * INTO v_prior FROM sw_finance.commitment
   WHERE commitment_ref=p_commitment_ref;
  IF FOUND THEN
    IF v_prior.allocation_ref=p_allocation_ref
       AND v_prior.obligation_kind=p_obligation_kind
       AND v_prior.obligation_ref=p_obligation_ref
       AND v_prior.amount_minor_units=p_amount_minor_units
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_commitment_ref;
    END IF;
    RAISE EXCEPTION 'commitment idempotency reference conflicts with prior source record';
  END IF;

  RETURN sw_finance.create_commitment(
    p_commitment_ref,p_allocation_ref,p_obligation_kind,p_obligation_ref,
    p_amount_minor_units,p_effective_tick,p_authority_decision_ref,p_actor_ref,
    p_source_ref,'legacy:commitment:'||p_commitment_ref
  );
END
$bp34_legacy_compat$;

-- Preserve the read-only audit contract while exposing the newly stored key.
CREATE OR REPLACE VIEW sw_finance.bp34_financial_audit_trace
WITH (security_barrier=true)
AS
SELECT base.event_type,base.event_ref,base.subject_kind,base.subject_ref,
  base.effective_tick,base.actor_ref,base.authority_decision_ref,base.source_ref,
  base.source_watermark,base.policy_version,base.idempotency_key,base.recorded_at,
  link.correlation_id
FROM (
  SELECT 'BUDGET_VERSION'::text AS event_type,b.budget_version_ref AS event_ref,
    'BUDGET_VERSION'::text AS subject_kind,b.budget_version_ref AS subject_ref,
    b.effective_from_tick AS effective_tick,b.approval_actor_ref AS actor_ref,
    b.approval_decision_ref AS authority_decision_ref,b.source_ref,
    NULL::text AS source_watermark,NULL::text AS policy_version,
    b.idempotency_key,b.recorded_at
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
    NULL::text,NULL::text,c.idempotency_key,c.recorded_at
  FROM sw_finance.commitment c
  LEFT JOIN sw_governance.governance_decision gd ON gd.decision_id=c.authority_decision_ref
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
  FROM sw_finance.source_supersession_event e
) base
LEFT JOIN sw_finance.financial_correlation_link link
  ON link.event_type=base.event_type AND link.event_ref=base.event_ref;

REVOKE ALL ON FUNCTION sw_finance.create_commitment(
  text,text,text,text,bigint,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.create_commitment(
  text,text,text,text,bigint,bigint,text,text,text,text
) TO sw_game_command;

COMMENT ON COLUMN sw_finance.commitment.idempotency_key IS
  'Optional caller-supplied immutable request key. New ten-argument create_commitment calls require it; legacy nine-argument calls remain supported.';

COMMIT;

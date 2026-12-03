-- BP34 idempotent police-post funding decision writer.
-- Existing funding decisions remain immutable; pre-migration rows keep a NULL
-- idempotency key rather than receiving invented request provenance.
BEGIN;

ALTER TABLE sw_finance.police_post_funding
  ADD COLUMN idempotency_key text;

CREATE UNIQUE INDEX police_post_funding_idempotency_uidx
  ON sw_finance.police_post_funding(idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE FUNCTION sw_finance.record_police_post_funding(
  p_funding_decision_ref text,
  p_post_id text,
  p_budget_version_ref text,
  p_appropriation_ref text,
  p_allocation_ref text,
  p_commitment_ref text,
  p_required_minor_units bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_source_watermark text,
  p_policy_version text,
  p_reason_code text,
  p_source_domain_ref text,
  p_idempotency_key text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_police,sw_governance
AS $funding$
DECLARE
  v_prior sw_finance.police_post_funding%ROWTYPE;
BEGIN
  IF p_funding_decision_ref IS NULL OR btrim(p_funding_decision_ref)=''
     OR p_post_id IS NULL OR btrim(p_post_id)=''
     OR p_budget_version_ref IS NULL OR btrim(p_budget_version_ref)=''
     OR p_appropriation_ref IS NULL OR btrim(p_appropriation_ref)=''
     OR p_allocation_ref IS NULL OR btrim(p_allocation_ref)=''
     OR p_commitment_ref IS NULL OR btrim(p_commitment_ref)=''
     OR p_required_minor_units IS NULL OR p_required_minor_units<=0
     OR p_authority_decision_ref IS NULL OR btrim(p_authority_decision_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR p_source_watermark IS NULL OR btrim(p_source_watermark)=''
     OR p_policy_version IS NULL OR btrim(p_policy_version)=''
     OR p_reason_code IS NULL OR btrim(p_reason_code)=''
     OR p_source_domain_ref IS NULL OR btrim(p_source_domain_ref)=''
     OR p_idempotency_key IS NULL OR btrim(p_idempotency_key)=''
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid BP34 police-post funding decision request';
  END IF;

  PERFORM pg_advisory_xact_lock(3405,hashtext(p_idempotency_key));

  SELECT * INTO v_prior
  FROM sw_finance.police_post_funding
  WHERE funding_decision_ref=p_funding_decision_ref
     OR idempotency_key=p_idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_prior.funding_decision_ref=p_funding_decision_ref
       AND v_prior.post_id=p_post_id
       AND v_prior.budget_version_ref=p_budget_version_ref
       AND v_prior.appropriation_ref=p_appropriation_ref
       AND v_prior.allocation_ref=p_allocation_ref
       AND v_prior.commitment_ref=p_commitment_ref
       AND v_prior.required_minor_units=p_required_minor_units
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.authority_actor_ref=p_actor_ref
       AND v_prior.effective_from_tick=p_effective_from_tick
       AND v_prior.effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
       AND v_prior.source_watermark=p_source_watermark
       AND v_prior.policy_version=p_policy_version
       AND v_prior.reason_code=p_reason_code
       AND v_prior.source_domain_ref=p_source_domain_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_funding_decision_ref;
    END IF;
    RAISE EXCEPTION 'police-post funding decision idempotency reference conflicts with prior record';
  END IF;

  PERFORM 1 FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown police post for funding decision'; END IF;

  PERFORM 1 FROM sw_finance.commitment
  WHERE commitment_ref=p_commitment_ref
    AND allocation_ref=p_allocation_ref
    AND obligation_kind='police_post'
    AND obligation_ref=p_post_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'funding decision commitment must match the post and allocation';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'APPROVE_POLICE_POST_FUNDING',
    'POLICE_POST',p_post_id,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this police-post funding decision';
  END IF;

  INSERT INTO sw_finance.police_post_funding(
    funding_decision_ref,post_id,budget_version_ref,appropriation_ref,
    allocation_ref,commitment_ref,required_minor_units,authority_decision_ref,
    authority_actor_ref,effective_from_tick,effective_to_tick,source_watermark,
    policy_version,reason_code,source_domain_ref,idempotency_key,source_ref
  ) VALUES (
    p_funding_decision_ref,p_post_id,p_budget_version_ref,p_appropriation_ref,
    p_allocation_ref,p_commitment_ref,p_required_minor_units,p_authority_decision_ref,
    p_actor_ref,p_effective_from_tick,p_effective_to_tick,p_source_watermark,
    p_policy_version,p_reason_code,p_source_domain_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_funding_decision_ref;
END
$funding$;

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
    f.source_watermark,f.policy_version,f.idempotency_key,f.recorded_at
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

COMMENT ON FUNCTION sw_finance.record_police_post_funding(
  text,text,text,text,text,text,bigint,text,text,bigint,bigint,text,text,text,text,text,text
) IS
  'BP34 controlled, BP30-authorised, idempotent police-post funding decision writer. Exact request replay returns the original immutable decision; conflicting reuse is rejected.';

COMMENT ON VIEW sw_finance.bp34_financial_audit_trace IS
  'Read-only unified BP34 financial provenance trace. Funding-decision idempotency keys are preserved separately from optional correlation IDs.';

REVOKE ALL ON FUNCTION sw_finance.record_police_post_funding(
  text,text,text,text,text,text,bigint,text,text,bigint,bigint,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_police_post_funding(
  text,text,text,text,text,text,bigint,text,text,bigint,bigint,text,text,text,text,text,text
) TO sw_game_command;

COMMIT;

-- BP34 authorised cross-domain correlation links for immutable financial events.
-- Correlation is explicit metadata; it never changes amounts, balances or event chronology.
BEGIN;

CREATE TABLE sw_finance.financial_correlation_link (
  correlation_link_ref text PRIMARY KEY,
  correlation_id text NOT NULL,
  event_type text NOT NULL CHECK(event_type IN (
    'BUDGET_VERSION','APPROPRIATION','ALLOCATION','COMMITMENT_CREATED',
    'COMMITMENT_LIFECYCLE','COMMITMENT_REPLACEMENT','EXPENDITURE_RECOGNISED',
    'EXPENDITURE_REVERSAL','FUNDING_DECISION','FUNDING_EXCEPTION',
    'SOURCE_HEALTH','SOURCE_SUPERSESSION'
  )),
  event_ref text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(event_type,event_ref),
  CHECK(length(btrim(correlation_id))>=8
    AND length(btrim(event_ref))>0
    AND length(btrim(authority_decision_ref))>0
    AND length(btrim(actor_ref))>0
    AND length(btrim(idempotency_key))>=8
    AND length(btrim(source_ref))>0)
);

CREATE INDEX financial_correlation_link_group_idx
  ON sw_finance.financial_correlation_link(correlation_id,event_type,event_ref);

CREATE TRIGGER financial_correlation_link_immutable
  BEFORE UPDATE OR DELETE ON sw_finance.financial_correlation_link
  FOR EACH ROW EXECUTE FUNCTION sw_finance.reject_financial_source_mutation();
CREATE TRIGGER financial_correlation_link_no_truncate
  BEFORE TRUNCATE ON sw_finance.financial_correlation_link
  FOR EACH STATEMENT EXECUTE FUNCTION sw_finance.reject_financial_source_mutation();

CREATE FUNCTION sw_finance.record_financial_correlation_link(
  p_link_ref text,
  p_correlation_id text,
  p_event_type text,
  p_event_ref text,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $correlation$
DECLARE
  v_prior sw_finance.financial_correlation_link%ROWTYPE;
  v_event sw_finance.bp34_financial_audit_trace%ROWTYPE;
BEGIN
  IF p_link_ref IS NULL OR btrim(p_link_ref)=''
     OR p_correlation_id IS NULL OR length(btrim(p_correlation_id))<8
     OR p_event_type IS NULL OR btrim(p_event_type)=''
     OR p_event_ref IS NULL OR btrim(p_event_ref)=''
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR btrim(p_authority_decision_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid BP34 financial correlation link';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_correlation_id,3405));

  SELECT * INTO v_prior
  FROM sw_finance.financial_correlation_link
  WHERE correlation_link_ref=p_link_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.correlation_link_ref=p_link_ref
       AND v_prior.correlation_id=p_correlation_id
       AND v_prior.event_type=p_event_type
       AND v_prior.event_ref=p_event_ref
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_link_ref;
    END IF;
    RAISE EXCEPTION 'BP34 financial correlation idempotency conflict';
  END IF;

  SELECT * INTO v_event
  FROM sw_finance.bp34_financial_audit_trace
  WHERE event_type=p_event_type AND event_ref=p_event_ref;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP34 correlation target event does not exist in the financial audit trace';
  END IF;
  IF v_event.effective_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP34 correlation effective tick must match the target event';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'CORRELATE_FINANCIAL_RECORDS',
    'FINANCIAL_CORRELATION',p_correlation_id,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this financial correlation link';
  END IF;

  INSERT INTO sw_finance.financial_correlation_link(
    correlation_link_ref,correlation_id,event_type,event_ref,effective_tick,
    authority_decision_ref,actor_ref,idempotency_key,source_ref
  ) VALUES (
    p_link_ref,p_correlation_id,p_event_type,p_event_ref,p_effective_tick,
    p_authority_decision_ref,p_actor_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_link_ref;
END
$correlation$;

CREATE OR REPLACE VIEW sw_finance.bp34_financial_audit_trace
WITH (security_barrier=true)
AS
SELECT base.event_type,base.event_ref,base.subject_kind,base.subject_ref,
  base.effective_tick,base.actor_ref,base.authority_decision_ref,base.source_ref,
  base.source_watermark,base.policy_version,base.idempotency_key,base.recorded_at,
  link.correlation_id
FROM (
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
  FROM sw_finance.source_supersession_event e
) base
LEFT JOIN sw_finance.financial_correlation_link link
  ON link.event_type=base.event_type AND link.event_ref=base.event_ref;

COMMENT ON VIEW sw_finance.bp34_financial_audit_trace IS
  'Read-only unified BP34 financial provenance trace. correlation_id is an explicitly authorised immutable grouping link; idempotency_key remains a separate replay-protection key.';

REVOKE ALL ON sw_finance.financial_correlation_link FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_finance.record_financial_correlation_link(
  text,text,text,text,bigint,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_financial_correlation_link(
  text,text,text,text,bigint,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON sw_finance.bp34_financial_audit_trace FROM PUBLIC,sw_game_command;
GRANT SELECT ON sw_finance.bp34_financial_audit_trace TO sw_game_readonly;

COMMIT;

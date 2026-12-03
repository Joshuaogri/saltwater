-- BP34 minimum police budget/appropriation/allocation/commitment source
-- and BP05 read-only funded-post assessment interface.
-- This bounded slice does not select a Saltwater currency or accounting basis.
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_finance;
GRANT USAGE ON SCHEMA sw_finance TO sw_game_command,sw_game_readonly;

CREATE TABLE sw_finance.budget_version (
  budget_version_ref text PRIMARY KEY,
  owner_institution_ref text NOT NULL,
  version_no integer NOT NULL CHECK(version_no>0),
  currency_ref text NOT NULL,
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  approval_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(owner_institution_ref,version_no),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(owner_institution_ref))>0 AND length(trim(currency_ref))>0
    AND length(trim(approval_decision_ref))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.appropriation (
  appropriation_ref text PRIMARY KEY,
  budget_version_ref text NOT NULL REFERENCES sw_finance.budget_version,
  purpose_ref text NOT NULL,
  ceiling_minor_units bigint NOT NULL CHECK(ceiling_minor_units>0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  authority_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(purpose_ref))>0 AND length(trim(authority_decision_ref))>0
    AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.allocation (
  allocation_ref text PRIMARY KEY,
  appropriation_ref text NOT NULL REFERENCES sw_finance.appropriation,
  cost_centre_ref text NOT NULL,
  allocated_minor_units bigint NOT NULL CHECK(allocated_minor_units>0),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  authority_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(cost_centre_ref))>0 AND length(trim(authority_decision_ref))>0
    AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.commitment (
  commitment_ref text PRIMARY KEY,
  allocation_ref text NOT NULL REFERENCES sw_finance.allocation,
  obligation_kind text NOT NULL,
  obligation_ref text NOT NULL,
  amount_minor_units bigint NOT NULL CHECK(amount_minor_units>0),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(obligation_kind))>0 AND length(trim(obligation_ref))>0
    AND length(trim(authority_decision_ref))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.commitment_event (
  commitment_event_ref text PRIMARY KEY,
  commitment_ref text NOT NULL REFERENCES sw_finance.commitment,
  event_kind text NOT NULL CHECK(event_kind IN ('RELEASED','CANCELLED','REDUCED','SETTLED')),
  released_amount_minor_units bigint NOT NULL CHECK(released_amount_minor_units>0),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(actor_ref))>0
    AND length(trim(idempotency_key))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.expenditure (
  expenditure_ref text PRIMARY KEY,
  allocation_ref text NOT NULL REFERENCES sw_finance.allocation,
  source_transaction_ref text NOT NULL,
  amount_minor_units bigint NOT NULL CHECK(amount_minor_units>0),
  recognised_tick bigint NOT NULL CHECK(recognised_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(allocation_ref,source_transaction_ref),
  CHECK(length(trim(source_transaction_ref))>0 AND length(trim(authority_decision_ref))>0
    AND length(trim(actor_ref))>0 AND length(trim(idempotency_key))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.expenditure_reversal_event (
  reversal_event_ref text PRIMARY KEY,
  expenditure_ref text NOT NULL REFERENCES sw_finance.expenditure,
  reversed_amount_minor_units bigint NOT NULL CHECK(reversed_amount_minor_units>0),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_watermark text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(actor_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_watermark))>0
    AND length(trim(idempotency_key))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.police_post_funding (
  funding_decision_ref text PRIMARY KEY,
  post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  budget_version_ref text NOT NULL REFERENCES sw_finance.budget_version,
  appropriation_ref text NOT NULL REFERENCES sw_finance.appropriation,
  allocation_ref text NOT NULL REFERENCES sw_finance.allocation,
  commitment_ref text NOT NULL REFERENCES sw_finance.commitment,
  required_minor_units bigint NOT NULL CHECK(required_minor_units>0),
  authority_decision_ref text NOT NULL,
  authority_actor_ref text NOT NULL,
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_watermark text NOT NULL,
  policy_version text NOT NULL,
  reason_code text NOT NULL,
  source_domain_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(authority_actor_ref))>0
    AND length(trim(source_watermark))>0 AND length(trim(policy_version))>0
    AND length(trim(reason_code))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.funding_exception (
  exception_ref text PRIMARY KEY,
  post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  exception_reason text NOT NULL,
  authority_decision_ref text NOT NULL,
  authority_actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(exception_reason))>0 AND length(trim(authority_decision_ref))>0
    AND length(trim(authority_actor_ref))>0 AND length(trim(idempotency_key))>0
    AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.source_status_event (
  status_event_ref text PRIMARY KEY,
  source_domain_ref text NOT NULL,
  source_status text NOT NULL CHECK(source_status IN ('available','degraded','unavailable')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_watermark text NOT NULL,
  actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(source_domain_ref,effective_tick),
  CHECK(length(trim(source_domain_ref))>0 AND length(trim(source_watermark))>0
    AND length(trim(actor_ref))>0 AND length(trim(idempotency_key))>0
    AND length(trim(source_ref))>0)
);

CREATE INDEX finance_commitment_allocation_effective_idx
  ON sw_finance.commitment(allocation_ref,effective_tick);
CREATE INDEX finance_commitment_event_effective_idx
  ON sw_finance.commitment_event(commitment_ref,effective_tick);
CREATE INDEX finance_expenditure_allocation_tick_idx
  ON sw_finance.expenditure(allocation_ref,recognised_tick);
CREATE INDEX finance_expenditure_reversal_effective_idx
  ON sw_finance.expenditure_reversal_event(expenditure_ref,effective_tick);
CREATE INDEX finance_source_status_history_idx
  ON sw_finance.source_status_event(source_domain_ref,effective_tick DESC);
CREATE INDEX finance_funding_exception_effective_idx
  ON sw_finance.funding_exception(post_id,effective_from_tick,effective_to_tick);
CREATE INDEX finance_post_funding_effective_idx
  ON sw_finance.police_post_funding(post_id,effective_from_tick,effective_to_tick);

CREATE TABLE sw_finance.source_supersession_event (
  supersession_event_ref text PRIMARY KEY,
  source_kind text NOT NULL CHECK(source_kind IN ('BUDGET_VERSION','BUDGET_APPROPRIATION','BUDGET_ALLOCATION')),
  original_ref text NOT NULL,
  replacement_ref text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_watermark text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(source_kind,original_ref),
  CHECK(original_ref<>replacement_ref),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(actor_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_watermark))>0
    AND length(trim(idempotency_key))>=8 AND length(trim(source_ref))>0)
);

CREATE INDEX source_supersession_effective_idx
  ON sw_finance.source_supersession_event(source_kind,original_ref,effective_tick);

CREATE TABLE sw_finance.commitment_replacement_event (
  replacement_event_ref text PRIMARY KEY,
  original_commitment_ref text NOT NULL REFERENCES sw_finance.commitment,
  replacement_commitment_ref text NOT NULL REFERENCES sw_finance.commitment,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_watermark text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(original_commitment_ref),
  CHECK(original_commitment_ref<>replacement_commitment_ref),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(actor_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_watermark))>0
    AND length(trim(idempotency_key))>=8 AND length(trim(source_ref))>0)
);

CREATE INDEX commitment_replacement_effective_idx
  ON sw_finance.commitment_replacement_event(original_commitment_ref,effective_tick);

CREATE FUNCTION sw_finance.reject_financial_source_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $bp34$
BEGIN
  RAISE EXCEPTION '% is append-only; use a superseding version or compensating source record',TG_TABLE_NAME;
END
$bp34$;

DO $bp34$
DECLARE v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'budget_version','appropriation','allocation','source_supersession_event','commitment','commitment_replacement_event',
    'commitment_event','expenditure','expenditure_reversal_event','police_post_funding','funding_exception','source_status_event'
  ] LOOP
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON sw_finance.%I FOR EACH ROW EXECUTE FUNCTION sw_finance.reject_financial_source_mutation()',
      v_table||'_immutable',v_table
    );
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE TRUNCATE ON sw_finance.%I FOR EACH STATEMENT EXECUTE FUNCTION sw_finance.reject_financial_source_mutation()',
      v_table||'_no_truncate',v_table
    );
  END LOOP;
END
$bp34$;

CREATE FUNCTION sw_finance.resolve_source_supersession(
  p_source_kind text,p_source_ref text,p_as_of_tick bigint
) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $resolve$
  WITH RECURSIVE lineage(source_ref,depth) AS (
    SELECT p_source_ref,0
    UNION ALL
    SELECT e.replacement_ref,l.depth+1
    FROM lineage l
    JOIN sw_finance.source_supersession_event e
      ON e.source_kind=p_source_kind
     AND e.original_ref=l.source_ref
     AND e.effective_tick<=p_as_of_tick
    WHERE l.depth<64
  )
  SELECT source_ref FROM lineage ORDER BY depth DESC LIMIT 1
$resolve$;

CREATE FUNCTION sw_finance.resolve_commitment_replacement(
  p_commitment_ref text,p_as_of_tick bigint
) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $resolve_commitment$
  WITH RECURSIVE lineage(commitment_ref,depth) AS (
    SELECT p_commitment_ref,0
    UNION ALL
    SELECT e.replacement_commitment_ref,l.depth+1
    FROM lineage l
    JOIN sw_finance.commitment_replacement_event e
      ON e.original_commitment_ref=l.commitment_ref
     AND e.effective_tick<=p_as_of_tick
    WHERE l.depth<64
  )
  SELECT commitment_ref FROM lineage ORDER BY depth DESC LIMIT 1
$resolve_commitment$;

CREATE FUNCTION sw_finance.assess_police_post_funding(
  p_post_id text,
  p_as_of_tick bigint
)
RETURNS TABLE(
  post_id text,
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
  exception_reason text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_police,sw_governance
AS $bp34$
  WITH selected AS (
    SELECT f.*,p.post_status,b.currency_ref,a.ceiling_minor_units,
           a.effective_from_tick AS appropriation_from,
           a.effective_to_tick AS appropriation_to,
           a.budget_version_ref AS appropriation_budget_version_ref,
           l.appropriation_ref AS allocation_appropriation_ref,
           l.allocated_minor_units,
           c.allocation_ref AS commitment_allocation_ref,
           c.commitment_ref AS resolved_commitment_ref,
           greatest(c.amount_minor_units - (SELECT coalesce(sum(ce_amount.released_amount_minor_units),0)
             FROM sw_finance.commitment_event ce_amount
            WHERE ce_amount.commitment_ref=c.commitment_ref
              AND ce_amount.effective_tick<=p_as_of_tick),0) AS committed_minor_units,
           c.obligation_kind,c.obligation_ref,c.effective_tick AS commitment_tick,
           (c.amount_minor_units - (SELECT coalesce(sum(ce.released_amount_minor_units),0)
              FROM sw_finance.commitment_event ce
             WHERE ce.commitment_ref=c.commitment_ref
               AND ce.effective_tick<=p_as_of_tick))<=0 AS commitment_released,
           (SELECT coalesce(sum(greatest(x.amount_minor_units - (SELECT coalesce(sum(xe.released_amount_minor_units),0)
                   FROM sw_finance.commitment_event xe
                  WHERE xe.commitment_ref=x.commitment_ref
                    AND xe.effective_tick<=p_as_of_tick),0)),0)
              FROM sw_finance.commitment x
             WHERE x.allocation_ref=l.allocation_ref
               AND x.effective_tick<=p_as_of_tick
           ) AS active_commitments,
           (SELECT coalesce(sum(greatest(e.amount_minor_units - (
                     SELECT coalesce(sum(er.reversed_amount_minor_units),0)
                     FROM sw_finance.expenditure_reversal_event er
                     WHERE er.expenditure_ref=e.expenditure_ref
                       AND er.effective_tick<=p_as_of_tick
                   ),0)),0)
              FROM sw_finance.expenditure e
             WHERE e.allocation_ref=l.allocation_ref
               AND e.recognised_tick<=p_as_of_tick
           ) AS recognised_expenditure,
           b.effective_from_tick AS budget_from,b.effective_to_tick AS budget_to,
           l.effective_from_tick AS allocation_from,l.effective_to_tick AS allocation_to,
           (SELECT se.source_status FROM sw_finance.source_status_event se
             WHERE se.source_domain_ref=f.source_domain_ref
               AND se.effective_tick<=p_as_of_tick
             ORDER BY se.effective_tick DESC,se.status_event_ref DESC LIMIT 1) AS source_status,
           (SELECT se.source_watermark FROM sw_finance.source_status_event se
             WHERE se.source_domain_ref=f.source_domain_ref
               AND se.effective_tick<=p_as_of_tick
             ORDER BY se.effective_tick DESC,se.status_event_ref DESC LIMIT 1) AS source_status_watermark
      FROM sw_finance.police_post_funding f
      JOIN sw_police.authorised_post p ON p.post_id=f.post_id
      JOIN sw_finance.budget_version b
        ON b.budget_version_ref=sw_finance.resolve_source_supersession(
          'BUDGET_VERSION',f.budget_version_ref,p_as_of_tick)
      JOIN sw_finance.appropriation a
        ON a.appropriation_ref=sw_finance.resolve_source_supersession(
          'BUDGET_APPROPRIATION',f.appropriation_ref,p_as_of_tick)
      JOIN sw_finance.allocation l
        ON l.allocation_ref=sw_finance.resolve_source_supersession(
          'BUDGET_ALLOCATION',f.allocation_ref,p_as_of_tick)
      JOIN sw_finance.commitment c
        ON c.commitment_ref=sw_finance.resolve_commitment_replacement(f.commitment_ref,p_as_of_tick)
     WHERE f.post_id=p_post_id
       AND f.effective_from_tick<=p_as_of_tick
       AND (f.effective_to_tick IS NULL OR p_as_of_tick<f.effective_to_tick)
     ORDER BY f.effective_from_tick DESC,f.funding_decision_ref DESC
     LIMIT 1
  ), request_post AS (
    SELECT p.post_id,p.post_status
    FROM sw_police.authorised_post p
    WHERE p.post_id=p_post_id
  ), authority_check AS MATERIALIZED (
    -- Resolve BP30 grant events once against this assessment statement's
    -- snapshot. Keeping the decision check explicit prevents planner
    -- pull-up/re-evaluation from obscuring the effective-tick authority state.
    SELECT s.post_id,
      sw_governance.decision_authorises(
        s.authority_decision_ref,s.authority_actor_ref,
        'APPROVE_POLICE_POST_FUNDING','POLICE_POST',s.post_id,p_as_of_tick
      ) AS authorised
    FROM selected s
  ), active_exception AS (
    SELECT e.exception_ref,e.exception_reason
    FROM sw_finance.funding_exception e
    WHERE e.post_id=p_post_id
      AND e.effective_from_tick<=p_as_of_tick
      AND (e.effective_to_tick IS NULL OR p_as_of_tick<e.effective_to_tick)
      AND sw_governance.decision_authorises(
        e.authority_decision_ref,e.authority_actor_ref,
        'AUTHORISE_POLICE_POST_FUNDING_EXCEPTION','POLICE_POST',e.post_id,p_as_of_tick
      )
    ORDER BY e.effective_from_tick DESC,e.exception_ref DESC
    LIMIT 1
  )
  SELECT COALESCE(s.post_id,rp.post_id),p_as_of_tick,
    CASE
      WHEN rp.post_id IS NULL THEN 'funding_pending'
      WHEN rp.post_status='frozen' THEN 'funding_suspended'
      WHEN rp.post_status='abolished' THEN 'unfunded'
      WHEN ex.exception_ref IS NOT NULL THEN 'funding_exception'
      WHEN s.post_id IS NULL THEN 'funding_pending'
      WHEN s.source_status IS NULL OR s.source_status<>'available' THEN 'funding_pending'
      WHEN NOT COALESCE(ac.authorised,false) THEN 'funding_pending'
      WHEN s.post_status NOT IN ('vacant','filled') THEN 'funding_pending'
      WHEN s.commitment_released THEN 'unfunded'
      WHEN p_as_of_tick<s.budget_from OR (s.budget_to IS NOT NULL AND p_as_of_tick>=s.budget_to)
        OR p_as_of_tick<s.appropriation_from
        OR (s.appropriation_to IS NOT NULL AND p_as_of_tick>=s.appropriation_to)
        OR p_as_of_tick<s.allocation_from
        OR (s.allocation_to IS NOT NULL AND p_as_of_tick>=s.allocation_to)
        OR s.commitment_tick>p_as_of_tick
        THEN 'unfunded'
      WHEN s.obligation_kind<>'police_post' OR s.obligation_ref<>s.post_id
        OR s.appropriation_budget_version_ref<>s.budget_version_ref
        OR s.allocation_appropriation_ref<>s.appropriation_ref
        OR s.commitment_allocation_ref<>s.allocation_ref
        OR s.committed_minor_units<s.required_minor_units
        OR s.active_commitments+s.recognised_expenditure>s.allocated_minor_units
        OR s.allocated_minor_units>s.ceiling_minor_units
        OR (SELECT coalesce(sum(a2.allocated_minor_units),0)
              FROM sw_finance.allocation a2
             WHERE a2.appropriation_ref=s.appropriation_ref
               AND a2.effective_from_tick<=p_as_of_tick
               AND (a2.effective_to_tick IS NULL OR p_as_of_tick<a2.effective_to_tick)
           )>s.ceiling_minor_units
        THEN 'unfunded'
      ELSE 'funded'
    END,
    s.funding_decision_ref,s.budget_version_ref,s.appropriation_ref,
    s.allocation_ref,s.resolved_commitment_ref,s.authority_decision_ref,
    s.effective_from_tick,s.effective_to_tick,s.source_watermark,
    s.policy_version,
    CASE
      WHEN s.post_id IS NULL THEN 'FUNDING_SOURCE_MISSING'
      WHEN s.source_status IS NULL THEN 'FINANCE_SOURCE_STATUS_MISSING'
      WHEN s.source_status='unavailable' THEN 'FINANCE_SOURCE_UNAVAILABLE'
      WHEN s.source_status='degraded' THEN 'FINANCE_SOURCE_DEGRADED'
      WHEN s.commitment_released THEN 'COMMITMENT_RELEASED'
      WHEN s.committed_minor_units<s.required_minor_units THEN 'COMMITMENT_BALANCE_INSUFFICIENT'
      ELSE s.reason_code
    END,
    s.source_status,s.source_status_watermark,ex.exception_ref,ex.exception_reason
  FROM (SELECT 1) request
  LEFT JOIN request_post rp ON true
  LEFT JOIN selected s ON true
  LEFT JOIN authority_check ac ON ac.post_id=s.post_id
  LEFT JOIN active_exception ex ON true
$bp34$;

CREATE FUNCTION sw_finance.create_commitment(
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
AS $bp34$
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
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 commitment request';
  END IF;

  SELECT * INTO v_allocation
  FROM sw_finance.allocation
  WHERE allocation_ref=p_allocation_ref
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown budget allocation'; END IF;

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
    coalesce((SELECT sum(greatest(c.amount_minor_units - (SELECT coalesce(sum(ce.released_amount_minor_units),0)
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
          AND er.effective_tick<=p_effective_tick
      ),0))
      FROM sw_finance.expenditure e
      WHERE e.allocation_ref=p_allocation_ref
        AND e.recognised_tick<=p_effective_tick),0)
  INTO v_reserved;

  IF v_reserved+p_amount_minor_units>v_allocation.allocated_minor_units THEN
    RAISE EXCEPTION 'budget commitment exceeds available allocation capacity';
  END IF;

  INSERT INTO sw_finance.commitment(
    commitment_ref,allocation_ref,obligation_kind,obligation_ref,
    amount_minor_units,effective_tick,authority_decision_ref,source_ref
  ) VALUES (
    p_commitment_ref,p_allocation_ref,p_obligation_kind,p_obligation_ref,
    p_amount_minor_units,p_effective_tick,p_authority_decision_ref,p_source_ref
  );
  RETURN p_commitment_ref;
END
$bp34$;


CREATE FUNCTION sw_finance.release_commitment(
  p_event_ref text,
  p_commitment_ref text,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $bp34$
DECLARE
  v_commitment sw_finance.commitment%ROWTYPE;
  v_prior sw_finance.commitment_event%ROWTYPE;
  v_remaining bigint;
BEGIN
  IF p_event_ref IS NULL OR length(trim(p_event_ref))=0
     OR p_commitment_ref IS NULL OR length(trim(p_commitment_ref))=0
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR length(trim(p_authority_decision_ref))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 commitment release request';
  END IF;

  SELECT * INTO v_commitment
  FROM sw_finance.commitment
  WHERE commitment_ref=p_commitment_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown budget commitment'; END IF;

  PERFORM 1 FROM sw_finance.allocation
  WHERE allocation_ref=v_commitment.allocation_ref
  FOR UPDATE;

  SELECT * INTO v_prior
  FROM sw_finance.commitment_event
  WHERE commitment_event_ref=p_event_ref
     OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.commitment_event_ref=p_event_ref
       AND v_prior.commitment_ref=p_commitment_ref
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_event_ref;
    END IF;
    RAISE EXCEPTION 'commitment release reference conflicts with prior event';
  END IF;

  IF p_effective_tick<v_commitment.effective_tick THEN
    RAISE EXCEPTION 'commitment cannot be released before it becomes effective';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'RELEASE_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT',p_commitment_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this commitment release';
  END IF;

  SELECT v_commitment.amount_minor_units-coalesce(sum(released_amount_minor_units),0)
    INTO v_remaining
    FROM sw_finance.commitment_event
   WHERE commitment_ref=p_commitment_ref
     AND effective_tick<=p_effective_tick;
  v_remaining := coalesce(v_remaining,v_commitment.amount_minor_units);
  IF v_remaining<=0 THEN RAISE EXCEPTION 'commitment has no unreleased balance'; END IF;

  INSERT INTO sw_finance.commitment_event(
    commitment_event_ref,commitment_ref,event_kind,released_amount_minor_units,effective_tick,
    authority_decision_ref,actor_ref,idempotency_key,source_ref
  ) VALUES (
    p_event_ref,p_commitment_ref,'RELEASED',v_remaining,p_effective_tick,
    p_authority_decision_ref,p_actor_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_event_ref;
END
$bp34$;

CREATE FUNCTION sw_finance.record_funding_exception(
  p_exception_ref text,
  p_post_id text,
  p_effective_from_tick bigint,
  p_effective_to_tick bigint,
  p_exception_reason text,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_police,sw_governance
AS $bp34$
DECLARE
  v_prior sw_finance.funding_exception%ROWTYPE;
BEGIN
  IF p_exception_ref IS NULL OR length(trim(p_exception_ref))=0
     OR p_post_id IS NULL OR length(trim(p_post_id))=0
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<=p_effective_from_tick)
     OR p_exception_reason IS NULL OR length(trim(p_exception_reason))=0
     OR p_authority_decision_ref IS NULL OR length(trim(p_authority_decision_ref))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 funding exception request';
  END IF;

  PERFORM 1 FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown police post for funding exception'; END IF;

  SELECT * INTO v_prior FROM sw_finance.funding_exception
  WHERE exception_ref=p_exception_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.exception_ref=p_exception_ref
       AND v_prior.post_id=p_post_id
       AND v_prior.effective_from_tick=p_effective_from_tick
       AND v_prior.effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
       AND v_prior.exception_reason=p_exception_reason
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.authority_actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_exception_ref;
    END IF;
    RAISE EXCEPTION 'funding exception idempotency reference conflicts with prior record';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,
    'AUTHORISE_POLICE_POST_FUNDING_EXCEPTION','POLICE_POST',
    p_post_id,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this funding exception';
  END IF;

  INSERT INTO sw_finance.funding_exception(
    exception_ref,post_id,effective_from_tick,effective_to_tick,
    exception_reason,authority_decision_ref,authority_actor_ref,
    idempotency_key,source_ref
  ) VALUES (
    p_exception_ref,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_exception_reason,p_authority_decision_ref,p_actor_ref,
    p_idempotency_key,p_source_ref
  );
  RETURN p_exception_ref;
END
$bp34$;

CREATE FUNCTION sw_finance.record_expenditure(
  p_expenditure_ref text,
  p_allocation_ref text,
  p_source_transaction_ref text,
  p_amount_minor_units bigint,
  p_recognised_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $bp34$
DECLARE
  v_allocation sw_finance.allocation%ROWTYPE;
  v_appropriation sw_finance.appropriation%ROWTYPE;
  v_budget sw_finance.budget_version%ROWTYPE;
  v_prior sw_finance.expenditure%ROWTYPE;
  v_reserved bigint;
  v_allocated bigint;
BEGIN
  IF p_expenditure_ref IS NULL OR length(trim(p_expenditure_ref))=0
     OR p_allocation_ref IS NULL OR length(trim(p_allocation_ref))=0
     OR p_source_transaction_ref IS NULL OR length(trim(p_source_transaction_ref))=0
     OR p_amount_minor_units IS NULL OR p_amount_minor_units<=0
     OR p_recognised_tick IS NULL OR p_recognised_tick<0
     OR p_authority_decision_ref IS NULL OR length(trim(p_authority_decision_ref))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 expenditure request';
  END IF;

  SELECT * INTO v_allocation FROM sw_finance.allocation
  WHERE allocation_ref=p_allocation_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown expenditure allocation'; END IF;

  SELECT * INTO v_prior FROM sw_finance.expenditure
  WHERE expenditure_ref=p_expenditure_ref OR idempotency_key=p_idempotency_key
     OR (allocation_ref=p_allocation_ref AND source_transaction_ref=p_source_transaction_ref);
  IF FOUND THEN
    IF v_prior.expenditure_ref=p_expenditure_ref
       AND v_prior.allocation_ref=p_allocation_ref
       AND v_prior.source_transaction_ref=p_source_transaction_ref
       AND v_prior.amount_minor_units=p_amount_minor_units
       AND v_prior.recognised_tick=p_recognised_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_expenditure_ref;
    END IF;
    RAISE EXCEPTION 'expenditure idempotency reference conflicts with prior source record';
  END IF;

  SELECT * INTO v_appropriation FROM sw_finance.appropriation
  WHERE appropriation_ref=v_allocation.appropriation_ref;
  SELECT * INTO v_budget FROM sw_finance.budget_version
  WHERE budget_version_ref=v_appropriation.budget_version_ref;

  IF p_recognised_tick<v_allocation.effective_from_tick
     OR (v_allocation.effective_to_tick IS NOT NULL AND p_recognised_tick>=v_allocation.effective_to_tick)
     OR p_recognised_tick<v_appropriation.effective_from_tick
     OR (v_appropriation.effective_to_tick IS NOT NULL AND p_recognised_tick>=v_appropriation.effective_to_tick)
     OR p_recognised_tick<v_budget.effective_from_tick
     OR (v_budget.effective_to_tick IS NOT NULL AND p_recognised_tick>=v_budget.effective_to_tick) THEN
    RAISE EXCEPTION 'expenditure is outside the effective budget, appropriation or allocation period';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'RECORD_BUDGET_EXPENDITURE',
    'BUDGET_ALLOCATION',p_allocation_ref,p_recognised_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this budget expenditure';
  END IF;

  SELECT coalesce(sum(a.allocated_minor_units),0) INTO v_allocated
  FROM sw_finance.allocation a
  WHERE a.appropriation_ref=v_appropriation.appropriation_ref
    AND a.effective_from_tick<=p_recognised_tick
    AND (a.effective_to_tick IS NULL OR p_recognised_tick<a.effective_to_tick);
  IF v_allocated>v_appropriation.ceiling_minor_units THEN
    RAISE EXCEPTION 'budget allocations exceed the approved appropriation ceiling';
  END IF;

  SELECT
    coalesce((SELECT sum(greatest(c.amount_minor_units - (SELECT coalesce(sum(ce.released_amount_minor_units),0)
      FROM sw_finance.commitment_event ce
      WHERE ce.commitment_ref=c.commitment_ref
        AND ce.effective_tick<=p_recognised_tick),0))
      FROM sw_finance.commitment c
      WHERE c.allocation_ref=p_allocation_ref
        AND c.effective_tick<=p_recognised_tick),0)
    + coalesce((SELECT sum(greatest(e.amount_minor_units - (
        SELECT coalesce(sum(er.reversed_amount_minor_units),0)
        FROM sw_finance.expenditure_reversal_event er
        WHERE er.expenditure_ref=e.expenditure_ref
          AND er.effective_tick<=p_recognised_tick
      ),0))
      FROM sw_finance.expenditure e
      WHERE e.allocation_ref=p_allocation_ref
        AND e.recognised_tick<=p_recognised_tick),0)
  INTO v_reserved;

  IF v_reserved+p_amount_minor_units>v_allocation.allocated_minor_units THEN
    RAISE EXCEPTION 'budget expenditure exceeds available allocation capacity';
  END IF;

  INSERT INTO sw_finance.expenditure(
    expenditure_ref,allocation_ref,source_transaction_ref,amount_minor_units,
    recognised_tick,authority_decision_ref,actor_ref,idempotency_key,source_ref
  ) VALUES (
    p_expenditure_ref,p_allocation_ref,p_source_transaction_ref,p_amount_minor_units,
    p_recognised_tick,p_authority_decision_ref,p_actor_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_expenditure_ref;
END
$bp34$;

CREATE FUNCTION sw_finance.record_expenditure_reversal(
  p_reversal_event_ref text,
  p_expenditure_ref text,
  p_reversed_amount_minor_units bigint,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_watermark text,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $bp34$
DECLARE
  v_expenditure sw_finance.expenditure%ROWTYPE;
  v_prior sw_finance.expenditure_reversal_event%ROWTYPE;
  v_reversed_total bigint;
BEGIN
  IF p_reversal_event_ref IS NULL OR length(trim(p_reversal_event_ref))=0
     OR p_expenditure_ref IS NULL OR length(trim(p_expenditure_ref))=0
     OR p_reversed_amount_minor_units IS NULL OR p_reversed_amount_minor_units<=0
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR length(trim(p_authority_decision_ref))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_reason IS NULL OR length(trim(p_reason))=0
     OR p_source_watermark IS NULL OR length(trim(p_source_watermark))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 expenditure reversal request';
  END IF;

  SELECT * INTO v_expenditure
  FROM sw_finance.expenditure
  WHERE expenditure_ref=p_expenditure_ref;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown original expenditure'; END IF;

  PERFORM 1 FROM sw_finance.allocation
  WHERE allocation_ref=v_expenditure.allocation_ref
  FOR UPDATE;

  SELECT * INTO v_prior FROM sw_finance.expenditure_reversal_event
  WHERE reversal_event_ref=p_reversal_event_ref
     OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.reversal_event_ref=p_reversal_event_ref
       AND v_prior.expenditure_ref=p_expenditure_ref
       AND v_prior.reversed_amount_minor_units=p_reversed_amount_minor_units
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.reason=p_reason
       AND v_prior.source_watermark=p_source_watermark
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_reversal_event_ref;
    END IF;
    RAISE EXCEPTION 'expenditure reversal idempotency reference conflicts with prior event';
  END IF;

  IF p_effective_tick<v_expenditure.recognised_tick THEN
    RAISE EXCEPTION 'expenditure reversal cannot precede original recognition';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'REVERSE_BUDGET_EXPENDITURE',
    'BUDGET_ALLOCATION',v_expenditure.allocation_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this expenditure reversal';
  END IF;

  SELECT coalesce(sum(reversed_amount_minor_units),0)
    INTO v_reversed_total
  FROM sw_finance.expenditure_reversal_event
  WHERE expenditure_ref=p_expenditure_ref;

  IF v_reversed_total+p_reversed_amount_minor_units>v_expenditure.amount_minor_units THEN
    RAISE EXCEPTION 'cumulative expenditure reversals exceed the original expenditure';
  END IF;

  INSERT INTO sw_finance.expenditure_reversal_event(
    reversal_event_ref,expenditure_ref,reversed_amount_minor_units,effective_tick,
    authority_decision_ref,actor_ref,reason,source_watermark,idempotency_key,source_ref
  ) VALUES (
    p_reversal_event_ref,p_expenditure_ref,p_reversed_amount_minor_units,p_effective_tick,
    p_authority_decision_ref,p_actor_ref,p_reason,p_source_watermark,p_idempotency_key,p_source_ref
  );
  RETURN p_reversal_event_ref;
END
$bp34$;

CREATE FUNCTION sw_finance.record_finance_source_status(
  p_status_event_ref text,
  p_source_domain_ref text,
  p_source_status text,
  p_effective_tick bigint,
  p_source_watermark text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $bp34$
DECLARE
  v_prior sw_finance.source_status_event%ROWTYPE;
  v_latest_tick bigint;
BEGIN
  IF p_status_event_ref IS NULL OR length(trim(p_status_event_ref))=0
     OR p_source_domain_ref IS NULL OR length(trim(p_source_domain_ref))=0
     OR p_source_status IS NULL OR p_source_status NOT IN ('available','degraded','unavailable')
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_source_watermark IS NULL OR length(trim(p_source_watermark))=0
     OR p_actor_ref IS NULL OR length(trim(p_actor_ref))=0
     OR p_idempotency_key IS NULL OR length(trim(p_idempotency_key))=0
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 THEN
    RAISE EXCEPTION 'invalid BP34 finance source status request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_source_domain_ref,0));

  SELECT * INTO v_prior FROM sw_finance.source_status_event
  WHERE status_event_ref=p_status_event_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.status_event_ref=p_status_event_ref
       AND v_prior.source_domain_ref=p_source_domain_ref
       AND v_prior.source_status=p_source_status
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.source_watermark=p_source_watermark
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_status_event_ref;
    END IF;
    RAISE EXCEPTION 'finance source status idempotency reference conflicts with prior event';
  END IF;

  SELECT max(effective_tick) INTO v_latest_tick
  FROM sw_finance.source_status_event
  WHERE source_domain_ref=p_source_domain_ref;
  IF v_latest_tick IS NOT NULL AND p_effective_tick<=v_latest_tick THEN
    RAISE EXCEPTION 'finance source status events must advance effective time';
  END IF;

  INSERT INTO sw_finance.source_status_event(
    status_event_ref,source_domain_ref,source_status,effective_tick,
    source_watermark,actor_ref,idempotency_key,source_ref
  ) VALUES (
    p_status_event_ref,p_source_domain_ref,p_source_status,p_effective_tick,
    p_source_watermark,p_actor_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_status_event_ref;
END
$bp34$;

REVOKE ALL ON sw_finance.budget_version,sw_finance.appropriation,
  sw_finance.allocation,sw_finance.source_supersession_event,sw_finance.commitment,sw_finance.commitment_replacement_event,sw_finance.commitment_event,sw_finance.expenditure,sw_finance.expenditure_reversal_event,
  sw_finance.police_post_funding,sw_finance.funding_exception,sw_finance.source_status_event FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_finance.reject_financial_source_mutation(),
  sw_finance.assess_police_post_funding(text,bigint),
  sw_finance.create_commitment(text,text,text,text,bigint,bigint,text,text,text),
  sw_finance.release_commitment(text,text,bigint,text,text,text,text),
  sw_finance.record_funding_exception(text,text,bigint,bigint,text,text,text,text,text),
  sw_finance.record_finance_source_status(text,text,text,bigint,text,text,text,text),
  sw_finance.record_expenditure(text,text,text,bigint,bigint,text,text,text,text),
  sw_finance.record_expenditure_reversal(text,text,bigint,bigint,text,text,text,text,text,text),
  sw_finance.resolve_source_supersession(text,text,bigint),
  sw_finance.resolve_commitment_replacement(text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.assess_police_post_funding(text,bigint)
  TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_finance.create_commitment(text,text,text,text,bigint,bigint,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.release_commitment(text,text,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_funding_exception(text,text,bigint,bigint,text,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_finance_source_status(text,text,text,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_expenditure(text,text,text,bigint,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_expenditure_reversal(text,text,bigint,bigint,text,text,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.resolve_source_supersession(text,text,bigint)
  TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_finance.resolve_commitment_replacement(text,bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;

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
  release_tick bigint,
  authority_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(release_tick IS NULL OR release_tick>=effective_tick),
  CHECK(length(trim(obligation_kind))>0 AND length(trim(obligation_ref))>0
    AND length(trim(authority_decision_ref))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_finance.expenditure (
  expenditure_ref text PRIMARY KEY,
  allocation_ref text NOT NULL REFERENCES sw_finance.allocation,
  source_transaction_ref text NOT NULL,
  amount_minor_units bigint NOT NULL CHECK(amount_minor_units>0),
  recognised_tick bigint NOT NULL CHECK(recognised_tick>=0),
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(source_transaction_ref))>0 AND length(trim(source_ref))>0)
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
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(authority_decision_ref))>0 AND length(trim(authority_actor_ref))>0
    AND length(trim(source_watermark))>0 AND length(trim(policy_version))>0
    AND length(trim(reason_code))>0 AND length(trim(source_ref))>0)
);

CREATE INDEX finance_commitment_allocation_effective_idx
  ON sw_finance.commitment(allocation_ref,effective_tick,release_tick);
CREATE INDEX finance_expenditure_allocation_tick_idx
  ON sw_finance.expenditure(allocation_ref,recognised_tick);
CREATE INDEX finance_post_funding_effective_idx
  ON sw_finance.police_post_funding(post_id,effective_from_tick,effective_to_tick);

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
    'budget_version','appropriation','allocation','commitment',
    'expenditure','police_post_funding'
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
  reason_code text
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
           l.allocated_minor_units,
           c.amount_minor_units AS committed_minor_units,
           c.obligation_kind,c.obligation_ref,c.effective_tick AS commitment_tick,
           c.release_tick,
           (SELECT coalesce(sum(x.amount_minor_units),0)
              FROM sw_finance.commitment x
             WHERE x.allocation_ref=f.allocation_ref
               AND x.effective_tick<=p_as_of_tick
               AND (x.release_tick IS NULL OR x.release_tick>p_as_of_tick)
           ) AS active_commitments,
           (SELECT coalesce(sum(e.amount_minor_units),0)
              FROM sw_finance.expenditure e
             WHERE e.allocation_ref=f.allocation_ref
               AND e.recognised_tick<=p_as_of_tick
           ) AS recognised_expenditure,
           b.effective_from_tick AS budget_from,b.effective_to_tick AS budget_to,
           l.effective_from_tick AS allocation_from,l.effective_to_tick AS allocation_to
      FROM sw_finance.police_post_funding f
      JOIN sw_police.authorised_post p ON p.post_id=f.post_id
      JOIN sw_finance.budget_version b USING(budget_version_ref)
      JOIN sw_finance.appropriation a USING(appropriation_ref)
      JOIN sw_finance.allocation l USING(allocation_ref)
      JOIN sw_finance.commitment c USING(commitment_ref)
     WHERE f.post_id=p_post_id
       AND f.effective_from_tick<=p_as_of_tick
       AND (f.effective_to_tick IS NULL OR p_as_of_tick<f.effective_to_tick)
     ORDER BY f.effective_from_tick DESC,f.funding_decision_ref DESC
     LIMIT 1
  )
  SELECT s.post_id,p_as_of_tick,
    CASE
      WHEN s.post_id IS NULL THEN 'funding_pending'
      WHEN s.post_status IN ('frozen','abolished') THEN 'funding_suspended'
      WHEN NOT sw_governance.decision_authorises(
        s.authority_decision_ref,s.authority_actor_ref,
        'APPROVE_POLICE_POST_FUNDING','POLICE_POST',s.post_id,p_as_of_tick
      ) THEN 'funding_pending'
      WHEN s.post_status NOT IN ('vacant','filled') THEN 'funding_pending'
      WHEN p_as_of_tick<s.budget_from OR (s.budget_to IS NOT NULL AND p_as_of_tick>=s.budget_to)
        OR p_as_of_tick<s.appropriation_from
        OR (s.appropriation_to IS NOT NULL AND p_as_of_tick>=s.appropriation_to)
        OR p_as_of_tick<s.allocation_from
        OR (s.allocation_to IS NOT NULL AND p_as_of_tick>=s.allocation_to)
        OR s.commitment_tick>p_as_of_tick
        OR (s.release_tick IS NOT NULL AND p_as_of_tick>=s.release_tick)
        THEN 'unfunded'
      WHEN s.obligation_kind<>'police_post' OR s.obligation_ref<>s.post_id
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
    s.allocation_ref,s.commitment_ref,s.authority_decision_ref,
    s.effective_from_tick,s.effective_to_tick,s.source_watermark,
    s.policy_version,s.reason_code
  FROM (SELECT 1) request
  LEFT JOIN selected s ON true
$bp34$;

REVOKE ALL ON sw_finance.budget_version,sw_finance.appropriation,
  sw_finance.allocation,sw_finance.commitment,sw_finance.expenditure,
  sw_finance.police_post_funding FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_finance.reject_financial_source_mutation(),
  sw_finance.assess_police_post_funding(text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.assess_police_post_funding(text,bigint)
  TO sw_game_command,sw_game_readonly;

COMMIT;

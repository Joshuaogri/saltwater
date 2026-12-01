-- BP34 controlled budget-version, appropriation and allocation approval writers.
-- Additive proposal; disposable acceptance first, no production deployment implied.
BEGIN;

ALTER TABLE sw_finance.budget_version
  ADD COLUMN IF NOT EXISTS approval_actor_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
ALTER TABLE sw_finance.appropriation
  ADD COLUMN IF NOT EXISTS approval_actor_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
ALTER TABLE sw_finance.allocation
  ADD COLUMN IF NOT EXISTS approval_actor_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;

CREATE UNIQUE INDEX IF NOT EXISTS budget_version_idempotency_uq
  ON sw_finance.budget_version(idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS appropriation_idempotency_uq
  ON sw_finance.appropriation(idempotency_key) WHERE idempotency_key IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS allocation_idempotency_uq
  ON sw_finance.allocation(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE FUNCTION sw_finance.approve_budget_version(
  p_ref text,p_owner_ref text,p_version_no integer,p_currency_ref text,
  p_from_tick bigint,p_to_tick bigint,p_decision_ref text,p_actor_ref text,
  p_idempotency_key text,p_source_ref text
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $fn$
DECLARE v sw_finance.budget_version%ROWTYPE;
BEGIN
  IF p_ref IS NULL OR btrim(p_ref)='' OR p_owner_ref IS NULL OR btrim(p_owner_ref)=''
     OR p_version_no IS NULL OR p_version_no<=0 OR p_currency_ref IS NULL OR btrim(p_currency_ref)=''
     OR p_from_tick IS NULL OR p_from_tick<0 OR (p_to_tick IS NOT NULL AND p_to_tick<=p_from_tick)
     OR p_decision_ref IS NULL OR btrim(p_decision_ref)='' OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid approved budget-version request';
  END IF;
  SELECT * INTO v FROM sw_finance.budget_version
   WHERE budget_version_ref=p_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v.budget_version_ref=p_ref AND v.owner_institution_ref=p_owner_ref
       AND v.version_no=p_version_no AND v.currency_ref=p_currency_ref
       AND v.effective_from_tick=p_from_tick AND v.effective_to_tick IS NOT DISTINCT FROM p_to_tick
       AND v.approval_decision_ref=p_decision_ref AND v.approval_actor_ref=p_actor_ref
       AND v.idempotency_key=p_idempotency_key AND v.source_ref=p_source_ref THEN RETURN p_ref; END IF;
    RAISE EXCEPTION 'budget-version idempotency reference conflicts with prior record';
  END IF;
  IF NOT sw_governance.decision_authorises(p_decision_ref,p_actor_ref,
      'APPROVE_BUDGET_VERSION','BUDGET_VERSION',p_ref,p_from_tick) THEN
    RAISE EXCEPTION 'BP30 authority does not permit budget-version approval';
  END IF;
  INSERT INTO sw_finance.budget_version(
    budget_version_ref,owner_institution_ref,version_no,currency_ref,effective_from_tick,
    effective_to_tick,approval_decision_ref,source_ref,approval_actor_ref,idempotency_key
  ) VALUES (p_ref,p_owner_ref,p_version_no,p_currency_ref,p_from_tick,p_to_tick,
            p_decision_ref,p_source_ref,p_actor_ref,p_idempotency_key);
  RETURN p_ref;
END $fn$;

CREATE FUNCTION sw_finance.approve_appropriation(
  p_ref text,p_budget_ref text,p_purpose_ref text,p_ceiling bigint,
  p_from_tick bigint,p_to_tick bigint,p_decision_ref text,p_actor_ref text,
  p_idempotency_key text,p_source_ref text
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $fn$
DECLARE v sw_finance.appropriation%ROWTYPE; b sw_finance.budget_version%ROWTYPE;
BEGIN
  IF p_ref IS NULL OR btrim(p_ref)='' OR p_budget_ref IS NULL OR btrim(p_budget_ref)=''
     OR p_purpose_ref IS NULL OR btrim(p_purpose_ref)='' OR p_ceiling IS NULL OR p_ceiling<=0
     OR p_from_tick IS NULL OR p_from_tick<0 OR (p_to_tick IS NOT NULL AND p_to_tick<=p_from_tick)
     OR p_decision_ref IS NULL OR btrim(p_decision_ref)='' OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid approved appropriation request';
  END IF;
  SELECT * INTO v FROM sw_finance.appropriation
   WHERE appropriation_ref=p_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v.appropriation_ref=p_ref AND v.budget_version_ref=p_budget_ref AND v.purpose_ref=p_purpose_ref
       AND v.ceiling_minor_units=p_ceiling AND v.effective_from_tick=p_from_tick
       AND v.effective_to_tick IS NOT DISTINCT FROM p_to_tick
       AND v.authority_decision_ref=p_decision_ref AND v.approval_actor_ref=p_actor_ref
       AND v.idempotency_key=p_idempotency_key AND v.source_ref=p_source_ref THEN RETURN p_ref; END IF;
    RAISE EXCEPTION 'appropriation idempotency reference conflicts with prior record';
  END IF;
  SELECT * INTO b FROM sw_finance.budget_version WHERE budget_version_ref=p_budget_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown budget version'; END IF;
  IF p_from_tick<b.effective_from_tick OR
     (b.effective_to_tick IS NOT NULL AND (p_to_tick IS NULL OR p_to_tick>b.effective_to_tick)) THEN
    RAISE EXCEPTION 'appropriation period must be contained within its budget version';
  END IF;
  IF NOT sw_governance.decision_authorises(p_decision_ref,p_actor_ref,
      'APPROVE_BUDGET_APPROPRIATION','BUDGET_APPROPRIATION',p_ref,p_from_tick) THEN
    RAISE EXCEPTION 'BP30 authority does not permit appropriation approval';
  END IF;
  INSERT INTO sw_finance.appropriation(
    appropriation_ref,budget_version_ref,purpose_ref,ceiling_minor_units,effective_from_tick,
    effective_to_tick,authority_decision_ref,source_ref,approval_actor_ref,idempotency_key
  ) VALUES (p_ref,p_budget_ref,p_purpose_ref,p_ceiling,p_from_tick,p_to_tick,
            p_decision_ref,p_source_ref,p_actor_ref,p_idempotency_key);
  RETURN p_ref;
END $fn$;

CREATE FUNCTION sw_finance.approve_allocation(
  p_ref text,p_appropriation_ref text,p_cost_centre_ref text,p_amount bigint,
  p_from_tick bigint,p_to_tick bigint,p_decision_ref text,p_actor_ref text,
  p_idempotency_key text,p_source_ref text
) RETURNS text LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $fn$
DECLARE v sw_finance.allocation%ROWTYPE; a sw_finance.appropriation%ROWTYPE; b sw_finance.budget_version%ROWTYPE;
    v_total bigint;
BEGIN
  IF p_ref IS NULL OR btrim(p_ref)='' OR p_appropriation_ref IS NULL OR btrim(p_appropriation_ref)=''
     OR p_cost_centre_ref IS NULL OR btrim(p_cost_centre_ref)='' OR p_amount IS NULL OR p_amount<=0
     OR p_from_tick IS NULL OR p_from_tick<0 OR (p_to_tick IS NOT NULL AND p_to_tick<=p_from_tick)
     OR p_decision_ref IS NULL OR btrim(p_decision_ref)='' OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid approved allocation request';
  END IF;
  SELECT * INTO v FROM sw_finance.allocation
   WHERE allocation_ref=p_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v.allocation_ref=p_ref AND v.appropriation_ref=p_appropriation_ref
       AND v.cost_centre_ref=p_cost_centre_ref AND v.allocated_minor_units=p_amount
       AND v.effective_from_tick=p_from_tick AND v.effective_to_tick IS NOT DISTINCT FROM p_to_tick
       AND v.authority_decision_ref=p_decision_ref AND v.approval_actor_ref=p_actor_ref
       AND v.idempotency_key=p_idempotency_key AND v.source_ref=p_source_ref THEN RETURN p_ref; END IF;
    RAISE EXCEPTION 'allocation idempotency reference conflicts with prior record';
  END IF;
  SELECT * INTO a FROM sw_finance.appropriation WHERE appropriation_ref=p_appropriation_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown appropriation'; END IF;
  SELECT * INTO b FROM sw_finance.budget_version WHERE budget_version_ref=a.budget_version_ref;
  IF p_from_tick<a.effective_from_tick OR
     (a.effective_to_tick IS NOT NULL AND (p_to_tick IS NULL OR p_to_tick>a.effective_to_tick))
     OR p_from_tick<b.effective_from_tick
     OR (b.effective_to_tick IS NOT NULL AND (p_to_tick IS NULL OR p_to_tick>b.effective_to_tick)) THEN
    RAISE EXCEPTION 'allocation period must be contained within its appropriation and budget version';
  END IF;
  IF NOT sw_governance.decision_authorises(p_decision_ref,p_actor_ref,
      'APPROVE_BUDGET_ALLOCATION','BUDGET_ALLOCATION',p_ref,p_from_tick) THEN
    RAISE EXCEPTION 'BP30 authority does not permit allocation approval';
  END IF;
  -- Check every point where an existing allocation can increase the concurrent
  -- reserved total during the proposed interval, not only its opening tick.
  SELECT coalesce(max(active_total),0) INTO v_total
    FROM (
      SELECT t.tick,
        (SELECT coalesce(sum(x.allocated_minor_units),0)
           FROM sw_finance.allocation x
          WHERE x.appropriation_ref=p_appropriation_ref
            AND x.effective_from_tick<=t.tick
            AND (x.effective_to_tick IS NULL OR t.tick<x.effective_to_tick)
        ) AS active_total
      FROM (
        SELECT p_from_tick AS tick
        UNION
        SELECT x.effective_from_tick
          FROM sw_finance.allocation x
         WHERE x.appropriation_ref=p_appropriation_ref
           AND x.effective_from_tick>p_from_tick
           AND (p_to_tick IS NULL OR x.effective_from_tick<p_to_tick)
      ) t
    ) totals;
  IF v_total+p_amount>a.ceiling_minor_units THEN
    RAISE EXCEPTION 'approved allocations exceed appropriation ceiling';
  END IF;
  INSERT INTO sw_finance.allocation(
    allocation_ref,appropriation_ref,cost_centre_ref,allocated_minor_units,effective_from_tick,
    effective_to_tick,authority_decision_ref,source_ref,approval_actor_ref,idempotency_key
  ) VALUES (p_ref,p_appropriation_ref,p_cost_centre_ref,p_amount,p_from_tick,p_to_tick,
            p_decision_ref,p_source_ref,p_actor_ref,p_idempotency_key);
  RETURN p_ref;
END $fn$;

REVOKE ALL ON FUNCTION sw_finance.approve_budget_version(text,text,integer,text,bigint,bigint,text,text,text,text),
  sw_finance.approve_appropriation(text,text,text,bigint,bigint,bigint,text,text,text,text),
  sw_finance.approve_allocation(text,text,text,bigint,bigint,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.approve_budget_version(text,text,integer,text,bigint,bigint,text,text,text,text),
  sw_finance.approve_appropriation(text,text,text,bigint,bigint,bigint,text,text,text,text),
  sw_finance.approve_allocation(text,text,text,bigint,bigint,bigint,text,text,text,text)
  TO sw_game_command;

COMMIT;

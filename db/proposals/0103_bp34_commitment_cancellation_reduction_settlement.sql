-- BP34 commitment cancellation, reduction and settlement lifecycle.
-- Additive proposal; all changes verified in disposable PostgreSQL before deployment.
BEGIN;

CREATE FUNCTION sw_finance.commitment_outstanding_amount(
  p_commitment_ref text,p_as_of_tick bigint
) RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $fn$
  SELECT greatest(c.amount_minor_units-coalesce((
    SELECT sum(e.released_amount_minor_units)
      FROM sw_finance.commitment_event e
     WHERE e.commitment_ref=c.commitment_ref
       AND e.effective_tick<=p_as_of_tick
  ),0),0)
    FROM sw_finance.commitment c
   WHERE c.commitment_ref=p_commitment_ref
$fn$;

CREATE FUNCTION sw_finance.record_commitment_lifecycle_event(
  p_event_ref text,
  p_commitment_ref text,
  p_event_kind text,
  p_release_amount_minor_units bigint,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_idempotency_key text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $fn$
DECLARE
  v_commitment sw_finance.commitment%ROWTYPE;
  v_prior sw_finance.commitment_event%ROWTYPE;
  v_remaining bigint;
  v_action text;
BEGIN
  IF p_event_ref IS NULL OR btrim(p_event_ref)=''
     OR p_commitment_ref IS NULL OR btrim(p_commitment_ref)=''
     OR p_event_kind IS NULL OR p_event_kind NOT IN ('CANCELLED','REDUCED','SETTLED')
     OR p_release_amount_minor_units IS NULL OR p_release_amount_minor_units<=0
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR btrim(p_authority_decision_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid BP34 commitment lifecycle event';
  END IF;

  SELECT * INTO v_commitment
    FROM sw_finance.commitment
   WHERE commitment_ref=p_commitment_ref
   FOR UPDATE;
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
       AND v_prior.event_kind=p_event_kind
       AND v_prior.released_amount_minor_units=p_release_amount_minor_units
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_event_ref;
    END IF;
    RAISE EXCEPTION 'commitment lifecycle idempotency reference conflicts with prior event';
  END IF;

  IF p_effective_tick<v_commitment.effective_tick THEN
    RAISE EXCEPTION 'commitment lifecycle event precedes the originating commitment';
  END IF;

  v_remaining := sw_finance.commitment_outstanding_amount(p_commitment_ref,p_effective_tick);
  IF p_release_amount_minor_units>v_remaining THEN
    RAISE EXCEPTION 'commitment lifecycle amount exceeds outstanding obligation';
  END IF;
  IF p_event_kind='CANCELLED' AND p_release_amount_minor_units<>v_remaining THEN
    RAISE EXCEPTION 'cancellation must release the complete outstanding obligation';
  END IF;
  IF p_event_kind='REDUCED' AND p_release_amount_minor_units>=v_remaining THEN
    RAISE EXCEPTION 'reduction must leave a positive outstanding obligation';
  END IF;

  v_action := CASE p_event_kind
    WHEN 'CANCELLED' THEN 'CANCEL_BUDGET_COMMITMENT'
    WHEN 'REDUCED' THEN 'REDUCE_BUDGET_COMMITMENT'
    WHEN 'SETTLED' THEN 'SETTLE_BUDGET_COMMITMENT'
  END;
  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,v_action,
    'BUDGET_COMMITMENT',p_commitment_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this commitment lifecycle event';
  END IF;

  -- Future-dated events may already exist. Ensure this insertion cannot make
  -- the cumulative release exceed the original commitment at any later tick.
  IF EXISTS (
    SELECT 1
      FROM (
        SELECT p_effective_tick AS tick
        UNION
        SELECT effective_tick
          FROM sw_finance.commitment_event
         WHERE commitment_ref=p_commitment_ref
           AND effective_tick>p_effective_tick
      ) ticks
     WHERE p_release_amount_minor_units + (
       SELECT coalesce(sum(e.released_amount_minor_units),0)
         FROM sw_finance.commitment_event e
        WHERE e.commitment_ref=p_commitment_ref
          AND e.effective_tick<=ticks.tick
     ) > v_commitment.amount_minor_units
  ) THEN
    RAISE EXCEPTION 'commitment lifecycle events would release more than the original obligation';
  END IF;

  INSERT INTO sw_finance.commitment_event(
    commitment_event_ref,commitment_ref,event_kind,released_amount_minor_units,
    effective_tick,authority_decision_ref,actor_ref,idempotency_key,source_ref
  ) VALUES (
    p_event_ref,p_commitment_ref,p_event_kind,p_release_amount_minor_units,
    p_effective_tick,p_authority_decision_ref,p_actor_ref,p_idempotency_key,p_source_ref
  );
  RETURN p_event_ref;
END
$fn$;

CREATE FUNCTION sw_finance.record_commitment_replacement(
  p_event_ref text,
  p_original_commitment_ref text,
  p_replacement_commitment_ref text,
  p_effective_tick bigint,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_watermark text,
  p_idempotency_key text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $replacement$
DECLARE
  v_original sw_finance.commitment%ROWTYPE;
  v_replacement sw_finance.commitment%ROWTYPE;
  v_prior sw_finance.commitment_replacement_event%ROWTYPE;
BEGIN
  IF p_event_ref IS NULL OR btrim(p_event_ref)=''
     OR p_original_commitment_ref IS NULL OR btrim(p_original_commitment_ref)=''
     OR p_replacement_commitment_ref IS NULL OR btrim(p_replacement_commitment_ref)=''
     OR p_original_commitment_ref=p_replacement_commitment_ref
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_authority_decision_ref IS NULL OR btrim(p_authority_decision_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_reason IS NULL OR btrim(p_reason)=''
     OR p_source_watermark IS NULL OR btrim(p_source_watermark)=''
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid BP34 commitment replacement request';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('bp34-commitment-replacement'));

  SELECT * INTO v_prior FROM sw_finance.commitment_replacement_event
   WHERE replacement_event_ref=p_event_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.replacement_event_ref=p_event_ref
       AND v_prior.original_commitment_ref=p_original_commitment_ref
       AND v_prior.replacement_commitment_ref=p_replacement_commitment_ref
       AND v_prior.effective_tick=p_effective_tick
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref AND v_prior.reason=p_reason
       AND v_prior.source_watermark=p_source_watermark
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN RETURN p_event_ref; END IF;
    RAISE EXCEPTION 'BP34 commitment replacement idempotency conflict';
  END IF;

  SELECT * INTO v_original FROM sw_finance.commitment
   WHERE commitment_ref=p_original_commitment_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown original budget commitment'; END IF;
  SELECT * INTO v_replacement FROM sw_finance.commitment
   WHERE commitment_ref=p_replacement_commitment_ref FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown replacement budget commitment'; END IF;

  IF v_original.obligation_kind<>v_replacement.obligation_kind
     OR v_original.obligation_ref<>v_replacement.obligation_ref
     OR p_effective_tick<v_original.effective_tick
     OR v_replacement.effective_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'replacement commitment must preserve the originating obligation and effective boundary';
  END IF;

  IF sw_finance.commitment_outstanding_amount(p_original_commitment_ref,p_effective_tick)<>0 THEN
    RAISE EXCEPTION 'original commitment must be fully cancelled, reduced or settled before replacement';
  END IF;

  IF EXISTS (
    WITH RECURSIVE descendants(commitment_ref) AS (
      SELECT p_replacement_commitment_ref
      UNION
      SELECT e.replacement_commitment_ref
      FROM descendants d
      JOIN sw_finance.commitment_replacement_event e
        ON e.original_commitment_ref=d.commitment_ref
    )
    SELECT 1 FROM descendants WHERE commitment_ref=p_original_commitment_ref
  ) THEN RAISE EXCEPTION 'BP34 commitment replacement would create a lineage cycle'; END IF;

  IF EXISTS (SELECT 1 FROM sw_finance.commitment_replacement_event
      WHERE original_commitment_ref=p_original_commitment_ref) THEN
    RAISE EXCEPTION 'original commitment already has a replacement';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'RESTATEMENT_BUDGET_COMMITMENT',
    'BUDGET_COMMITMENT',p_original_commitment_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this commitment replacement';
  END IF;

  INSERT INTO sw_finance.commitment_replacement_event(
    replacement_event_ref,original_commitment_ref,replacement_commitment_ref,
    effective_tick,authority_decision_ref,actor_ref,reason,source_watermark,
    idempotency_key,source_ref
  ) VALUES (
    p_event_ref,p_original_commitment_ref,p_replacement_commitment_ref,
    p_effective_tick,p_authority_decision_ref,p_actor_ref,p_reason,p_source_watermark,
    p_idempotency_key,p_source_ref
  );
  RETURN p_event_ref;
END
$replacement$;

REVOKE ALL ON FUNCTION sw_finance.commitment_outstanding_amount(text,bigint),
  sw_finance.record_commitment_lifecycle_event(text,text,text,bigint,bigint,text,text,text,text),
  sw_finance.record_commitment_replacement(text,text,text,bigint,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.commitment_outstanding_amount(text,bigint)
  TO sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_finance.record_commitment_lifecycle_event(text,text,text,bigint,bigint,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.record_commitment_replacement(text,text,text,bigint,text,text,text,text,text,text)
  TO sw_game_command;

COMMIT;

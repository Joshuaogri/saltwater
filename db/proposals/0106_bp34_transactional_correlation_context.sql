-- BP34 transaction-scoped correlation context.
-- Source events and their correlation links are committed or rolled back together.
BEGIN;

CREATE TABLE sw_finance.financial_correlation_context (
  transaction_id bigint PRIMARY KEY,
  correlation_id text NOT NULL,
  authority_decision_ref text NOT NULL,
  actor_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(btrim(correlation_id))>=8
    AND length(btrim(authority_decision_ref))>0
    AND length(btrim(actor_ref))>0
    AND length(btrim(idempotency_key))>=8
    AND length(btrim(source_ref))>0)
);

CREATE TRIGGER financial_correlation_context_immutable
  BEFORE UPDATE OR DELETE ON sw_finance.financial_correlation_context
  FOR EACH ROW EXECUTE FUNCTION sw_finance.reject_financial_source_mutation();
CREATE TRIGGER financial_correlation_context_no_truncate
  BEFORE TRUNCATE ON sw_finance.financial_correlation_context
  FOR EACH STATEMENT EXECUTE FUNCTION sw_finance.reject_financial_source_mutation();

CREATE FUNCTION sw_finance.begin_financial_correlation_context(
  p_correlation_id text,
  p_authority_decision_ref text,
  p_actor_ref text,
  p_effective_tick bigint,
  p_idempotency_key text,
  p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance,sw_governance
AS $context$
DECLARE
  v_prior sw_finance.financial_correlation_context%ROWTYPE;
  v_tx bigint;
BEGIN
  IF p_correlation_id IS NULL OR length(btrim(p_correlation_id))<8
     OR p_authority_decision_ref IS NULL OR btrim(p_authority_decision_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key))<8
     OR p_source_ref IS NULL OR btrim(p_source_ref)='' THEN
    RAISE EXCEPTION 'invalid BP34 transaction correlation context';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_authority_decision_ref,p_actor_ref,'CORRELATE_FINANCIAL_RECORDS',
    'FINANCIAL_CORRELATION',p_correlation_id,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this transaction correlation context';
  END IF;

  v_tx:=txid_current();
  PERFORM pg_advisory_xact_lock(hashtextextended(v_tx::text,3406));
  SELECT * INTO v_prior FROM sw_finance.financial_correlation_context
   WHERE transaction_id=v_tx OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.transaction_id=v_tx
       AND v_prior.correlation_id=p_correlation_id
       AND v_prior.authority_decision_ref=p_authority_decision_ref
       AND v_prior.actor_ref=p_actor_ref
       AND v_prior.idempotency_key=p_idempotency_key
       AND v_prior.source_ref=p_source_ref THEN
      RETURN p_correlation_id;
    END IF;
    RAISE EXCEPTION 'BP34 transaction already has a different correlation context or idempotency key';
  END IF;

  INSERT INTO sw_finance.financial_correlation_context(
    transaction_id,correlation_id,authority_decision_ref,actor_ref,
    idempotency_key,source_ref
  ) VALUES (
    v_tx,p_correlation_id,p_authority_decision_ref,p_actor_ref,
    p_idempotency_key,p_source_ref
  );
  RETURN p_correlation_id;
END
$context$;

CREATE FUNCTION sw_finance.attach_financial_correlation_context()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_finance
AS $attach$
DECLARE
  v_context sw_finance.financial_correlation_context%ROWTYPE;
  v_row jsonb:=to_jsonb(NEW);
  v_event_type text;
  v_event_ref text;
  v_effective_tick bigint;
  v_tx bigint:=txid_current();
BEGIN
  SELECT * INTO v_context FROM sw_finance.financial_correlation_context
   WHERE transaction_id=v_tx;
  IF NOT FOUND THEN RETURN NEW; END IF;

  CASE TG_TABLE_NAME
    WHEN 'budget_version' THEN
      v_event_type:='BUDGET_VERSION'; v_event_ref:=v_row->>'budget_version_ref';
      v_effective_tick:=(v_row->>'effective_from_tick')::bigint;
    WHEN 'appropriation' THEN
      v_event_type:='APPROPRIATION'; v_event_ref:=v_row->>'appropriation_ref';
      v_effective_tick:=(v_row->>'effective_from_tick')::bigint;
    WHEN 'allocation' THEN
      v_event_type:='ALLOCATION'; v_event_ref:=v_row->>'allocation_ref';
      v_effective_tick:=(v_row->>'effective_from_tick')::bigint;
    WHEN 'commitment' THEN
      v_event_type:='COMMITMENT_CREATED'; v_event_ref:=v_row->>'commitment_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    WHEN 'commitment_event' THEN
      v_event_type:='COMMITMENT_LIFECYCLE'; v_event_ref:=v_row->>'commitment_event_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    WHEN 'commitment_replacement_event' THEN
      v_event_type:='COMMITMENT_REPLACEMENT'; v_event_ref:=v_row->>'replacement_event_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    WHEN 'expenditure' THEN
      v_event_type:='EXPENDITURE_RECOGNISED'; v_event_ref:=v_row->>'expenditure_ref';
      v_effective_tick:=(v_row->>'recognised_tick')::bigint;
    WHEN 'expenditure_reversal_event' THEN
      v_event_type:='EXPENDITURE_REVERSAL'; v_event_ref:=v_row->>'reversal_event_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    WHEN 'police_post_funding' THEN
      v_event_type:='FUNDING_DECISION'; v_event_ref:=v_row->>'funding_decision_ref';
      v_effective_tick:=(v_row->>'effective_from_tick')::bigint;
    WHEN 'funding_exception' THEN
      v_event_type:='FUNDING_EXCEPTION'; v_event_ref:=v_row->>'exception_ref';
      v_effective_tick:=(v_row->>'effective_from_tick')::bigint;
    WHEN 'source_status_event' THEN
      v_event_type:='SOURCE_HEALTH'; v_event_ref:=v_row->>'status_event_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    WHEN 'source_supersession_event' THEN
      v_event_type:='SOURCE_SUPERSESSION'; v_event_ref:=v_row->>'supersession_event_ref';
      v_effective_tick:=(v_row->>'effective_tick')::bigint;
    ELSE
      RAISE EXCEPTION 'unsupported BP34 financial correlation source table: %',TG_TABLE_NAME;
  END CASE;

  PERFORM sw_finance.record_financial_correlation_link(
    'TX-'||v_tx::text||'-'||v_event_type||'-'||v_event_ref,
    v_context.correlation_id,v_event_type,v_event_ref,v_effective_tick,
    v_context.authority_decision_ref,v_context.actor_ref,
    'TX-'||v_tx::text||'-'||v_event_type||'-'||v_event_ref,
    v_context.source_ref
  );
  RETURN NEW;
END
$attach$;

DO $triggers$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'budget_version','appropriation','allocation','commitment',
    'commitment_event','commitment_replacement_event','expenditure',
    'expenditure_reversal_event','police_post_funding','funding_exception',
    'source_status_event','source_supersession_event'
  ] LOOP
    EXECUTE format(
      'CREATE TRIGGER %I AFTER INSERT ON sw_finance.%I FOR EACH ROW EXECUTE FUNCTION sw_finance.attach_financial_correlation_context()',
      'financial_correlation_context_'||v_table,v_table
    );
  END LOOP;
END
$triggers$;

REVOKE ALL ON sw_finance.financial_correlation_context FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_finance.begin_financial_correlation_context(
  text,text,text,bigint,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_finance.attach_financial_correlation_context() FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_finance.begin_financial_correlation_context(
  text,text,text,bigint,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_finance.financial_correlation_context IS
  'Immutable transaction-scoped BP34 correlation context. AFTER INSERT triggers attach every covered source event in the same database transaction; source event and correlation link commit or roll back together.';

COMMIT;

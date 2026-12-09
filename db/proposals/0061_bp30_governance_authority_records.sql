-- BP30 governance authority record interface consumed by BP05.
-- This is a narrow, additive authority-validation contract, not a full BP30 runtime.
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_governance;
GRANT USAGE ON SCHEMA sw_governance TO sw_game_command;

CREATE TABLE sw_governance.authority_grant (
  authority_grant_id text PRIMARY KEY,
  grantor_ref text NOT NULL,
  recipient_ref text NOT NULL,
  authority_code text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  subdelegation_allowed boolean NOT NULL DEFAULT false,
  source_decision_ref text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(length(trim(grantor_ref))>0 AND length(trim(recipient_ref))>0
    AND length(trim(authority_code))>0 AND length(trim(permitted_action))>0
    AND length(trim(scope_kind))>0 AND length(trim(scope_ref))>0
    AND length(trim(source_decision_ref))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_governance.authority_grant_event (
  authority_grant_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  authority_grant_id text NOT NULL
    REFERENCES sw_governance.authority_grant(authority_grant_id),
  event_kind text NOT NULL CHECK(event_kind IN ('suspended','reactivated','revoked')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0),
  UNIQUE(authority_grant_id,effective_tick)
);
CREATE INDEX authority_grant_event_history_idx
  ON sw_governance.authority_grant_event(authority_grant_id,effective_tick,authority_grant_event_id);

CREATE FUNCTION sw_governance.validate_authority_grant_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
DECLARE
  v_previous sw_governance.authority_grant_event%ROWTYPE;
BEGIN
  PERFORM 1 FROM sw_governance.authority_grant
  WHERE authority_grant_id=NEW.authority_grant_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown authority grant %',NEW.authority_grant_id;
  END IF;

  SELECT * INTO v_previous
  FROM sw_governance.authority_grant_event
  WHERE authority_grant_id=NEW.authority_grant_id
  ORDER BY effective_tick DESC,authority_grant_event_id DESC
  LIMIT 1
  FOR UPDATE;

  IF FOUND THEN
    IF NEW.effective_tick<=v_previous.effective_tick THEN
      RAISE EXCEPTION 'authority grant events must advance effective time';
    END IF;
    IF v_previous.event_kind='revoked' THEN
      RAISE EXCEPTION 'a revoked authority grant cannot be reactivated or changed';
    ELSIF v_previous.event_kind='suspended' AND NEW.event_kind NOT IN ('reactivated','revoked') THEN
      RAISE EXCEPTION 'a suspended authority grant must be reactivated before another transition';
    ELSIF v_previous.event_kind IN ('reactivated') AND NEW.event_kind='reactivated' THEN
      RAISE EXCEPTION 'an active authority grant cannot be reactivated twice';
    END IF;
  ELSIF NEW.event_kind='reactivated' THEN
    RAISE EXCEPTION 'an authority grant cannot be reactivated before suspension';
  END IF;
  RETURN NEW;
END
$bp30$;

CREATE TRIGGER authority_grant_event_validate
BEFORE INSERT ON sw_governance.authority_grant_event
FOR EACH ROW EXECUTE FUNCTION sw_governance.validate_authority_grant_event();

CREATE TABLE sw_governance.governance_decision (
  decision_id text PRIMARY KEY,
  decision_class text NOT NULL,
  decision_status text NOT NULL CHECK(decision_status IN
    ('approved','approved_with_conditions','refused','deferred','returned','disputed','revoked')),
  proposer_ref text NOT NULL,
  approver_ref text NOT NULL,
  authority_grant_id text NOT NULL
    REFERENCES sw_governance.authority_grant(authority_grant_id),
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  expires_tick bigint,
  rationale text NOT NULL,
  conditions jsonb NOT NULL DEFAULT '{}'::jsonb,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK(expires_tick IS NULL OR expires_tick>effective_tick),
  CHECK(jsonb_typeof(conditions)='object'),
  CHECK(length(trim(decision_class))>0 AND length(trim(proposer_ref))>0
    AND length(trim(approver_ref))>0 AND length(trim(scope_kind))>0
    AND length(trim(scope_ref))>0 AND length(trim(rationale))>0
    AND length(trim(source_ref))>0 AND length(trim(idempotency_key))>=8),
  CHECK(proposer_ref<>approver_ref)
);
CREATE INDEX governance_decision_authority_lookup_idx
  ON sw_governance.governance_decision(decision_id,authority_grant_id,decision_status,effective_tick);

CREATE FUNCTION sw_governance.decision_execution_authorises(
  p_decision_id text,
  p_executor_ref text,
  p_action text,
  p_scope_kind text,
  p_scope_ref text,
  p_tick bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30_execution$
  SELECT COALESCE((
    SELECT d.decision_status IN ('approved','approved_with_conditions')
       AND d.proposer_ref<>d.approver_ref
       AND d.approver_ref<>p_executor_ref
       AND d.proposer_ref<>p_executor_ref
       AND d.decision_class=p_action
       AND d.scope_kind=p_scope_kind
       AND d.scope_ref=p_scope_ref
       AND d.effective_tick<=p_tick
       AND (d.expires_tick IS NULL OR p_tick<d.expires_tick)
       AND g.recipient_ref=p_executor_ref
       AND g.permitted_action=p_action
       AND g.scope_kind=p_scope_kind
       AND g.scope_ref=p_scope_ref
       AND g.effective_from_tick<=p_tick
       AND (g.effective_to_tick IS NULL OR p_tick<g.effective_to_tick)
       AND NOT EXISTS (
         SELECT 1 FROM sw_governance.authority_grant_event e
         WHERE e.authority_grant_id=g.authority_grant_id
           AND e.effective_tick<=p_tick
           AND e.event_kind IN ('suspended','revoked')
           AND NOT EXISTS (
             SELECT 1 FROM sw_governance.authority_grant_event r
             WHERE r.authority_grant_id=e.authority_grant_id
               AND r.effective_tick>e.effective_tick
               AND r.effective_tick<=p_tick
               AND r.event_kind='reactivated'
           )
       )
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_id
  ),false)
$bp30_execution$;

CREATE FUNCTION sw_governance.reject_authority_record_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new governance event or decision',TG_TABLE_NAME;
END
$bp30$;

CREATE TRIGGER authority_grant_immutable
BEFORE UPDATE OR DELETE ON sw_governance.authority_grant
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER authority_grant_no_truncate
BEFORE TRUNCATE ON sw_governance.authority_grant
FOR EACH STATEMENT EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER authority_grant_event_immutable
BEFORE UPDATE OR DELETE ON sw_governance.authority_grant_event
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER authority_grant_event_no_truncate
BEFORE TRUNCATE ON sw_governance.authority_grant_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER governance_decision_immutable
BEFORE UPDATE OR DELETE ON sw_governance.governance_decision
FOR EACH ROW EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();
CREATE TRIGGER governance_decision_no_truncate
BEFORE TRUNCATE ON sw_governance.governance_decision
FOR EACH STATEMENT EXECUTE FUNCTION sw_governance.reject_authority_record_mutation();

CREATE FUNCTION sw_governance.decision_authorises(
  p_decision_id text,
  p_actor_ref text,
  p_action text,
  p_scope_kind text,
  p_scope_ref text,
  p_tick bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $bp30$
  SELECT COALESCE((
    SELECT d.decision_status IN ('approved','approved_with_conditions')
       AND d.approver_ref=p_actor_ref
       AND d.proposer_ref<>d.approver_ref
       AND d.decision_class=p_action
       AND d.scope_kind=p_scope_kind
       AND d.scope_ref=p_scope_ref
       AND d.effective_tick<=p_tick
       AND (d.expires_tick IS NULL OR p_tick<d.expires_tick)
       AND g.recipient_ref=d.approver_ref
       AND g.permitted_action=p_action
       AND g.scope_kind=p_scope_kind
       AND g.scope_ref=p_scope_ref
       AND g.effective_from_tick<=p_tick
       AND (g.effective_to_tick IS NULL OR p_tick<g.effective_to_tick)
       AND NOT EXISTS (
         SELECT 1 FROM sw_governance.authority_grant_event e
         WHERE e.authority_grant_id=g.authority_grant_id
           AND e.effective_tick<=p_tick
           AND e.event_kind IN ('suspended','revoked')
           AND NOT EXISTS (
             SELECT 1 FROM sw_governance.authority_grant_event r
             WHERE r.authority_grant_id=e.authority_grant_id
               AND r.effective_tick>e.effective_tick
               AND r.effective_tick<=p_tick
               AND r.event_kind='reactivated'
           )
       )
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_id
  ),false)
$bp30$;

REVOKE ALL ON sw_governance.authority_grant,
  sw_governance.authority_grant_event,
  sw_governance.governance_decision
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_governance.validate_authority_grant_event(),
  sw_governance.reject_authority_record_mutation(),
  sw_governance.decision_authorises(text,text,text,text,text,bigint),
  sw_governance.decision_execution_authorises(text,text,text,text,text,bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.decision_execution_authorises(text,text,text,text,text,bigint)
  TO sw_game_command;

COMMIT;

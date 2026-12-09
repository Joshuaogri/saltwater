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
    AND length(trim(source_decision_ref))>0 AND length(trim(source_ref))>0),
  parent_authority_grant_id text REFERENCES sw_governance.authority_grant(authority_grant_id),
  -- The writer validates this session against sw_auth.session at execution time.
  -- Keep the proposal installable in domain workflows that install BP30 before BP42.
  delegated_by_session_id uuid,
  delegation_idempotency_key text UNIQUE);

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
    AND length(trim(source_ref))>0 AND length(trim(idempotency_key))>=8)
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
  WITH RECURSIVE decision_context AS (
    SELECT d.* FROM sw_governance.governance_decision d
    WHERE d.decision_id=p_decision_id
  ),
  candidate AS (
    SELECT g.* FROM sw_governance.authority_grant g
    CROSS JOIN decision_context d
    WHERE (g.authority_grant_id=d.authority_grant_id
           OR g.source_decision_ref=d.decision_id)
      AND g.recipient_ref=p_executor_ref
      AND g.permitted_action=p_action
      AND g.scope_kind=p_scope_kind
      AND g.scope_ref=p_scope_ref
  ),
  grant_chain AS (
    SELECT c.authority_grant_id,c.parent_authority_grant_id,c.grantor_ref,
           c.recipient_ref,c.permitted_action,c.scope_kind,c.scope_ref,
           c.effective_from_tick,c.effective_to_tick,0 AS depth
    FROM candidate c
    UNION ALL
    SELECT parent.authority_grant_id,parent.parent_authority_grant_id,
           parent.grantor_ref,parent.recipient_ref,parent.permitted_action,
           parent.scope_kind,parent.scope_ref,parent.effective_from_tick,
           parent.effective_to_tick,child.depth+1
    FROM sw_governance.authority_grant parent
    JOIN grant_chain child ON parent.authority_grant_id=child.parent_authority_grant_id
  )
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
       AND EXISTS (
         SELECT 1 FROM grant_chain root
         WHERE root.authority_grant_id=d.authority_grant_id
           AND root.parent_authority_grant_id IS NULL
       )
       AND NOT EXISTS (
         SELECT 1 FROM grant_chain chain
         WHERE chain.permitted_action<>p_action
            OR chain.scope_kind<>p_scope_kind
            OR chain.scope_ref<>p_scope_ref
            OR chain.effective_from_tick>p_tick
            OR (chain.effective_to_tick IS NOT NULL AND p_tick>=chain.effective_to_tick)
            OR EXISTS (
              SELECT 1 FROM sw_governance.authority_grant_event e
              WHERE e.authority_grant_id=chain.authority_grant_id
                AND e.effective_tick<=p_tick
                AND e.event_kind IN ('suspended','revoked')
                AND NOT EXISTS (
                  SELECT 1 FROM sw_governance.authority_grant_event re
                  WHERE re.authority_grant_id=e.authority_grant_id
                    AND re.effective_tick>e.effective_tick
                    AND re.effective_tick<=p_tick
                    AND re.event_kind='reactivated'
                )
            )
       )
    FROM decision_context d
    WHERE EXISTS(SELECT 1 FROM candidate)
  ),false)
$bp30_execution$;

CREATE FUNCTION sw_governance.delegate_authority(
  p_session_id uuid,
  p_parent_grant_id text,
  p_child_grant_id text,
  p_recipient_ref text,
  p_effective_to_tick bigint,
  p_subdelegation_allowed boolean,
  p_source_ref text,
  p_idempotency_key text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_governance,sw_auth,sw_runtime
AS $bp30_delegate$
DECLARE
  v_tick bigint;
  v_parent sw_governance.authority_grant%ROWTYPE;
  v_existing sw_governance.authority_grant%ROWTYPE;
  v_session_ok boolean;
  v_decision sw_governance.governance_decision%ROWTYPE;
BEGIN
  IF p_session_id IS NULL
     OR length(btrim(coalesce(p_parent_grant_id,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_child_grant_id,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_recipient_ref,''))) NOT BETWEEN 1 AND 200
     OR p_effective_to_tick IS NULL OR p_effective_to_tick<0
     OR p_subdelegation_allowed IS NULL
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 240
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'delegation requires a verified player session, exact parent/recipient, finite expiry and provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;

  SELECT EXISTS(
    SELECT 1 FROM sw_auth.session s
    JOIN sw_auth.principal p ON p.principal_id=s.principal_id
    JOIN sw_auth.policy_version pv ON pv.policy_version=s.policy_version AND pv.active
    WHERE s.session_id=p_session_id AND s.status='active'
      AND s.issued_at<=clock_timestamp() AND s.expires_at>clock_timestamp()
      AND p.status='active' AND p.principal_kind='player'
  ) INTO v_session_ok;
  IF NOT v_session_ok THEN
    RAISE EXCEPTION 'delegation requires a current active player session';
  END IF;

  SELECT * INTO STRICT v_parent
  FROM sw_governance.authority_grant
  WHERE authority_grant_id=p_parent_grant_id
  FOR SHARE;
  IF NOT v_parent.subdelegation_allowed THEN
    RAISE EXCEPTION 'parent authority does not explicitly permit subdelegation';
  END IF;
  IF v_parent.effective_from_tick>v_tick
     OR (v_parent.effective_to_tick IS NOT NULL AND v_parent.effective_to_tick<=v_tick)
     OR p_effective_to_tick<=v_tick
     OR (v_parent.effective_to_tick IS NOT NULL AND p_effective_to_tick>v_parent.effective_to_tick) THEN
    RAISE EXCEPTION 'child delegation must remain within the active parent validity period';
  END IF;
  IF EXISTS(
    WITH RECURSIVE ancestors AS (
      SELECT g.* FROM sw_governance.authority_grant g
      WHERE g.authority_grant_id=p_parent_grant_id
      UNION ALL
      SELECT parent.* FROM sw_governance.authority_grant parent
      JOIN ancestors child
        ON parent.authority_grant_id=child.parent_authority_grant_id
    )
    SELECT 1 FROM ancestors a
    WHERE p_recipient_ref IN (a.grantor_ref,a.recipient_ref)
       OR a.effective_from_tick>v_tick
       OR (a.effective_to_tick IS NOT NULL AND a.effective_to_tick<=v_tick)
       OR EXISTS(
         SELECT 1 FROM sw_governance.authority_grant_event e
         WHERE e.authority_grant_id=a.authority_grant_id
           AND e.effective_tick<=v_tick
           AND e.event_kind IN ('suspended','revoked')
           AND NOT EXISTS(
             SELECT 1 FROM sw_governance.authority_grant_event re
             WHERE re.authority_grant_id=e.authority_grant_id
               AND re.effective_tick>e.effective_tick
               AND re.effective_tick<=v_tick
               AND re.event_kind='reactivated'
           )
       )
  ) THEN
    RAISE EXCEPTION 'recipient conflicts with delegation ancestry or an ancestor grant is inactive';
  END IF;

  WITH RECURSIVE ancestors AS (
    SELECT g.* FROM sw_governance.authority_grant g
    WHERE g.authority_grant_id=p_parent_grant_id
    UNION ALL
    SELECT parent.* FROM sw_governance.authority_grant parent
    JOIN ancestors child
      ON parent.authority_grant_id=child.parent_authority_grant_id
  )
  SELECT d.* INTO STRICT v_decision
  FROM sw_governance.governance_decision d
  JOIN ancestors root
    ON root.authority_grant_id=d.authority_grant_id
   AND root.parent_authority_grant_id IS NULL
  WHERE d.decision_id=v_parent.source_decision_ref
    AND d.decision_status IN ('approved','approved_with_conditions')
    AND d.decision_class=v_parent.permitted_action
    AND d.scope_kind=v_parent.scope_kind AND d.scope_ref=v_parent.scope_ref
    AND d.proposer_ref<>d.approver_ref
    AND d.approver_ref=root.recipient_ref
    AND d.effective_tick<=v_tick
    AND (d.expires_tick IS NULL OR v_tick<d.expires_tick)
  FOR SHARE OF d;
  IF v_decision.expires_tick IS NOT NULL AND p_effective_to_tick>v_decision.expires_tick THEN
    RAISE EXCEPTION 'child delegation cannot outlive its approving governance decision';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_governance.authority_grant_event e
    WHERE e.authority_grant_id=v_parent.authority_grant_id
      AND e.effective_tick<=v_tick AND e.event_kind IN ('suspended','revoked')
      AND NOT EXISTS(
        SELECT 1 FROM sw_governance.authority_grant_event re
        WHERE re.authority_grant_id=e.authority_grant_id
          AND re.effective_tick>e.effective_tick AND re.effective_tick<=v_tick
          AND re.event_kind='reactivated'
      )
  ) THEN
    RAISE EXCEPTION 'suspended or revoked parent authority cannot be delegated';
  END IF;

  SELECT * INTO v_existing
  FROM sw_governance.authority_grant
  WHERE authority_grant_id=p_child_grant_id OR delegation_idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.authority_grant_id<>p_child_grant_id
       OR v_existing.parent_authority_grant_id<>p_parent_grant_id
       OR v_existing.grantor_ref<>v_parent.recipient_ref
       OR v_existing.recipient_ref<>p_recipient_ref
       OR v_existing.authority_code<>v_parent.authority_code
       OR v_existing.permitted_action<>v_parent.permitted_action
       OR v_existing.scope_kind<>v_parent.scope_kind
       OR v_existing.scope_ref<>v_parent.scope_ref
       OR v_existing.effective_from_tick<>v_tick
       OR v_existing.effective_to_tick<>p_effective_to_tick
       OR v_existing.subdelegation_allowed<>p_subdelegation_allowed
       OR v_existing.source_decision_ref<>v_parent.source_decision_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.delegated_by_session_id<>p_session_id THEN
      RAISE EXCEPTION 'delegation idempotency key conflicts with existing authority record';
    END IF;
    RETURN v_existing.authority_grant_id;
  END IF;

  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,effective_to_tick,subdelegation_allowed,
    source_decision_ref,source_ref,parent_authority_grant_id,delegated_by_session_id,
    delegation_idempotency_key
  ) VALUES (
    p_child_grant_id,v_parent.recipient_ref,p_recipient_ref,v_parent.authority_code,
    v_parent.permitted_action,v_parent.scope_kind,v_parent.scope_ref,v_tick,
    p_effective_to_tick,p_subdelegation_allowed,v_parent.source_decision_ref,
    p_source_ref,p_parent_grant_id,p_session_id,p_idempotency_key
  );
  RETURN p_child_grant_id;
END
$bp30_delegate$;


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
  sw_governance.decision_execution_authorises(text,text,text,text,text,bigint),
  sw_governance.delegate_authority(uuid,text,text,text,bigint,boolean,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.decision_execution_authorises(text,text,text,text,text,bigint)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_governance.delegate_authority(uuid,text,text,text,bigint,boolean,text,text)
  TO sw_game_command;

COMMIT;

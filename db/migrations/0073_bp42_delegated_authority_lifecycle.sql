-- BP42 durable delegated-authority issuance and revocation.
-- Apply only through the approved migration process; acceptance uses disposable PostgreSQL.
BEGIN;

CREATE TABLE IF NOT EXISTS sw_auth.delegated_authority (
  delegation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  issuer_principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  recipient_principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  grant_id bigint NOT NULL UNIQUE REFERENCES sw_auth.permission_grant(grant_id),
  action text NOT NULL CHECK (length(action) BETWEEN 1 AND 120),
  resource_pattern text NOT NULL CHECK (length(resource_pattern) BETWEEN 1 AND 240),
  purpose text NOT NULL CHECK (length(purpose) BETWEEN 1 AND 120),
  issued_at timestamptz NOT NULL,
  starts_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  policy_version text NOT NULL REFERENCES sw_auth.policy_version(policy_version),
  CHECK (issuer_principal_id<>recipient_principal_id),
  CHECK (starts_at>=issued_at),
  CHECK (expires_at>starts_at),
  CHECK (revoked_at IS NULL OR revoked_at>=issued_at)
);
CREATE INDEX IF NOT EXISTS delegated_authority_recipient_active_idx
  ON sw_auth.delegated_authority(recipient_principal_id,expires_at)
  WHERE revoked_at IS NULL;

CREATE OR REPLACE FUNCTION sw_auth.guard_delegated_authority_change()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_auth
AS $bp42$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'delegated authority records cannot be deleted';
  END IF;
  IF (NEW.delegation_id,NEW.issuer_principal_id,NEW.recipient_principal_id,
      NEW.grant_id,NEW.action,NEW.resource_pattern,NEW.purpose,NEW.issued_at,
      NEW.starts_at,NEW.expires_at,NEW.policy_version)
     IS DISTINCT FROM
     (OLD.delegation_id,OLD.issuer_principal_id,OLD.recipient_principal_id,
      OLD.grant_id,OLD.action,OLD.resource_pattern,OLD.purpose,OLD.issued_at,
      OLD.starts_at,OLD.expires_at,OLD.policy_version) THEN
    RAISE EXCEPTION 'delegation facts are immutable';
  END IF;
  IF OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL THEN
    RAISE EXCEPTION 'delegation may only be revoked once';
  END IF;
  RETURN NEW;
END
$bp42$;
DROP TRIGGER IF EXISTS delegated_authority_lifecycle ON sw_auth.delegated_authority;
CREATE TRIGGER delegated_authority_lifecycle
BEFORE UPDATE OR DELETE ON sw_auth.delegated_authority
FOR EACH ROW EXECUTE FUNCTION sw_auth.guard_delegated_authority_change();

CREATE OR REPLACE FUNCTION sw_auth.issue_delegated_authority(
  p_session_id uuid,
  p_recipient_principal_id uuid,
  p_action text,
  p_resource_pattern text,
  p_purpose text,
  p_starts_at timestamptz,
  p_expires_at timestamptz,
  p_at timestamptz
)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $bp42$
DECLARE
  v_issuer uuid;
  v_policy text;
  v_grant_id bigint;
  v_delegation_id bigint;
  v_delegate_allowed boolean;
  v_delegate_denied boolean;
  v_action_allowed boolean;
  v_action_denied boolean;
BEGIN
  IF p_session_id IS NULL OR p_recipient_principal_id IS NULL
     OR p_action IS NULL OR length(btrim(p_action)) NOT BETWEEN 1 AND 120
     OR p_resource_pattern IS NULL OR length(btrim(p_resource_pattern)) NOT BETWEEN 1 AND 240
     OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 1 AND 120
     OR p_at IS NULL OR p_starts_at IS NULL OR p_expires_at IS NULL
     OR p_starts_at<p_at OR p_expires_at<=p_starts_at
     OR p_expires_at>p_at+interval '30 days' THEN
    RAISE EXCEPTION 'invalid or excessive delegated-authority scope/window';
  END IF;

  SELECT s.principal_id,s.policy_version
    INTO v_issuer,v_policy
  FROM sw_auth.session s
  JOIN sw_auth.principal issuer
    ON issuer.principal_id=s.principal_id AND issuer.status='active'
  JOIN sw_auth.policy_version pv
    ON pv.policy_version=s.policy_version AND pv.active
  WHERE s.session_id=p_session_id AND s.status='active'
    AND s.issued_at<=p_at AND s.expires_at>p_at
  FOR SHARE OF s;
  IF v_issuer IS NULL THEN
    RAISE EXCEPTION 'active verified issuer session required';
  END IF;
  IF v_issuer=p_recipient_principal_id THEN
    RAISE EXCEPTION 'self-delegation is prohibited';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.principal
    WHERE principal_id=p_recipient_principal_id AND status='active'
  ) THEN
    RAISE EXCEPTION 'active delegation recipient required';
  END IF;

  SELECT
    coalesce(bool_or(effect='allow'),false),
    coalesce(bool_or(effect='deny'),false)
  INTO v_delegate_allowed,v_delegate_denied
  FROM sw_auth.matching_permission_grants(
    p_session_id,'delegate_authority',p_resource_pattern,p_purpose,p_at
  );
  SELECT
    coalesce(bool_or(effect='allow'),false),
    coalesce(bool_or(effect='deny'),false)
  INTO v_action_allowed,v_action_denied
  FROM sw_auth.matching_permission_grants(
    p_session_id,p_action,p_resource_pattern,p_purpose,p_at
  );
  IF NOT v_delegate_allowed OR v_delegate_denied
     OR NOT v_action_allowed OR v_action_denied THEN
    RAISE EXCEPTION 'issuer lacks non-denied authority to delegate requested scope';
  END IF;

  INSERT INTO sw_auth.permission_grant(
    action,resource_pattern,purpose,effect,principal_id,
    valid_from,expires_at,policy_version
  ) VALUES (
    p_action,p_resource_pattern,p_purpose,'allow',p_recipient_principal_id,
    p_starts_at,p_expires_at,v_policy
  ) RETURNING grant_id INTO v_grant_id;

  INSERT INTO sw_auth.delegated_authority(
    issuer_principal_id,recipient_principal_id,grant_id,action,
    resource_pattern,purpose,issued_at,starts_at,expires_at,policy_version
  ) VALUES (
    v_issuer,p_recipient_principal_id,v_grant_id,p_action,
    p_resource_pattern,p_purpose,p_at,p_starts_at,p_expires_at,v_policy
  ) RETURNING delegation_id INTO v_delegation_id;

  INSERT INTO sw_auth.audit(
    decided_at,principal_id,session_id,action,resource,purpose,
    allowed,reason,policy_version,correlation_id
  ) VALUES (
    p_at,v_issuer,p_session_id,'delegate_authority',
    'delegation:'||v_delegation_id::text,p_purpose,true,
    'delegation_issued',v_policy,
    (SELECT correlation_id FROM sw_auth.session WHERE session_id=p_session_id)
  );
  RETURN v_delegation_id;
END
$bp42$;

CREATE OR REPLACE FUNCTION sw_auth.revoke_delegated_authority(
  p_session_id uuid,p_delegation_id bigint,p_at timestamptz
)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $bp42$
DECLARE
  v_issuer uuid;
  v_delegation sw_auth.delegated_authority%ROWTYPE;
BEGIN
  IF p_session_id IS NULL OR p_delegation_id IS NULL OR p_at IS NULL THEN
    RAISE EXCEPTION 'session, delegation and revocation time are required';
  END IF;
  SELECT s.principal_id INTO v_issuer
  FROM sw_auth.session s
  JOIN sw_auth.principal p ON p.principal_id=s.principal_id AND p.status='active'
  JOIN sw_auth.policy_version pv ON pv.policy_version=s.policy_version AND pv.active
  WHERE s.session_id=p_session_id AND s.status='active'
    AND s.issued_at<=p_at AND s.expires_at>p_at
  FOR SHARE OF s;
  IF v_issuer IS NULL THEN
    RAISE EXCEPTION 'active verified issuer session required';
  END IF;

  SELECT * INTO v_delegation
  FROM sw_auth.delegated_authority
  WHERE delegation_id=p_delegation_id
  FOR UPDATE;
  IF NOT FOUND OR v_delegation.issuer_principal_id<>v_issuer THEN
    RAISE EXCEPTION 'delegation absent or caller is not its issuer';
  END IF;
  IF v_delegation.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'delegation is already revoked';
  END IF;

  UPDATE sw_auth.delegated_authority
  SET revoked_at=p_at WHERE delegation_id=p_delegation_id;
  UPDATE sw_auth.permission_grant
  SET revoked_at=greatest(p_at,v_delegation.starts_at)
  WHERE grant_id=v_delegation.grant_id AND revoked_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'delegated permission grant is absent or already revoked';
  END IF;
  INSERT INTO sw_auth.audit(
    decided_at,principal_id,session_id,action,resource,purpose,
    allowed,reason,policy_version,correlation_id
  ) VALUES (
    p_at,v_issuer,p_session_id,'revoke_authority',
    'delegation:'||p_delegation_id::text,'delegation_administration',
    true,'delegation_revoked',v_delegation.policy_version,
    (SELECT correlation_id FROM sw_auth.session WHERE session_id=p_session_id)
  );
  RETURN true;
END
$bp42$;

REVOKE ALL ON TABLE sw_auth.delegated_authority FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_auth.issue_delegated_authority(uuid,uuid,text,text,text,timestamptz,timestamptz,timestamptz)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_auth.revoke_delegated_authority(uuid,bigint,timestamptz)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_auth.issue_delegated_authority(uuid,uuid,text,text,text,timestamptz,timestamptz,timestamptz)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_auth.revoke_delegated_authority(uuid,bigint,timestamptz)
  TO sw_game_command;

COMMIT;

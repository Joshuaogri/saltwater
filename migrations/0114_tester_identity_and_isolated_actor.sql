-- Saltwater migration 0114: isolated individual tester identities.
-- Apply only to the dedicated saltwater-testers-isolated Neon branch.
-- Testers authenticate as individual principals but share the isolated test-world
-- player character; audit records retain each tester principal/session.
BEGIN;

CREATE SCHEMA sw_test;
REVOKE ALL ON SCHEMA sw_test FROM PUBLIC;

-- Fail closed if the tester API is accidentally pointed at another Neon branch.
-- The API checks this immutable branch marker on every database connection.
CREATE TABLE sw_test.environment_guard (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  branch_id text NOT NULL CHECK (branch_id='br-weathered-forest-bdoe9i96'),
  installed_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO sw_test.environment_guard(singleton,branch_id)
VALUES (true,'br-weathered-forest-bdoe9i96');

CREATE TABLE sw_test.invitation (
  invitation_id uuid PRIMARY KEY,
  token_digest bytea NOT NULL UNIQUE CHECK (octet_length(token_digest)=32),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  redeemed_at timestamptz,
  redeemed_by uuid REFERENCES sw_auth.principal(principal_id),
  CHECK (expires_at > created_at),
  CHECK ((redeemed_at IS NULL) = (redeemed_by IS NULL))
);

CREATE TABLE sw_test.tester_account (
  tester_id uuid PRIMARY KEY,
  principal_id uuid NOT NULL UNIQUE REFERENCES sw_auth.principal(principal_id),
  username text NOT NULL UNIQUE
    CHECK (username = lower(username) AND username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'),
  display_name text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 80),
  password_salt bytea NOT NULL CHECK (octet_length(password_salt)=16),
  password_hash bytea NOT NULL CHECK (octet_length(password_hash)=32),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','suspended','disabled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_login_at timestamptz
);

CREATE INDEX tester_account_status_idx
  ON sw_test.tester_account(status,username);

-- Multiple tester principals map to the one test-world character. The player
-- profile itself remains single-human; tester identity is never the live player.
CREATE TABLE sw_test.actor_binding (
  principal_id uuid PRIMARY KEY REFERENCES sw_auth.principal(principal_id),
  player_id uuid NOT NULL REFERENCES sw_player.profile(player_id),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE FUNCTION sw_test.guard_invitation_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'tester invitations are append-only';
  END IF;
  IF (NEW.invitation_id,NEW.token_digest,NEW.created_at,NEW.expires_at)
     IS DISTINCT FROM
     (OLD.invitation_id,OLD.token_digest,OLD.created_at,OLD.expires_at) THEN
    RAISE EXCEPTION 'tester invitation facts are immutable';
  END IF;
  IF OLD.redeemed_at IS NOT NULL OR NEW.redeemed_at IS NULL
     OR NEW.redeemed_by IS NULL THEN
    RAISE EXCEPTION 'tester invitation may only be redeemed once';
  END IF;
  RETURN NEW;
END
$$;
CREATE TRIGGER tester_invitation_lifecycle
BEFORE UPDATE OR DELETE ON sw_test.invitation
FOR EACH ROW EXECUTE FUNCTION sw_test.guard_invitation_change();

CREATE FUNCTION sw_test.guard_tester_account_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'tester accounts cannot be deleted; disable them instead';
  END IF;
  IF (NEW.tester_id,NEW.principal_id,NEW.username,NEW.created_at)
     IS DISTINCT FROM
     (OLD.tester_id,OLD.principal_id,OLD.username,OLD.created_at) THEN
    RAISE EXCEPTION 'tester account identity facts are immutable';
  END IF;
  IF NEW.updated_at < OLD.updated_at THEN
    RAISE EXCEPTION 'tester account update time cannot move backwards';
  END IF;
  RETURN NEW;
END
$$;
CREATE TRIGGER tester_account_lifecycle
BEFORE UPDATE OR DELETE ON sw_test.tester_account
FOR EACH ROW EXECUTE FUNCTION sw_test.guard_tester_account_change();

CREATE FUNCTION sw_test.reject_actor_binding_mutation() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'tester actor bindings are immutable';
END
$$;
CREATE TRIGGER tester_actor_binding_immutable
BEFORE UPDATE OR DELETE ON sw_test.actor_binding
FOR EACH ROW EXECUTE FUNCTION sw_test.reject_actor_binding_mutation();

-- Give test principals the existing player-command surface, but not hidden-truth
-- disclosure. These grants are effective only in this isolated database branch.
INSERT INTO sw_auth.permission_grant
  (action,resource_pattern,purpose,effect,principal_kind,policy_version)
SELECT action,resource_pattern,purpose,effect,'test',policy_version
FROM sw_auth.permission_grant
WHERE principal_kind='player'
  AND action LIKE 'player.command.%'
  AND revoked_at IS NULL
ON CONFLICT DO NOTHING;

-- The dedicated tester API uses the existing runtime role. It receives only the
-- additional tester-account and shared test-actor permissions it needs.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='saltwater_runtime_app') THEN
    GRANT USAGE ON SCHEMA sw_test TO saltwater_runtime_app;
    GRANT SELECT,INSERT,UPDATE ON sw_test.invitation TO saltwater_runtime_app;
    GRANT SELECT,INSERT,UPDATE ON sw_test.tester_account TO saltwater_runtime_app;
    GRANT SELECT ON sw_test.actor_binding TO saltwater_runtime_app;
    GRANT SELECT ON sw_test.environment_guard TO saltwater_runtime_app;
    GRANT USAGE ON SCHEMA sw_auth TO saltwater_runtime_app;
    GRANT SELECT,INSERT ON sw_auth.principal TO saltwater_runtime_app;
    GRANT SELECT,INSERT ON sw_auth.principal_role TO saltwater_runtime_app;
    GRANT SELECT,INSERT,UPDATE ON sw_auth.session TO saltwater_runtime_app;
    GRANT SELECT,INSERT ON sw_auth.audit TO saltwater_runtime_app;
    GRANT SELECT ON sw_auth.policy_version TO saltwater_runtime_app;
  END IF;
END
$$;

COMMIT;

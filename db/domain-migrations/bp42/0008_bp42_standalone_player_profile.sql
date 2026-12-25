-- BP42 migration 0008: standalone player profile and one-time OAuth codes.
-- A game account exists independently of any canonical person or police career.
BEGIN;

CREATE TABLE sw_auth.player_profile (
  player_record_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  player_id uuid NOT NULL UNIQUE,
  principal_id uuid NOT NULL UNIQUE REFERENCES sw_auth.principal(principal_id),
  display_name text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 80),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER player_profile_immutable
BEFORE UPDATE OR DELETE ON sw_auth.player_profile
FOR EACH ROW EXECUTE FUNCTION sw_auth.reject_immutable_change();

CREATE TABLE sw_auth.oauth_authorization_code (
  code_digest bytea PRIMARY KEY CHECK (octet_length(code_digest)=32),
  client_id text NOT NULL CHECK (length(btrim(client_id)) BETWEEN 1 AND 500),
  redirect_uri text NOT NULL CHECK (length(btrim(redirect_uri)) BETWEEN 1 AND 1000),
  code_challenge text NOT NULL CHECK (code_challenge ~ '^[A-Za-z0-9_-]{43}$'),
  code_challenge_method text NOT NULL CHECK (code_challenge_method='S256'),
  resource text NOT NULL CHECK (length(btrim(resource)) BETWEEN 1 AND 500),
  scope text NOT NULL CHECK (length(btrim(scope)) BETWEEN 1 AND 120),
  principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  issued_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  CHECK (expires_at > issued_at),
  CHECK (consumed_at IS NULL OR consumed_at >= issued_at)
);
CREATE INDEX oauth_authorization_code_expiry_idx
  ON sw_auth.oauth_authorization_code(expires_at);
CREATE INDEX oauth_authorization_code_principal_idx
  ON sw_auth.oauth_authorization_code(principal_id,issued_at DESC);

CREATE FUNCTION sw_auth.guard_oauth_authorization_code()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'OAuth authorization codes cannot be deleted';
  END IF;
  IF (NEW.code_digest,NEW.client_id,NEW.redirect_uri,NEW.code_challenge,
      NEW.code_challenge_method,NEW.resource,NEW.scope,NEW.principal_id,
      NEW.issued_at,NEW.expires_at)
     IS DISTINCT FROM
     (OLD.code_digest,OLD.client_id,OLD.redirect_uri,OLD.code_challenge,
      OLD.code_challenge_method,OLD.resource,OLD.scope,OLD.principal_id,
      OLD.issued_at,OLD.expires_at) THEN
    RAISE EXCEPTION 'OAuth authorization code issuance facts are immutable';
  END IF;
  IF OLD.consumed_at IS NOT NULL OR NEW.consumed_at IS NULL THEN
    RAISE EXCEPTION 'OAuth authorization code may be consumed only once';
  END IF;
  RETURN NEW;
END
$function$;
CREATE TRIGGER oauth_authorization_code_lifecycle
BEFORE UPDATE OR DELETE ON sw_auth.oauth_authorization_code
FOR EACH ROW EXECUTE FUNCTION sw_auth.guard_oauth_authorization_code();

CREATE FUNCTION sw_auth.register_standalone_player(
  p_player_id uuid,
  p_principal_id uuid,
  p_display_name text
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $function$
DECLARE
  v_subject text;
  v_profile sw_auth.player_profile%ROWTYPE;
  v_principal sw_auth.principal%ROWTYPE;
BEGIN
  IF p_player_id IS NULL OR p_principal_id IS NULL
     OR p_display_name IS NULL OR length(btrim(p_display_name)) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'standalone player identity is invalid';
  END IF;
  v_subject := 'player:' || p_player_id::text;

  INSERT INTO sw_auth.principal(
    principal_id,issuer,subject,principal_kind,status,person_id
  )
  VALUES (
    p_principal_id,'saltwater-game',v_subject,'player','active',NULL
  )
  ON CONFLICT (principal_id) DO NOTHING;

  SELECT * INTO v_principal
  FROM sw_auth.principal
  WHERE principal_id=p_principal_id
  FOR UPDATE;

  IF NOT FOUND OR v_principal.issuer<>'saltwater-game'
     OR v_principal.subject<>v_subject
     OR v_principal.principal_kind<>'player'
     OR v_principal.status<>'active'
     OR v_principal.person_id IS NOT NULL THEN
    RAISE EXCEPTION 'standalone player principal is missing, conflicting, or already person-bound';
  END IF;

  INSERT INTO sw_auth.player_profile(player_id,principal_id,display_name)
  VALUES (p_player_id,p_principal_id,btrim(p_display_name))
  ON CONFLICT (player_id) DO NOTHING;

  SELECT * INTO v_profile
  FROM sw_auth.player_profile
  WHERE player_id=p_player_id
  FOR UPDATE;

  IF NOT FOUND OR v_profile.principal_id<>p_principal_id
     OR v_profile.display_name<>btrim(p_display_name) THEN
    RAISE EXCEPTION 'standalone player profile conflicts with its immutable identity';
  END IF;

  RETURN v_profile.player_record_id;
END
$function$;

REVOKE ALL ON FUNCTION sw_auth.register_standalone_player(uuid,uuid,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_auth.register_standalone_player(uuid,uuid,text)
  TO sw_auth_owner;
GRANT SELECT,INSERT ON sw_auth.player_profile TO sw_auth_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_auth.player_profile_player_record_id_seq TO sw_auth_owner;
GRANT SELECT,INSERT,UPDATE ON sw_auth.oauth_authorization_code TO sw_auth_owner;
REVOKE ALL ON TABLE sw_auth.player_profile,sw_auth.oauth_authorization_code
  FROM PUBLIC,sw_game_command,sw_game_readonly;

DO $policy$
DECLARE
  v_policy text := 'BP42-PLAYER-BASELINE-V1';
BEGIN
  IF EXISTS (
    SELECT 1 FROM sw_auth.policy_version
    WHERE active AND policy_version<>v_policy
  ) THEN
    RAISE EXCEPTION 'BP42 already has a different active policy version';
  END IF;
  INSERT INTO sw_auth.policy_version(policy_version,description,active)
  VALUES (v_policy,'Least-privilege standalone player command and BP02 road-travel baseline',true)
  ON CONFLICT (policy_version) DO NOTHING;
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.policy_version
    WHERE policy_version=v_policy AND active
  ) THEN
    RAISE EXCEPTION 'BP42 standalone player policy version is not active';
  END IF;
END
$policy$;

INSERT INTO sw_auth.permission_grant(
  action,resource_pattern,purpose,effect,principal_kind,policy_version
)
SELECT action,'player:*','gameplay','allow','player','BP42-PLAYER-BASELINE-V1'
FROM unnest(ARRAY[
  'player.command.help',
  'player.command.status',
  'player.command.profile',
  'player.command.start',
  'player.command.pause',
  'player.command.resume',
  'player.command.quit',
  'player.command.home',
  'player.command.workspaces',
  'player.command.workspace',
  'player.command.back',
  'player.command.where',
  'player.command.find',
  'player.command.travel'
]) AS action;

DO $api_grants$
BEGIN
  IF to_regrole('saltwater_player_api') IS NOT NULL THEN
    EXECUTE 'GRANT USAGE ON SCHEMA sw_auth TO saltwater_player_api';
    EXECUTE 'GRANT SELECT ON sw_auth.principal,sw_auth.session,sw_auth.policy_version,sw_auth.principal_role,sw_auth.player_profile TO saltwater_player_api';
    EXECUTE 'GRANT INSERT ON sw_auth.session,sw_auth.audit TO saltwater_player_api';
    EXECUTE 'GRANT USAGE ON SEQUENCE sw_auth.audit_audit_id_seq TO saltwater_player_api';
    EXECUTE 'GRANT SELECT,INSERT,UPDATE ON sw_auth.oauth_authorization_code TO saltwater_player_api';
    EXECUTE 'GRANT EXECUTE ON FUNCTION sw_auth.register_standalone_player(uuid,uuid,text) TO saltwater_player_api';
    EXECUTE 'GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) TO saltwater_player_api';
  END IF;
END
$api_grants$;

DO $verify$
BEGIN
  IF to_regclass('sw_auth.player_profile') IS NULL
     OR to_regclass('sw_auth.oauth_authorization_code') IS NULL
     OR to_regprocedure('sw_auth.register_standalone_player(uuid,uuid,text)') IS NULL
     OR EXISTS (
       SELECT 1 FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) acl
       WHERE p.oid='sw_auth.register_standalone_player(uuid,uuid,text)'::regprocedure
         AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
     )
     OR has_function_privilege('sw_game_command','sw_auth.register_standalone_player(uuid,uuid,text)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_auth.player_profile','SELECT')
     OR has_table_privilege('sw_game_command','sw_auth.oauth_authorization_code','SELECT')
     OR (SELECT count(*) FROM sw_auth.policy_version
         WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND active)<>1
     OR (SELECT count(*) FROM sw_auth.permission_grant
         WHERE policy_version='BP42-PLAYER-BASELINE-V1'
           AND principal_kind='player' AND purpose='gameplay' AND effect='allow')<>14 THEN
    RAISE EXCEPTION 'BP42 standalone player schema, policy, or privacy boundary failed';
  END IF;
END
$verify$;

COMMIT;

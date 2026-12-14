-- Saltwater production migration 0115: short-lived OAuth authorization codes.
-- Stores only SHA-256 digests of one-time codes; access tokens remain in the
-- existing sw_auth.session lifecycle. This migration is committed but must be
-- applied separately after explicit production-database approval.
BEGIN;

CREATE TABLE sw_auth.oauth_authorization_code (
  code_digest bytea PRIMARY KEY CHECK (octet_length(code_digest)=32),
  client_id text NOT NULL CHECK (length(client_id) BETWEEN 1 AND 2048),
  redirect_uri text NOT NULL CHECK (length(redirect_uri) BETWEEN 1 AND 2048),
  code_challenge text NOT NULL CHECK (length(code_challenge)=43),
  code_challenge_method text NOT NULL DEFAULT 'S256'
    CHECK (code_challenge_method='S256'),
  resource text NOT NULL CHECK (length(resource) BETWEEN 1 AND 2048),
  scope text NOT NULL DEFAULT 'mcp',
  principal_id uuid NOT NULL REFERENCES sw_auth.principal(principal_id),
  issued_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  CHECK (expires_at > issued_at),
  CHECK (expires_at <= issued_at + interval '10 minutes'),
  CHECK (consumed_at IS NULL OR consumed_at >= issued_at)
);

CREATE INDEX oauth_authorization_code_expiry_idx
  ON sw_auth.oauth_authorization_code(expires_at);

REVOKE ALL ON sw_auth.oauth_authorization_code FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE
  ON sw_auth.oauth_authorization_code TO saltwater_runtime_app;

COMMIT;

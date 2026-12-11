-- Durable audit identity for the in-process NPC Director.
-- This is an audit principal only; it has no login credential or session.
BEGIN;

INSERT INTO sw_auth.principal(
  principal_id, issuer, subject, principal_kind, status
) VALUES (
  '2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731',
  'saltwater', 'npc-director:main', 'service', 'active'
)
ON CONFLICT (issuer, subject) DO NOTHING;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_auth.principal
    WHERE principal_id='2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731'
      AND issuer='saltwater'
      AND subject='npc-director:main'
      AND principal_kind='service'
      AND status='active'
  ) THEN
    RAISE EXCEPTION 'BP42 NPC Director audit principal identity conflicts with existing principal';
  END IF;
END
$$;

COMMIT;

\set ON_ERROR_STOP on
BEGIN;

-- An organisation is an identity/relationship record, not an authority grant.
-- BP04 must fail closed: public powers require a separately modelled authority
-- record and explicit scope; organisation_type alone is never sufficient.
DO $bp04$
DECLARE
  v_forbidden_columns text[];
BEGIN
  IF to_regclass('sw_property.organisation') IS NULL THEN
    RAISE EXCEPTION 'canonical organisation register is missing';
  END IF;

  SELECT array_agg(column_name ORDER BY column_name)
    INTO v_forbidden_columns
  FROM information_schema.columns
  WHERE table_schema='sw_property'
    AND table_name='organisation'
    AND column_name IN (
      'is_public_authority','public_authority','authority_status',
      'authority_scope','jurisdiction','public_powers','enforcement_powers',
      'statutory_mandate','authority_grant_id'
    );

  IF coalesce(cardinality(v_forbidden_columns),0)<>0 THEN
    RAISE EXCEPTION
      'organisation identity must not itself contain authority-bearing fields: %',
      v_forbidden_columns;
  END IF;

  IF to_regclass('sw_property.public_authority') IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='sw_property'
         AND table_name='public_authority'
         AND column_name IN ('authority_id','authority_scope','grant_source_ref')
       GROUP BY table_schema,table_name
       HAVING count(*)=3
     ) THEN
    RAISE EXCEPTION
      'any future public-authority register must hold its own stable identity, scope and grant provenance';
  END IF;
END
$bp04$;

INSERT INTO sw_property.organisation(
  organisation_id,display_name,organisation_type,registered_city,status,source_dataset,source_record
) VALUES (
  'SWD02-ORG-IDENTITY-ONLY',
  'NPC Organisation Identity-Only Acceptance Fixture',
  'public_authority',
  'Saltwater',
  'active',
  'bp04_d02_authority_separation_acceptance',
  '{"fixture":"identity-only; no public authority grant"}'::jsonb
);

DO $bp04$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_property.organisation
    WHERE organisation_id='SWD02-ORG-IDENTITY-ONLY'
      AND organisation_type='public_authority'
  ) THEN
    RAISE EXCEPTION 'organisation identity fixture was not created';
  END IF;

  -- No BP04 authority-bearing relation or authority columns exist to infer a
  -- public mandate from this row. A future authority feature must add a
  -- separate, explicitly granted and scoped record rather than changing this
  -- identity-only contract.
  IF to_regclass('sw_property.public_authority') IS NOT NULL THEN
    RAISE EXCEPTION 'identity-only organisation unexpectedly resolves as authority register';
  END IF;
END
$bp04$;

ROLLBACK;

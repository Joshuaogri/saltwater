-- BP04 migration 0037: narrow SW-UNS identity-existence adapter.
-- BP04 retains table ownership and row-lock authority; BP01 receives EXECUTE only.
BEGIN;

SET LOCAL ROLE sw_property_owner;

DO $preflight$
BEGIN
  IF to_regrole('sw_names_owner') IS NULL THEN
    RAISE EXCEPTION 'sw_names_owner must exist before installing the BP04 SW-UNS adapter';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_property')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_property_owner') THEN
    RAISE EXCEPTION 'sw_property schema is not owned by sw_property_owner';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_property.assert_sw_uns_bp04_entity_exists(
  p_entity_type text,
  p_entity_ref text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_property
AS $fn$
BEGIN
  IF p_entity_ref IS NULL OR btrim(p_entity_ref)='' THEN
    RAISE EXCEPTION 'BP04 SW-UNS identity reference must be a non-empty text ID'
      USING ERRCODE='22023';
  END IF;

  CASE p_entity_type
    WHEN 'BUSINESS' THEN
      PERFORM 1 FROM sw_property.business
      WHERE business_id=p_entity_ref FOR UPDATE;
    WHEN 'PROPERTY' THEN
      PERFORM 1 FROM sw_property.property_site
      WHERE property_id=p_entity_ref FOR UPDATE;
    WHEN 'BUILDING' THEN
      PERFORM 1 FROM sw_property.building
      WHERE building_id=p_entity_ref FOR UPDATE;
    WHEN 'PREMISES' THEN
      PERFORM 1 FROM sw_property.premises
      WHERE premises_id=p_entity_ref FOR UPDATE;
    WHEN 'ORGANISATION' THEN
      PERFORM 1 FROM sw_property.organisation
      WHERE organisation_id=p_entity_ref FOR UPDATE;
    ELSE
      RAISE EXCEPTION 'unsupported BP04 SW-UNS entity type %',p_entity_type
        USING ERRCODE='22023';
  END CASE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP04 owner entity does not exist: type %, text ID %',
      p_entity_type,p_entity_ref
      USING ERRCODE='23503';
  END IF;
END
$fn$;

REVOKE ALL ON FUNCTION sw_property.assert_sw_uns_bp04_entity_exists(text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command,sw_schema_verifier;
GRANT USAGE ON SCHEMA sw_property TO sw_names_owner;
GRANT EXECUTE ON FUNCTION sw_property.assert_sw_uns_bp04_entity_exists(text,text)
  TO sw_names_owner;

RESET ROLE;
COMMIT;

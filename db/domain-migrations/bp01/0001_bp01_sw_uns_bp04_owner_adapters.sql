-- BP01 SW-UNS integration with the approved BP04 identity owners.
-- BP01 owns registry contracts; BP04 retains ownership of all five entity tables.
BEGIN;

DO $preflight$
DECLARE
  item record;
  actual_type text;
  is_primary_key boolean;
BEGIN
  IF to_regrole('sw_names_owner') IS NULL OR to_regrole('sw_property_owner') IS NULL THEN
    RAISE EXCEPTION 'BP01/BP04 owner roles must exist before SW-UNS adapter integration';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_names')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_names_owner') THEN
    RAISE EXCEPTION 'sw_names schema is not owned by sw_names_owner';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_property')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_property_owner') THEN
    RAISE EXCEPTION 'sw_property schema is not owned by sw_property_owner';
  END IF;
  IF to_regprocedure('sw_geo.assert_sw_uns_geography_exists(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP02 migration 0003 SW-UNS geography verifier must be applied first';
  END IF;
  IF to_regprocedure('sw_people.assert_sw_uns_person_exists(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP03 migration 0001 SW-UNS person verifier must be applied first';
  END IF;
  IF to_regprocedure('sw_property.assert_sw_uns_bp04_entity_exists(text,text)') IS NULL THEN
    RAISE EXCEPTION 'BP04 migration 0037 SW-UNS identity verifier must be applied first';
  END IF;

  FOR item IN
    SELECT * FROM (VALUES
      ('BUSINESS','business','business_id'),
      ('PROPERTY','property_site','property_id'),
      ('BUILDING','building','building_id'),
      ('PREMISES','premises','premises_id'),
      ('ORGANISATION','organisation','organisation_id')
    ) AS expected(entity_type,relation_name,identity_column)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM sw_names.entity_type_contract c
      WHERE c.entity_type=item.entity_type
        AND c.owner_blueprint='BP04'
        AND c.owner_schema='sw_property'
    ) THEN
      RAISE EXCEPTION 'Missing or incorrectly owned SW-UNS contract for %',item.entity_type;
    END IF;
    IF to_regclass(format('%I.%I','sw_property',item.relation_name)) IS NULL THEN
      RAISE EXCEPTION 'BP04 owner relation sw_property.% is missing',item.relation_name;
    END IF;
    SELECT format_type(a.atttypid,a.atttypmod) INTO actual_type
    FROM pg_attribute a
    WHERE a.attrelid=to_regclass(format('%I.%I','sw_property',item.relation_name))
      AND a.attname=item.identity_column AND a.attnum>0 AND NOT a.attisdropped;
    IF actual_type IS DISTINCT FROM 'text' THEN
      RAISE EXCEPTION 'BP04 identity %.% must be text, found %',
        item.relation_name,item.identity_column,actual_type;
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM pg_index i
      JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=i.indkey[0]
      WHERE i.indrelid=to_regclass(format('%I.%I','sw_property',item.relation_name))
        AND i.indisprimary AND i.indnkeyatts=1 AND a.attname=item.identity_column
    ) INTO is_primary_key;
    IF NOT is_primary_key THEN
      RAISE EXCEPTION 'BP04 identity %.% is not its single-column primary key',
        item.relation_name,item.identity_column;
    END IF;
  END LOOP;
END
$preflight$;

-- BP04 owns the locked identity check. BP01 receives only EXECUTE on
-- that narrow verifier; no BP04 table or column privileges are granted here.

SET LOCAL ROLE sw_names_owner;

UPDATE sw_names.entity_type_contract
SET owner_relation='property_site',
    connected=true,
    disabled_reason=NULL,
    updated_at=clock_timestamp()
WHERE entity_type='PROPERTY'
  AND owner_blueprint='BP04'
  AND owner_schema='sw_property'
  AND owner_relation='property'
  AND identity_column='property_id'
  AND identity_kind='text';

UPDATE sw_names.entity_type_contract
SET connected=true,
    disabled_reason=NULL,
    updated_at=clock_timestamp()
WHERE (entity_type,owner_relation,identity_column) IN (
  ('BUSINESS','business','business_id'),
  ('BUILDING','building','building_id'),
  ('PREMISES','premises','premises_id'),
  ('ORGANISATION','organisation','organisation_id')
)
AND owner_blueprint='BP04'
AND owner_schema='sw_property'
AND identity_kind='text';

DO $assert$
BEGIN
  IF (SELECT count(*) FROM sw_names.entity_type_contract
      WHERE owner_blueprint='BP04' AND connected
        AND (entity_type,owner_relation,identity_column) IN (
          ('BUSINESS','business','business_id'),
          ('PROPERTY','property_site','property_id'),
          ('BUILDING','building','building_id'),
          ('PREMISES','premises','premises_id'),
          ('ORGANISATION','organisation','organisation_id')
        )) <> 5 THEN
    RAISE EXCEPTION 'BP01 SW-UNS did not connect all five approved BP04 owner adapters';
  END IF;
END
$assert$;

CREATE OR REPLACE FUNCTION sw_names.assert_entity_exists(
  p_entity_type text,p_entity_id bigint,p_entity_ref text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_connected boolean;
BEGIN
  SELECT connected INTO v_connected
  FROM sw_names.entity_type_contract
  WHERE entity_type=p_entity_type
  FOR SHARE;

  IF NOT FOUND OR NOT v_connected THEN
    RAISE EXCEPTION 'SW-UNS owner % is not connected to its approved domain table',p_entity_type
      USING ERRCODE='55000';
  END IF;

  CASE p_entity_type
    WHEN 'GEOGRAPHY' THEN
      PERFORM sw_geo.assert_sw_uns_geography_exists(p_entity_id);
      RETURN;
    WHEN 'PERSON' THEN
      PERFORM sw_people.assert_sw_uns_person_exists(p_entity_id);
      RETURN;
    WHEN 'BUSINESS' THEN
      PERFORM sw_property.assert_sw_uns_bp04_entity_exists(p_entity_type,p_entity_ref);
      RETURN;
    WHEN 'PROPERTY' THEN
      PERFORM sw_property.assert_sw_uns_bp04_entity_exists(p_entity_type,p_entity_ref);
      RETURN;
    WHEN 'BUILDING' THEN
      PERFORM sw_property.assert_sw_uns_bp04_entity_exists(p_entity_type,p_entity_ref);
      RETURN;
    WHEN 'PREMISES' THEN
      PERFORM sw_property.assert_sw_uns_bp04_entity_exists(p_entity_type,p_entity_ref);
      RETURN;
    WHEN 'ORGANISATION' THEN
      PERFORM sw_property.assert_sw_uns_bp04_entity_exists(p_entity_type,p_entity_ref);
      RETURN;
    ELSE
      RAISE EXCEPTION 'unsupported SW-UNS entity type %',p_entity_type
        USING ERRCODE='22023';
  END CASE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SW-UNS owner entity does not exist: type %, numeric ID %, text ID %',
      p_entity_type,p_entity_id,p_entity_ref
      USING ERRCODE='23503';
  END IF;
END
$fn$;

RESET ROLE;
COMMIT;

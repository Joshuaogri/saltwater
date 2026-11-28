\set ON_ERROR_STOP on
BEGIN;

-- An external supplier/provider is a reference used by the local simulation.
-- It must not create a second playable geography or population.
CREATE TEMP TABLE bp04_d05_world_counts (
  schema_name text NOT NULL,
  table_name text NOT NULL,
  row_count bigint NOT NULL,
  PRIMARY KEY(schema_name,table_name)
) ON COMMIT DROP;

DO $bp04$
DECLARE
  r record;
  v_count bigint;
BEGIN
  IF to_regclass('sw_property.organisation') IS NULL
     OR to_regclass('sw_people.person') IS NULL THEN
    RAISE EXCEPTION 'BP04 organisation and BP03 person interfaces must be provisioned';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_tables WHERE schemaname='sw_geo') THEN
    RAISE EXCEPTION 'canonical BP02 geography schema is not provisioned';
  END IF;

  FOR r IN
    SELECT schemaname,tablename FROM pg_tables
    WHERE schemaname IN ('sw_geo','sw_people')
    ORDER BY schemaname,tablename
  LOOP
    EXECUTE format('SELECT count(*) FROM %I.%I',r.schemaname,r.tablename)
      INTO v_count;
    INSERT INTO bp04_d05_world_counts(schema_name,table_name,row_count)
      VALUES(r.schemaname,r.tablename,v_count);
  END LOOP;
END
$bp04$;

INSERT INTO sw_property.organisation(
  organisation_id,display_name,organisation_type,registered_city,status,source_dataset
) VALUES (
  'SWD05-EXTERNAL-REFERENCE',
  'NPC Off-Map Supplier Reference',
  'external_supplier',
  NULL,
  'active',
  'bp04_d05_external_reference_acceptance'
);

DO $bp04$
DECLARE
  r record;
  v_count bigint;
  v_before bigint;
BEGIN
  FOR r IN
    SELECT schemaname,tablename FROM pg_tables
    WHERE schemaname IN ('sw_geo','sw_people')
    ORDER BY schemaname,tablename
  LOOP
    EXECUTE format('SELECT count(*) FROM %I.%I',r.schemaname,r.tablename)
      INTO v_count;
    SELECT row_count INTO v_before
    FROM bp04_d05_world_counts
    WHERE schema_name=r.schemaname AND table_name=r.tablename;
    IF v_before IS NULL OR v_count<>v_before THEN
      RAISE EXCEPTION
        'external organisation reference changed playable world table %.% (% -> %)',
        r.schemaname,r.tablename,v_before,v_count;
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM sw_property.organisation
    WHERE organisation_id='SWD05-EXTERNAL-REFERENCE'
      AND organisation_type='external_supplier'
      AND registered_city IS NULL
  ) THEN
    RAISE EXCEPTION 'external organisation reference was not retained as an off-map record';
  END IF;
END
$bp04$;

ROLLBACK;

-- Saltwater migration 0127: bind shared cross-domain identities to canonical BP03.
-- Additive only: retain legacy FKs until every legacy reader/writer is migrated.
-- Must run after 0118 (clean BP03 schema) and 0119 (identity-preserving transfer)
-- on a live-data upgrade. On a clean seed database, the shared tables are empty.
BEGIN;

DO $preflight$
DECLARE
  item record;
  missing_count bigint;
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL THEN
    RAISE EXCEPTION 'BP03 canonical person table is required before shared identity binding';
  END IF;

  FOR item IN
    SELECT * FROM (VALUES
      ('sw_auth','principal','person_id','principal_person_id_bp03_fkey'),
      ('sw_auth','session','active_person_id','session_active_person_id_bp03_fkey'),
      ('sw_core','event_person_ref','person_id','event_person_ref_person_id_bp03_fkey'),
      ('sw_player','identity_binding','person_id','identity_binding_person_id_bp03_fkey'),
      ('sw_police','personnel','person_id','personnel_person_id_bp03_fkey'),
      ('sw_police','personnel','supervisor_person_id','personnel_supervisor_person_id_bp03_fkey')
    ) AS x(schema_name,table_name,column_name,constraint_name)
  LOOP
    IF to_regclass(format('%I.%I',item.schema_name,item.table_name)) IS NULL THEN
      RAISE EXCEPTION 'Required shared identity relation %.% is missing',item.schema_name,item.table_name;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema=item.schema_name
        AND table_name=item.table_name
        AND column_name=item.column_name
    ) THEN
      RAISE EXCEPTION 'Required shared identity column %.%.% is missing',
        item.schema_name,item.table_name,item.column_name;
    END IF;

    EXECUTE format(
      'SELECT count(*) FROM %I.%I s LEFT JOIN sw_bp03.person p ON p.person_id=s.%I WHERE s.%I IS NOT NULL AND p.person_id IS NULL',
      item.schema_name,item.table_name,item.column_name,item.column_name
    ) INTO missing_count;

    IF missing_count<>0 THEN
      RAISE EXCEPTION 'Cannot bind %.%.% to BP03: % orphan identity values',
        item.schema_name,item.table_name,item.column_name,missing_count;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_constraint
      WHERE conrelid=to_regclass(format('%I.%I',item.schema_name,item.table_name))
        AND conname=item.constraint_name
    ) THEN
      EXECUTE format(
        'ALTER TABLE %I.%I ADD CONSTRAINT %I FOREIGN KEY (%I) REFERENCES sw_bp03.person(person_id) NOT VALID',
        item.schema_name,item.table_name,item.constraint_name,item.column_name
      );
    END IF;
  END LOOP;
END
$preflight$;

ALTER TABLE sw_auth.principal VALIDATE CONSTRAINT principal_person_id_bp03_fkey;
ALTER TABLE sw_auth.session VALIDATE CONSTRAINT session_active_person_id_bp03_fkey;
ALTER TABLE sw_core.event_person_ref VALIDATE CONSTRAINT event_person_ref_person_id_bp03_fkey;
ALTER TABLE sw_player.identity_binding VALIDATE CONSTRAINT identity_binding_person_id_bp03_fkey;
ALTER TABLE sw_police.personnel VALIDATE CONSTRAINT personnel_person_id_bp03_fkey;
ALTER TABLE sw_police.personnel VALIDATE CONSTRAINT personnel_supervisor_person_id_bp03_fkey;

COMMIT;

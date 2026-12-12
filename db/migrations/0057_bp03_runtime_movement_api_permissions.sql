-- Saltwater runtime migration 0057: least-privilege BP03 movement API access.
-- Runtime application reads the append-only movement ledger and writes only through
-- the SECURITY DEFINER movement function; direct table DML is not permitted.
BEGIN;
DO $bp03_runtime_movement_acl$
BEGIN
 IF to_regclass('sw_people.person_movement_event') IS NULL
  OR to_regprocedure('sw_people.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text)') IS NULL THEN
  RAISE EXCEPTION 'BP03 movement API must be installed before runtime permissions';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='saltwater_runtime_app') THEN
  RAISE EXCEPTION 'saltwater_runtime_app role is required on the runtime branch';
 END IF;
 EXECUTE 'REVOKE ALL ON TABLE sw_people.person_movement_event FROM saltwater_runtime_app';
 EXECUTE 'GRANT SELECT ON TABLE sw_people.person_movement_event TO saltwater_runtime_app';
 EXECUTE 'REVOKE ALL ON FUNCTION sw_people.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text) FROM saltwater_runtime_app';
 EXECUTE 'GRANT EXECUTE ON FUNCTION sw_people.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text) TO saltwater_runtime_app';
END
$bp03_runtime_movement_acl$;
COMMIT;

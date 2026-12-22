-- BP03 migration 0001: narrow SW-UNS person identity verifier.
-- BP03 retains person row-lock authority; BP01 receives EXECUTE only.
BEGIN;

SET LOCAL ROLE sw_people_owner;

DO $preflight$
BEGIN
  IF to_regrole('sw_names_owner') IS NULL THEN
    RAISE EXCEPTION 'sw_names_owner must exist before installing the BP03 SW-UNS adapter';
  END IF;
  IF (SELECT nspowner FROM pg_namespace WHERE nspname='sw_people')
       <> (SELECT oid FROM pg_roles WHERE rolname='sw_people_owner') THEN
    RAISE EXCEPTION 'sw_people schema is not owned by sw_people_owner';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_people.assert_sw_uns_person_exists(p_person_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_people
AS $fn$
BEGIN
  IF p_person_id IS NULL THEN
    RAISE EXCEPTION 'BP03 SW-UNS person identity must be a numeric person ID'
      USING ERRCODE='22023';
  END IF;

  PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP03 person does not exist: person ID %',p_person_id
      USING ERRCODE='23503';
  END IF;
END
$fn$;

REVOKE ALL ON FUNCTION sw_people.assert_sw_uns_person_exists(bigint)
  FROM PUBLIC,sw_game_readonly,sw_game_command,sw_schema_verifier;
GRANT USAGE ON SCHEMA sw_people TO sw_names_owner;
GRANT EXECUTE ON FUNCTION sw_people.assert_sw_uns_person_exists(bigint)
  TO sw_names_owner;

RESET ROLE;
COMMIT;

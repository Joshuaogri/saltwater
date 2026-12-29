-- BP03 owner migration: discontinue the legacy 10,000-person population ceiling.
-- The 2026-12-17 approved policy permits population growth beyond 10,000.
-- Preserve distinct-person accounting and reject negative counter values.

BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_people_owner;

ALTER TABLE sw_people.population_counter
  DROP CONSTRAINT IF EXISTS population_counter_living_included_check;

ALTER TABLE sw_people.population_counter
  ADD CONSTRAINT population_counter_living_included_nonnegative
  CHECK (living_included >= 0);

DROP TRIGGER IF EXISTS population_cap_guard ON sw_people.population_state;
DROP FUNCTION IF EXISTS sw_people.enforce_population_cap();

CREATE FUNCTION sw_people.enforce_population_counter_nonnegative() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people AS $fn$
DECLARE
  current_count integer;
  old_count integer:=0;
  new_count integer:=0;
  adjusted_count integer;
BEGIN
  SELECT living_included INTO current_count
  FROM sw_people.population_counter
  WHERE singleton=1
  FOR UPDATE;

  IF NOT FOUND OR current_count IS NULL THEN
    RAISE EXCEPTION 'population counter singleton is missing';
  END IF;

  IF TG_OP='UPDATE' AND OLD.life_status=1
    AND (OLD.usual_resident OR OLD.physically_present OR OLD.active_police_service) THEN
    old_count:=1;
  END IF;
  IF NEW.life_status=1
    AND (NEW.usual_resident OR NEW.physically_present OR NEW.active_police_service) THEN
    new_count:=1;
  END IF;

  adjusted_count:=current_count-old_count+new_count;
  IF adjusted_count<0 THEN
    RAISE EXCEPTION 'population counter would become negative';
  END IF;

  UPDATE sw_people.population_counter
    SET living_included=adjusted_count
    WHERE singleton=1;
  RETURN NEW;
END
$fn$;

CREATE TRIGGER population_counter_nonnegative_guard
BEFORE INSERT OR UPDATE OF life_status,scope_status,usual_resident,physically_present,active_police_service
ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.enforce_population_counter_nonnegative();

COMMENT ON TABLE sw_people.population_counter IS
  'BP03 locked projection of distinct living included people; overlapping qualifications count once; population is uncapped.';
COMMENT ON CONSTRAINT population_counter_living_included_nonnegative
  ON sw_people.population_counter IS
  'Population counter is nonnegative; the approved Saltwater policy has no hard population ceiling.';

RESET ROLE;
COMMIT;

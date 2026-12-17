-- BP03: remove the obsolete 10,000-person population ceiling.
-- Forward-only migration; historical migrations remain immutable.
BEGIN;

ALTER TABLE sw_people.population_counter
  DROP CONSTRAINT IF EXISTS population_counter_living_included_check;
ALTER TABLE sw_people.population_counter
  ADD CONSTRAINT population_counter_living_included_nonnegative
  CHECK (living_included >= 0);

CREATE OR REPLACE FUNCTION sw_people.enforce_population_cap()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people AS $$
DECLARE
  current_count integer;
  old_count integer := 0;
  new_count integer := 0;
  adjusted_count integer;
BEGIN
  -- Retain the single-row lock: concurrent admissions update the counter serially.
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
$$;

COMMENT ON FUNCTION sw_people.enforce_population_cap() IS
  'Uncapped distinct living-person counter guard; serializes admissions and prevents negative counts.';

CREATE OR REPLACE VIEW sw_people.population_reconciliation AS
SELECT
 pc.living_included::integer AS counter_total,
 ps.total_living_countable::integer AS ledger_total,
 (pc.living_included-ps.total_living_countable)::integer AS difference,
 true AS within_cap, -- compatibility column; Saltwater population is uncapped.
 (pc.living_included=ps.total_living_countable
  AND pc.living_included>=0) AS reconciled
FROM sw_people.population_counter pc
CROSS JOIN sw_people.population_summary ps
WHERE pc.singleton=1;

COMMIT;

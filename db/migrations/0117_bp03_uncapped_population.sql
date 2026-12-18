-- Saltwater migration 0117: replace population accounting while preserving the 10,000 hard cap.
-- Historical filename retained for migration-version continuity; this migration does NOT uncap Saltwater.
-- Historical migrations 0001, 0041 and 0049 remain immutable.
BEGIN;

DO $cap_preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.world_config
    WHERE world_id=1 AND living_population_limit=10000
  ) THEN
    RAISE EXCEPTION 'Saltwater hard population ceiling must remain exactly 10,000';
  END IF;
END
$cap_preflight$;

-- Keep an explicit database-level hard cap on the legacy counter during transfer.
ALTER TABLE sw_people.population_counter
  DROP CONSTRAINT IF EXISTS population_counter_living_included_check;
ALTER TABLE sw_people.population_counter
  ADD CONSTRAINT population_counter_living_included_hard_cap_check
  CHECK (living_included BETWEEN 0 AND 10000);

-- Replace the old cap-only trigger with one serialized accounting writer that also enforces the same cap.
DROP TRIGGER IF EXISTS population_cap_guard ON sw_people.population_state;
DROP TRIGGER IF EXISTS population_accounting_guard ON sw_people.population_state;
DROP FUNCTION IF EXISTS sw_people.enforce_population_cap();

CREATE OR REPLACE FUNCTION sw_people.maintain_population_counter()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people AS $$
DECLARE
  population_limit integer;
  current_count integer;
  old_count integer:=0;
  new_count integer:=0;
  adjusted_count integer;
BEGIN
  SELECT living_population_limit INTO population_limit
  FROM sw_core.world_config WHERE world_id=1;
  IF NOT FOUND OR population_limit IS DISTINCT FROM 10000 THEN
    RAISE EXCEPTION 'Saltwater hard population ceiling must remain exactly 10,000';
  END IF;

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
  IF adjusted_count<0 OR adjusted_count>population_limit THEN
    RAISE EXCEPTION 'population count % would violate Saltwater hard limit %',
      adjusted_count,population_limit;
  END IF;

  UPDATE sw_people.population_counter
  SET living_included=adjusted_count
  WHERE singleton=1;
  RETURN NEW;
END
$$;

CREATE TRIGGER population_accounting_guard
BEFORE INSERT OR UPDATE OF life_status,scope_status,usual_resident,physically_present,active_police_service
ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.maintain_population_counter();

REVOKE ALL ON FUNCTION sw_people.maintain_population_counter()
  FROM PUBLIC,sw_game_command,sw_game_readonly;

COMMENT ON COLUMN sw_core.world_config.living_population_limit IS
  'Saltwater hard population ceiling: exactly 10,000. Opening population is a separate seed target.';

-- Preserve the legacy view column name while continuing to report the actual hard ceiling.
DO $view_compat$
BEGIN
  IF to_regclass('sw_people.population_reconciliation') IS NOT NULL THEN
    EXECUTE $view$
      CREATE OR REPLACE VIEW sw_people.population_reconciliation AS
      SELECT
        pc.living_included::integer AS counter_total,
        ps.total_living_countable::integer AS ledger_total,
        (pc.living_included-ps.total_living_countable)::integer AS difference,
        (pc.living_included BETWEEN 0 AND wc.living_population_limit) AS within_cap,
        (pc.living_included=ps.total_living_countable
          AND pc.living_included BETWEEN 0 AND wc.living_population_limit) AS reconciled
      FROM sw_people.population_counter pc
      CROSS JOIN sw_people.population_summary ps
      CROSS JOIN sw_core.world_config wc
      WHERE pc.singleton=1 AND wc.world_id=1
    $view$;
    EXECUTE $comment$
      COMMENT ON COLUMN sw_people.population_reconciliation.within_cap IS
      'True only while the living population counter remains within Saltwater''s hard 10,000-person ceiling.'
    $comment$;
  END IF;
END
$view_compat$;

-- Existing world-provisioning checks for the 10,000-person ceiling are intentionally retained.

COMMIT;

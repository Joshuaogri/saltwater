-- Saltwater migration 0117: remove the obsolete population ceiling.
-- Historical migrations 0001, 0041 and 0049 remain immutable.
-- The opening BP03 target remains 9,000 residents; it is not a population limit.
BEGIN;

ALTER TABLE sw_core.world_config
  ALTER COLUMN living_population_limit DROP DEFAULT,
  ALTER COLUMN living_population_limit DROP NOT NULL,
  DROP CONSTRAINT IF EXISTS world_config_living_population_limit_check;
UPDATE sw_core.world_config SET living_population_limit=NULL WHERE world_id=1;
COMMENT ON COLUMN sw_core.world_config.living_population_limit IS
  'NULL means Saltwater has no population ceiling; opening population is a separate seed target.';

ALTER TABLE sw_people.population_counter
  DROP CONSTRAINT IF EXISTS population_counter_living_included_check;
ALTER TABLE sw_people.population_counter
  ADD CONSTRAINT population_counter_living_included_nonnegative_check
  CHECK (living_included >= 0);

DROP TRIGGER IF EXISTS population_cap_guard ON sw_people.population_state;
DROP TRIGGER IF EXISTS population_accounting_guard ON sw_people.population_state;
DROP FUNCTION IF EXISTS sw_people.enforce_population_cap();

CREATE OR REPLACE FUNCTION sw_people.maintain_population_counter()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people AS $$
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
$$;

CREATE TRIGGER population_accounting_guard
BEFORE INSERT OR UPDATE OF life_status,scope_status,usual_resident,physically_present,active_police_service
ON sw_people.population_state
FOR EACH ROW EXECUTE FUNCTION sw_people.maintain_population_counter();

REVOKE ALL ON FUNCTION sw_people.maintain_population_counter()
  FROM PUBLIC,sw_game_command,sw_game_readonly;

-- Preserve the legacy view column name for callers without retaining an upper limit.
DO $view_compat$
BEGIN
  IF to_regclass('sw_people.population_reconciliation') IS NOT NULL THEN
    EXECUTE $view$
      CREATE OR REPLACE VIEW sw_people.population_reconciliation AS
      SELECT
        pc.living_included::integer AS counter_total,
        ps.total_living_countable::integer AS ledger_total,
        (pc.living_included-ps.total_living_countable)::integer AS difference,
        (pc.living_included >= 0) AS within_cap,
        (pc.living_included=ps.total_living_countable AND pc.living_included >= 0) AS reconciled
      FROM sw_people.population_counter pc
      CROSS JOIN sw_people.population_summary ps
      WHERE pc.singleton=1
    $view$;
    EXECUTE $comment$
      COMMENT ON COLUMN sw_people.population_reconciliation.within_cap IS
      'Legacy compatibility field; no upper population limit remains. This now reports only a nonnegative counter.'
    $comment$;
  END IF;
END
$view_compat$;

-- Remove the equivalent ceiling from any already-provisioned metadata table.
DO $provisioning_compat$
DECLARE r record;
BEGIN
  IF to_regclass('sw_ops.world_provisioning_batch') IS NOT NULL THEN
    FOR r IN
      SELECT conname
      FROM pg_constraint
      WHERE conrelid='sw_ops.world_provisioning_batch'::regclass
        AND contype='c'
        AND pg_get_constraintdef(oid) ILIKE '%expected_living_people%10000%'
    LOOP
      EXECUTE format('ALTER TABLE sw_ops.world_provisioning_batch DROP CONSTRAINT %I',r.conname);
    END LOOP;
  END IF;
END
$provisioning_compat$;

COMMIT;

-- BP03 production baseline preflight (READ ONLY).
-- Run against the intended Neon production branch before preparing any repair.
-- This script does not create/alter objects, write migration rows, or import residents.
-- A PASS here is necessary, not sufficient, for a separately reviewed repair.

WITH checks(check_name, passed, observed, required) AS (
  SELECT 'target_database', current_database() = 'neondb',
         current_database(), 'neondb'
  UNION ALL
  SELECT 'game_command_role', EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command'),
         COALESCE((SELECT 'present, NOINHERIT='||rolinherit::text FROM pg_roles WHERE rolname='sw_game_command'),'missing'),
         'present'
  UNION ALL
  SELECT 'game_readonly_role', EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly'),
         COALESCE((SELECT 'present, NOINHERIT='||rolinherit::text FROM pg_roles WHERE rolname='sw_game_readonly'),'missing'),
         'present'
  UNION ALL
  SELECT 'runtime_state_singleton', to_regclass('sw_runtime.state') IS NOT NULL,
         COALESCE(to_regclass('sw_runtime.state')::text,'missing'), 'present'
  UNION ALL
  SELECT 'person_table', to_regclass('sw_people.person') IS NOT NULL,
         COALESCE(to_regclass('sw_people.person')::text,'missing'), 'present'
  UNION ALL
  SELECT 'population_state', to_regclass('sw_people.population_state') IS NOT NULL,
         COALESCE(to_regclass('sw_people.population_state')::text,'missing'), 'present'
  UNION ALL
  SELECT 'population_counter', to_regclass('sw_people.population_counter') IS NOT NULL,
         COALESCE(to_regclass('sw_people.population_counter')::text,'missing'), 'present'
  UNION ALL
  SELECT 'bp02_address', to_regclass('sw_geo.bp02_address') IS NOT NULL,
         COALESCE(to_regclass('sw_geo.bp02_address')::text,'missing'), 'present'
  UNION ALL
  SELECT 'bp02_address_source_id_text', EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema='sw_geo' AND table_name='bp02_address'
             AND column_name='source_id' AND data_type='text'),
         COALESCE((SELECT data_type FROM information_schema.columns
           WHERE table_schema='sw_geo' AND table_name='bp02_address' AND column_name='source_id'),'missing'),
         'text'
  UNION ALL
  SELECT 'bp02_address_operational_status', EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema='sw_geo' AND table_name='bp02_address'
             AND column_name='operational_status'),
         COALESCE((SELECT data_type FROM information_schema.columns
           WHERE table_schema='sw_geo' AND table_name='bp02_address' AND column_name='operational_status'),'missing'),
         'column present'
  UNION ALL
  SELECT 'qualification_writer', EXISTS (
           SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='sw_people' AND p.proname='set_population_qualifications'),
         COALESCE((SELECT 'present ('||count(*)||' overload(s))' FROM pg_proc p
           JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='sw_people' AND p.proname='set_population_qualifications'),'missing'),
         'present'
  UNION ALL
  SELECT 'population_state_changed_event', EXISTS (
           SELECT 1 FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'),
         COALESCE((SELECT event_type_id::text FROM sw_core.event_type
           WHERE event_code='POPULATION_STATE_CHANGED' LIMIT 1),'missing'),
         'present'
  UNION ALL
  SELECT 'person_residence_table_absent', to_regclass('sw_people.person_residence') IS NULL,
         CASE WHEN to_regclass('sw_people.person_residence') IS NULL THEN 'absent' ELSE 'already present' END,
         'absent before applying 0050'
  UNION ALL
  SELECT 'person_residence_history_absent', to_regclass('sw_people.person_residence_history') IS NULL,
         CASE WHEN to_regclass('sw_people.person_residence_history') IS NULL THEN 'absent' ELSE 'already present' END,
         'absent before applying 0050'
  UNION ALL
  SELECT 'population_cap_guard_present', EXISTS (
           SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
           JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='sw_people' AND c.relname='population_state'
             AND t.tgname='population_cap_guard' AND NOT t.tgisinternal),
         CASE WHEN EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
           JOIN pg_namespace n ON n.oid=c.relnamespace
           WHERE n.nspname='sw_people' AND c.relname='population_state'
             AND t.tgname='population_cap_guard' AND NOT t.tgisinternal)
           THEN 'present' ELSE 'absent' END,
         'present before applying 0117'
  UNION ALL
  SELECT 'population_limit_10000', EXISTS (
           SELECT 1 FROM information_schema.columns
           WHERE table_schema='sw_core' AND table_name='world_config'
             AND column_name='living_population_limit' AND is_nullable='NO'),
         COALESCE((SELECT column_default FROM information_schema.columns
           WHERE table_schema='sw_core' AND table_name='world_config'
             AND column_name='living_population_limit'),'no column/default'),
         'legacy cap column exists before applying 0117'
  UNION ALL
  SELECT 'main_migration_ledger', to_regclass('sw_ops.schema_migration') IS NOT NULL,
         COALESCE(to_regclass('sw_ops.schema_migration')::text,'missing'),
         'present; reconcile recorded history before any baseline adoption'
  UNION ALL
  SELECT 'population_empty', COALESCE((SELECT count(*)=0 FROM sw_people.person),false),
         COALESCE((SELECT count(*)::text FROM sw_people.person),'unavailable'),
         '0 before canonical import'
  UNION ALL
  SELECT 'residence_empty_or_absent',
         to_regclass('sw_people.person_residence') IS NULL
         OR COALESCE((SELECT count(*)=0 FROM sw_people.person_residence),false),
         CASE WHEN to_regclass('sw_people.person_residence') IS NULL THEN 'table absent'
              ELSE (SELECT count(*)::text FROM sw_people.person_residence) END,
         '0 before canonical import'
)
SELECT check_name,
       CASE WHEN passed THEN 'PASS' ELSE 'BLOCK' END AS result,
       observed,
       required
FROM checks
ORDER BY CASE WHEN passed THEN 1 ELSE 0 END, check_name;

-- Separate ledger evidence: inspect only; never stamp or rewrite migration history.
SELECT version, name, checksum, fingerprint
FROM sw_ops.schema_migration
ORDER BY version;

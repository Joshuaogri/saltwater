-- BP03 production cutover baseline inspection.
-- SELECT-only: run inside a transaction with default_transaction_read_only=on.
-- This file records live evidence; object presence never proves migration application.

SELECT 'schema_and_runtime' AS section,
       jsonb_build_object(
         'database', current_database(),
         'server_version', current_setting('server_version'),
         'transaction_read_only', current_setting('transaction_read_only'),
         'legacy_sw_people_present', to_regnamespace('sw_people') IS NOT NULL,
         'canonical_sw_bp03_present', to_regnamespace('sw_bp03') IS NOT NULL,
         'runtime', (SELECT to_jsonb(s) FROM sw_runtime.state s WHERE singleton=true)
       ) AS details;

SELECT 'migration_ledger' AS section,
       jsonb_build_object(
         'version', version,
         'migration_name', migration_name,
         'checksum_sha256', checksum_sha256,
         'schema_fingerprint_sha256', schema_fingerprint_sha256,
         'applied_at', applied_at
       ) AS details
FROM sw_ops.schema_migration
ORDER BY version;

SELECT 'legacy_bp03_table_counts' AS section,
       jsonb_build_object(
         'person', (SELECT count(*) FROM sw_people.person),
         'population_state', (SELECT count(*) FROM sw_people.population_state),
         'population_counter', (SELECT count(*) FROM sw_people.population_counter),
         'population_history', (SELECT count(*) FROM sw_people.population_history),
         'population_qualification_history', (SELECT count(*) FROM sw_people.population_qualification_history),
         'person_residence', (SELECT count(*) FROM sw_people.person_residence),
         'person_residence_history', (SELECT count(*) FROM sw_people.person_residence_history),
         'person_simulation_state', (SELECT count(*) FROM sw_people.person_simulation_state),
         'person_simulation_history', (SELECT count(*) FROM sw_people.person_simulation_history),
         'person_routine', (SELECT count(*) FROM sw_people.person_routine),
         'person_movement_event', (SELECT count(*) FROM sw_people.person_movement_event),
         'person_relevance_promotion', (SELECT count(*) FROM sw_people.person_relevance_promotion),
         'profile_history', (SELECT count(*) FROM sw_people.profile_history),
         'residence', (SELECT count(*) FROM sw_people.residence)
       ) AS details;

SELECT 'legacy_bp03_foreign_keys' AS section,
       jsonb_build_object(
         'source_schema', source_ns.nspname,
         'source_table', source_table.relname,
         'constraint_name', con.conname,
         'definition', pg_get_constraintdef(con.oid)
       ) AS details
FROM pg_constraint con
JOIN pg_class target_table ON target_table.oid=con.confrelid
JOIN pg_namespace target_ns ON target_ns.oid=target_table.relnamespace
JOIN pg_class source_table ON source_table.oid=con.conrelid
JOIN pg_namespace source_ns ON source_ns.oid=source_table.relnamespace
WHERE con.contype='f' AND target_ns.nspname='sw_people'
ORDER BY source_ns.nspname,source_table.relname,con.conname;

SELECT 'external_functions_referencing_legacy_bp03' AS section,
       jsonb_build_object(
         'schema', n.nspname,
         'function', p.proname,
         'arguments', pg_get_function_identity_arguments(p.oid),
         'definition', pg_get_functiondef(p.oid)
       ) AS details
FROM pg_proc p
JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname<>'sw_people' AND p.prokind IN ('f','p')
  AND (p.prosrc ILIKE '%sw_people.%' OR pg_get_functiondef(p.oid) ILIKE '%sw_people.%')
ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid);

SELECT 'views_referencing_legacy_bp03' AS section,
       jsonb_build_object(
         'view_schema', view_ns.nspname,
         'view_name', view_rel.relname,
         'referenced_relation', format('%I.%I',target_ns.nspname,target_rel.relname)
       ) AS details
FROM pg_depend d
JOIN pg_rewrite rw ON d.classid='pg_rewrite'::regclass AND d.objid=rw.oid
JOIN pg_class view_rel ON view_rel.oid=rw.ev_class
JOIN pg_namespace view_ns ON view_ns.oid=view_rel.relnamespace
JOIN pg_class target_rel ON target_rel.oid=d.refobjid
JOIN pg_namespace target_ns ON target_ns.oid=target_rel.relnamespace
WHERE target_ns.nspname='sw_people' AND view_ns.nspname<>'sw_people'
ORDER BY view_ns.nspname,view_rel.relname,target_rel.relname;

SELECT 'legacy_bp03_triggers' AS section,
       jsonb_build_object(
         'table', c.relname,
         'trigger', t.tgname,
         'definition', pg_get_triggerdef(t.oid,true)
       ) AS details
FROM pg_trigger t
JOIN pg_class c ON c.oid=t.tgrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='sw_people' AND NOT t.tgisinternal
ORDER BY c.relname,t.tgname;

SELECT 'legacy_bp03_row_security' AS section,
       jsonb_build_object(
         'table', tablename,
         'policy', policyname,
         'command', cmd,
         'roles', roles,
         'using', qual,
         'with_check', with_check
       ) AS details
FROM pg_policies
WHERE schemaname='sw_people'
ORDER BY tablename,policyname;

SELECT 'legacy_bp03_table_grants' AS section,
       jsonb_build_object(
         'grantee', grantee,
         'privilege', privilege_type,
         'table_count', count(*)
       ) AS details
FROM information_schema.role_table_grants
WHERE table_schema='sw_people'
GROUP BY grantee,privilege_type
ORDER BY grantee,privilege_type;

SELECT 'legacy_bp03_column_grants' AS section,
       jsonb_build_object(
         'grantee', grantee,
         'privilege', privilege_type,
         'column_count', count(*)
       ) AS details
FROM information_schema.column_privileges
WHERE table_schema='sw_people'
GROUP BY grantee,privilege_type
ORDER BY grantee,privilege_type;

SELECT 'legacy_population_cap' AS section,
       jsonb_build_object(
         'world_config_limit', (SELECT living_population_limit FROM sw_core.world_config LIMIT 1),
         'population_counter_constraints', (
           SELECT jsonb_agg(pg_get_constraintdef(oid))
           FROM pg_constraint WHERE conrelid='sw_people.population_counter'::regclass
         ),
         'population_counter_triggers', (
           SELECT jsonb_agg(pg_get_triggerdef(t.oid,true))
           FROM pg_trigger t
           WHERE t.tgrelid='sw_people.population_counter'::regclass AND NOT t.tgisinternal
         ),
         'population_cap_function_present', to_regprocedure('sw_people.enforce_population_cap()') IS NOT NULL
       ) AS details;

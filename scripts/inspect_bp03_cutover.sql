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
         'canonical_population_counter_hard_cap_present', EXISTS(
           SELECT 1 FROM pg_constraint
           WHERE conrelid=to_regclass('sw_bp03.population_counter')
             AND contype='c' AND pg_get_constraintdef(oid) ILIKE '%10000%'
         ),
         'runtime', (SELECT to_jsonb(s) FROM sw_runtime.state s WHERE singleton=1)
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

SELECT 'external_triggers_using_legacy_functions' AS section,
       jsonb_build_object(
         'table_schema', rel_ns.nspname,
         'table', rel.relname,
         'trigger', t.tgname,
         'function_schema', fn_ns.nspname,
         'function', fn.proname
       ) AS details
FROM pg_trigger t
JOIN pg_class rel ON rel.oid=t.tgrelid
JOIN pg_namespace rel_ns ON rel_ns.oid=rel.relnamespace
JOIN pg_proc fn ON fn.oid=t.tgfoid
JOIN pg_namespace fn_ns ON fn_ns.oid=fn.pronamespace
WHERE NOT t.tgisinternal AND rel_ns.nspname<>'sw_people' AND fn_ns.nspname='sw_people'
ORDER BY rel_ns.nspname,rel.relname,t.tgname;

SELECT 'external_policy_references' AS section,
       jsonb_build_object('schema',schemaname,'table',tablename,'policy',policyname,
         'qual',qual,'with_check',with_check) AS details
FROM pg_policies
WHERE schemaname<>'sw_people'
  AND (COALESCE(qual,'') ILIKE '%sw_people.%'
       OR COALESCE(with_check,'') ILIKE '%sw_people.%')
ORDER BY schemaname,tablename,policyname;

SELECT 'external_column_defaults' AS section,
       jsonb_build_object('schema',n.nspname,'table',c.relname,'column',a.attname,
         'expression',pg_get_expr(d.adbin,d.adrelid)) AS details
FROM pg_attrdef d
JOIN pg_class c ON c.oid=d.adrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_attribute a ON a.attrelid=c.oid AND a.attnum=d.adnum
WHERE n.nspname<>'sw_people' AND pg_get_expr(d.adbin,d.adrelid) ILIKE '%sw_people.%'
ORDER BY n.nspname,c.relname,a.attname;

SELECT 'external_non_fk_constraints' AS section,
       jsonb_build_object('schema',n.nspname,'table',c.relname,'constraint',con.conname,
         'definition',pg_get_constraintdef(con.oid,true)) AS details
FROM pg_constraint con
JOIN pg_class c ON c.oid=con.conrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname<>'sw_people' AND con.contype<>'f'
  AND pg_get_constraintdef(con.oid,true) ILIKE '%sw_people.%'
ORDER BY n.nspname,c.relname,con.conname;

SELECT 'external_index_expressions' AS section,
       jsonb_build_object('schema',schemaname,'table',tablename,'index',indexname,
         'definition',indexdef) AS details
FROM pg_indexes
WHERE schemaname<>'sw_people' AND indexdef ILIKE '%sw_people.%'
ORDER BY schemaname,tablename,indexname;

SELECT 'external_columns_using_legacy_types' AS section,
       jsonb_build_object('schema',rel_ns.nspname,'table',rel.relname,'column',a.attname,
         'type',format_type(a.atttypid,a.atttypmod)) AS details
FROM pg_attribute a
JOIN pg_class rel ON rel.oid=a.attrelid
JOIN pg_namespace rel_ns ON rel_ns.oid=rel.relnamespace
JOIN pg_type typ ON typ.oid=a.atttypid
JOIN pg_namespace type_ns ON type_ns.oid=typ.typnamespace
WHERE rel_ns.nspname<>'sw_people' AND type_ns.nspname='sw_people'
  AND a.attnum>0 AND NOT a.attisdropped
ORDER BY rel_ns.nspname,rel.relname,a.attname;

SELECT 'external_routine_signatures_using_legacy_types' AS section,
       jsonb_build_object('schema',fn_ns.nspname,'function',p.proname,
         'arguments',pg_get_function_identity_arguments(p.oid),
         'return_type',format_type(p.prorettype,NULL)) AS details
FROM pg_proc p
JOIN pg_namespace fn_ns ON fn_ns.oid=p.pronamespace
LEFT JOIN LATERAL unnest(p.proargtypes::oid[]) arg(type_oid) ON true
LEFT JOIN pg_type arg_type ON arg_type.oid=arg.type_oid
LEFT JOIN pg_namespace arg_ns ON arg_ns.oid=arg_type.typnamespace
JOIN pg_type return_type ON return_type.oid=p.prorettype
JOIN pg_namespace return_ns ON return_ns.oid=return_type.typnamespace
WHERE fn_ns.nspname<>'sw_people'
  AND (arg_ns.nspname='sw_people' OR return_ns.nspname='sw_people')
ORDER BY fn_ns.nspname,p.proname;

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
         'world_config_limit', (SELECT living_population_limit FROM sw_core.world_config WHERE world_id=1),
         'world_config_cap_constraint_present', EXISTS(
           SELECT 1 FROM pg_constraint
           WHERE conrelid='sw_core.world_config'::regclass
             AND conname='world_config_living_population_limit_check'
         ),
         'population_counter_constraints', (
           SELECT jsonb_agg(pg_get_constraintdef(oid))
           FROM pg_constraint WHERE conrelid='sw_people.population_counter'::regclass
         ),
         'population_state_triggers', (
           SELECT jsonb_agg(pg_get_triggerdef(t.oid,true))
           FROM pg_trigger t
           WHERE t.tgrelid='sw_people.population_state'::regclass AND NOT t.tgisinternal
         ),
         'population_cap_trigger_present', EXISTS (
           SELECT 1 FROM pg_trigger t
           WHERE t.tgrelid='sw_people.population_state'::regclass
             AND t.tgname='population_cap_guard' AND NOT t.tgisinternal
         ),
         'population_cap_function_present', to_regprocedure('sw_people.enforce_population_cap()') IS NOT NULL
       ) AS details;

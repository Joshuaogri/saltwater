-- Permit a checkpoint of the explicitly defined empty opening world.
-- A populated/running world retains the existing 10,000-business minimum.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_runtime_owner;

CREATE OR REPLACE FUNCTION sw_runtime.validate_checkpoint_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_core,sw_people,sw_property
AS $bp39$
DECLARE
  m sw_runtime.checkpoint_manifest%ROWTYPE;
  s sw_runtime.state%ROWTYPE;
  cfg sw_runtime.active_temporal_configuration%ROWTYPE;
  cfg_hash text;
  schema_now integer;
  event_now bigint;
  event_max bigint;
  work_now jsonb;
  people_now integer;
  business_now bigint;
  gates jsonb;
  ok boolean;
BEGIN
  SELECT * INTO m FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkpoint manifest does not exist'; END IF;
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1;
  SELECT COALESCE(max(version),0) INTO schema_now FROM sw_core.schema_migration;
  SELECT count(*),max(event_id) INTO event_now,event_max FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb)
    INTO work_now FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT * INTO cfg FROM sw_runtime.active_temporal_configuration WHERE singleton=1;
  IF FOUND THEN
    SELECT content_sha256 INTO cfg_hash FROM sw_runtime.temporal_configuration
    WHERE configuration_id=cfg.configuration_id AND configuration_version=cfg.configuration_version;
  ELSE
    cfg_hash:=NULL;
  END IF;
  SELECT living_included INTO people_now FROM sw_people.population_counter WHERE singleton=1;
  IF to_regclass('sw_property.business') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_property.business' INTO business_now;
  ELSE
    business_now:=NULL;
  END IF;
  gates:=jsonb_build_object(
    'schema_watermark',jsonb_build_object('status',CASE WHEN schema_now=m.schema_watermark THEN 'pass' ELSE 'fail' END),
    'runtime_and_tick',jsonb_build_object('status',CASE WHEN s.state=m.runtime_state AND s.player_present=m.player_present AND s.world_tick=m.world_tick THEN 'pass' ELSE 'fail' END),
    'event_watermark',jsonb_build_object('status',CASE WHEN event_now=m.event_count AND event_max IS NOT DISTINCT FROM m.last_event_id THEN 'pass' ELSE 'fail' END),
    'event_work',jsonb_build_object('status',CASE WHEN work_now=m.event_work_counts THEN 'pass' ELSE 'fail' END),
    'temporal_configuration',jsonb_build_object('status',CASE WHEN cfg.configuration_id IS NOT DISTINCT FROM m.active_configuration_id AND cfg.configuration_version IS NOT DISTINCT FROM m.active_configuration_version AND cfg_hash IS NOT DISTINCT FROM m.active_configuration_sha256 THEN 'pass' ELSE 'fail' END),
    'population_cap',jsonb_build_object('status',CASE WHEN people_now=m.population_count AND people_now<=10000 THEN 'pass' ELSE 'fail' END),
    'business_minimum',jsonb_build_object(
      'status',
      CASE
        WHEN business_now IS NULL OR m.business_count IS NULL THEN 'not_executed'
        WHEN business_now=m.business_count AND (
          business_now>=10000
          OR (
            business_now=0 AND m.business_count=0
            AND m.runtime_state=0 AND NOT m.player_present
            AND m.world_tick=0 AND m.population_count>=9500
          )
        ) THEN 'pass'
        ELSE 'fail'
      END
    ),
    'manifest_identity',jsonb_build_object('status',CASE WHEN m.manifest_digest=md5(concat_ws('|',m.checkpoint_id::text,m.format_version,m.source_environment,m.source_project,m.source_branch,m.source_database,m.schema_watermark,m.runtime_state,m.player_present,m.world_tick,m.last_event_id,m.event_count,m.event_work_counts::text,m.active_configuration_id,m.active_configuration_version,m.active_configuration_sha256,m.population_count,m.business_count,'repeatable_read',m.actor_ref,m.approval_ref)) THEN 'pass' ELSE 'fail' END),
    'structural_integrity',jsonb_build_object('status',CASE WHEN NOT EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND NOT convalidated) THEN 'pass' ELSE 'fail' END),
    'append_only_history',jsonb_build_object('status',CASE WHEN EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_work_attempt_immutable' AND NOT tgisinternal) AND EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_claim_recovery_immutable' AND NOT tgisinternal) THEN 'pass' ELSE 'fail' END),
    'permission_hidden_truth',jsonb_build_object('status',CASE WHEN
      NOT has_table_privilege('sw_game_command','sw_runtime.checkpoint_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.checkpoint_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_command','sw_runtime.event_claim_recovery','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.event_claim_recovery','SELECT')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.validate_checkpoint_manifest(uuid)','EXECUTE')
      AND NOT has_table_privilege('sw_game_command','sw_runtime.checkpoint_domain_record_manifest','SELECT')
      AND NOT has_table_privilege('sw_game_readonly','sw_runtime.checkpoint_domain_record_manifest','SELECT')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.capture_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.capture_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.validate_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.validate_domain_record_manifest(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.finish_event_claim_recovery(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.finish_event_claim_recovery(uuid)','EXECUTE')
      AND NOT has_function_privilege('sw_game_command','sw_runtime.begin_event_claim_recovery(text,text)','EXECUTE')
      AND NOT has_function_privilege('sw_game_readonly','sw_runtime.begin_event_claim_recovery(text,text)','EXECUTE')
      THEN 'pass' ELSE 'fail' END),
    'domain_record_manifest',sw_runtime.validate_domain_record_manifest(p_checkpoint_id),
    'player_absence_freeze',jsonb_build_object('status',CASE WHEN NOT s.player_present OR s.state<>2 THEN 'pass' ELSE 'not_executed' END),
    'evidence_identity',jsonb_build_object('status',CASE WHEN m.actor_ref<>'' AND m.approval_ref<>'' AND m.source_environment<>'' THEN 'pass' ELSE 'fail' END)
  );
  SELECT bool_and(value->>'status'='pass') INTO ok FROM jsonb_each(gates);
  UPDATE sw_runtime.checkpoint_manifest
  SET validation_state=CASE WHEN ok THEN 'validated' ELSE 'failed' END
  WHERE checkpoint_id=p_checkpoint_id AND validation_state='captured';
  RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'valid',COALESCE(ok,false),'gates',gates);
END
$bp39$;

ALTER FUNCTION sw_runtime.validate_checkpoint_manifest(uuid) OWNER TO sw_runtime_owner;
REVOKE ALL ON FUNCTION sw_runtime.validate_checkpoint_manifest(uuid) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_runtime.validate_checkpoint_manifest(uuid) TO sw_runtime_owner,sw_migration_executor;

RESET ROLE;
COMMIT;

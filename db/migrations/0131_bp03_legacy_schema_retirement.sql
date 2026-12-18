-- Saltwater migration 0131: retire the legacy sw_people schema after verified BP03 cutover.
-- DESTRUCTIVE. Production requires explicit setting saltwater.allow_legacy_bp03_retirement=true
-- and an independently approved migration/cutover window. Never run on production without that approval.
BEGIN;

CREATE OR REPLACE FUNCTION sw_names.guard_reservation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_bp03,sw_core
AS $function$
DECLARE v_code text; v_kind smallint;
BEGIN
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  IF NEW.normalized_key <> sw_names.normalize_name(NEW.display_name) THEN
    RAISE EXCEPTION 'normalized key does not match the authoritative normalizer';
  END IF;

  IF NEW.entity_type='GEOGRAPHY' THEN
    PERFORM 1 FROM sw_geo.entity WHERE spatial_id=NEW.entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'geography identity does not exist'; END IF;
  ELSIF NEW.entity_type='PERSON' THEN
    PERFORM 1 FROM sw_bp03.person WHERE person_id=NEW.entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'person identity does not exist'; END IF;
  END IF;

  IF NEW.generation_batch_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_names.generation_batch b
    WHERE b.batch_id=NEW.generation_batch_id
      AND b.normalizer_version=NEW.normalizer_version
      AND ((NEW.entity_type='PERSON' AND b.domain='PERSON')
        OR (NEW.entity_type='GEOGRAPHY' AND b.domain IN ('GEOGRAPHY','ROAD')))
  ) THEN
    RAISE EXCEPTION 'generator manifest domain does not match the owning entity type';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_names.generation_batch_candidate c
    WHERE c.batch_id=NEW.generation_batch_id
      AND c.normalized_key=NEW.normalized_key
      AND c.preflight_xid=pg_current_xact_id()
  ) THEN
    -- Structured source IDs and numbered street addresses are identifiers, not human names.
    IF NOT (NEW.entity_type='GEOGRAPHY'
      AND (NEW.display_name ~ '^SW[A-Z]-' OR NEW.display_name ~ '^[0-9]+[[:space:]]')) THEN
      PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
      IF EXISTS (
        SELECT 1 FROM sw_names.name_reservation r
        WHERE r.normalized_key<>NEW.normalized_key
          AND NOT (r.entity_type='GEOGRAPHY'
            AND (r.display_name ~ '^SW[A-Z]-' OR r.display_name ~ '^[0-9]+[[:space:]]'))
          AND r.normalized_key % NEW.normalized_key
      ) THEN
        RAISE EXCEPTION 'near-duplicate name requires review before reservation';
      END IF;
    END IF;
  END IF;

  IF NEW.name_form='canonical' AND EXISTS (
    SELECT 1 FROM sw_names.name_reservation r
    WHERE r.entity_type=NEW.entity_type AND r.entity_id=NEW.entity_id
      AND r.name_form='canonical'
      AND sw_names.latest_status(r.reservation_id)='active'
  ) THEN
    RAISE EXCEPTION 'a second active canonical name is forbidden; use the transactional reservation function';
  END IF;

  IF NEW.entity_type='GEOGRAPHY' THEN
    SELECT entity_code,kind INTO v_code,v_kind
    FROM sw_geo.entity WHERE spatial_id=NEW.entity_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'geography identity does not exist'; END IF;
    IF NEW.normalized_key='saltwater' THEN
      IF NEW.name_form<>'canonical' OR NEW.display_name<>'Saltwater' THEN
        RAISE EXCEPTION 'Saltwater root exception permits only exact canonical display spelling';
      END IF;
      IF v_code='saltwater-state' AND v_kind=1 THEN
        NEW.namespace_slot:='SOVEREIGN_ROOT';
      ELSIF v_code='saltwater-city' AND v_kind=2 THEN
        NEW.namespace_slot:='PLAYABLE_CITY';
      ELSE
        RAISE EXCEPTION 'Saltwater name is reserved only for the two geographic roots';
      END IF;
    ELSE
      NEW.namespace_slot:='GLOBAL';
    END IF;
  ELSIF NEW.entity_type='PERSON' THEN
    IF NEW.normalized_key='saltwater' THEN
      RAISE EXCEPTION 'Saltwater name is reserved only for the two geographic roots';
    END IF;
    NEW.namespace_slot:='GLOBAL';
  ELSE
    RAISE EXCEPTION 'entity type has no registered naming adapter';
  END IF;
  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION sw_names.reserve_name(p_entity_type text, p_entity_id bigint, p_name_form text, p_display_name text, p_source_ref text, p_actor_ref text, p_reason text, p_effective_tick bigint, p_generation_batch_id bigint DEFAULT NULL::bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_names', 'sw_geo', 'sw_bp03', 'sw_core'
AS $function$
DECLARE
  v_key text;
  v_slot text := 'GLOBAL';
  v_id bigint;
  v_existing sw_names.name_reservation%ROWTYPE;
  v_entity_code text;
BEGIN
  IF p_entity_id IS NULL OR p_entity_id <= 0 OR p_effective_tick IS NULL OR p_effective_tick < 0
     OR p_source_ref IS NULL OR btrim(p_source_ref)=''
     OR p_actor_ref IS NULL OR btrim(p_actor_ref)=''
     OR p_reason IS NULL OR btrim(p_reason)='' THEN
    RAISE EXCEPTION 'entity, provenance, actor, reason and effective tick are required';
  END IF;
  IF p_generation_batch_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM sw_names.generation_batch WHERE batch_id=p_generation_batch_id
  ) THEN
    RAISE EXCEPTION 'generation manifest reference does not exist';
  END IF;
  v_key := sw_names.normalize_name(p_display_name);
  p_entity_type := upper(p_entity_type);
  p_name_form := lower(p_name_form);

  -- Serialize canonical-name changes for one identity. Different names racing
  -- for the same person/place must not leave two active canonical assignments.
  IF p_entity_type='GEOGRAPHY' THEN
    PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'geography identity does not exist'; END IF;
  ELSIF p_entity_type='PERSON' THEN
    PERFORM 1 FROM sw_bp03.person WHERE person_id=p_entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'person identity does not exist'; END IF;
  END IF;

  IF v_key='saltwater' THEN
    IF p_entity_type <> 'GEOGRAPHY' OR p_name_form <> 'canonical' OR p_display_name <> 'Saltwater' THEN
      RAISE EXCEPTION 'Saltwater exception is limited to the exact canonical geographic roots';
    END IF;
    SELECT entity_code INTO v_entity_code FROM sw_geo.entity WHERE spatial_id=p_entity_id;
    IF v_entity_code='saltwater-state' THEN v_slot := 'SOVEREIGN_ROOT';
    ELSIF v_entity_code='saltwater-city' THEN v_slot := 'PLAYABLE_CITY';
    ELSE RAISE EXCEPTION 'Saltwater exception is limited to the approved root pair'; END IF;
  END IF;

  SELECT * INTO v_existing FROM sw_names.name_reservation
    WHERE normalized_key=v_key AND namespace_slot=v_slot;
  IF FOUND THEN
    IF v_existing.entity_type=p_entity_type AND v_existing.entity_id=p_entity_id
       AND v_existing.name_form=p_name_form THEN
      IF sw_names.latest_status(v_existing.reservation_id) <> 'active' THEN
        IF p_name_form='canonical' THEN
          INSERT INTO sw_names.name_event
            (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
          SELECT r.reservation_id,'superseded',p_effective_tick,p_source_ref,p_actor_ref,
                 'another canonical name for this entity was restored'
          FROM sw_names.name_reservation r
          WHERE r.entity_type=p_entity_type AND r.entity_id=p_entity_id
            AND r.name_form='canonical' AND r.reservation_id<>v_existing.reservation_id
            AND sw_names.latest_status(r.reservation_id)='active';
        END IF;
        INSERT INTO sw_names.name_event
          (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
        VALUES (v_existing.reservation_id,'reactivated',p_effective_tick,
          p_source_ref,p_actor_ref,'same entity restored its previously reserved name');
      END IF;
      RETURN v_existing.reservation_id;
    END IF;
    RAISE EXCEPTION 'name is already permanently reserved: %',p_display_name;
  END IF;

  IF p_name_form='canonical' THEN
    INSERT INTO sw_names.name_event
      (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
    SELECT r.reservation_id,'superseded',p_effective_tick,p_source_ref,p_actor_ref,
           'entity received a new canonical name'
    FROM sw_names.name_reservation r
    WHERE r.entity_type=p_entity_type AND r.entity_id=p_entity_id
      AND r.name_form='canonical'
      AND sw_names.latest_status(r.reservation_id)='active';
  END IF;

  INSERT INTO sw_names.name_reservation
    (entity_type,entity_id,name_form,display_name,normalized_key,namespace_slot,
     source_ref,actor_ref,reason,generation_batch_id)
  VALUES
    (p_entity_type,p_entity_id,p_name_form,p_display_name,v_key,v_slot,
     p_source_ref,p_actor_ref,p_reason,p_generation_batch_id)
  RETURNING reservation_id INTO v_id;

  INSERT INTO sw_names.name_event
    (reservation_id,event_code,effective_tick,source_ref,actor_ref,reason)
  VALUES
    (v_id,'reserved',p_effective_tick,p_source_ref,p_actor_ref,p_reason),
    (v_id,'activated',p_effective_tick,p_source_ref,p_actor_ref,p_reason);
  RETURN v_id;
END
$function$
;

CREATE OR REPLACE FUNCTION sw_names.sync_person_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_names,sw_geo,sw_core AS $$
DECLARE
  v_full_name text;
  v_tick bigint;
  v_prior text;
  v_new_id bigint;
  v_old_id bigint;
  v_generation_batch_id bigint;
BEGIN
  -- A controlled import may set this transaction-local context before inserting
  -- people. The AFTER trigger creates the canonical reservation, so provenance
  -- must be supplied here rather than in a later idempotent reserve_name call.
  v_generation_batch_id := NULLIF(current_setting('sw_names.generation_batch_id', true), '')::bigint;
  IF NEW.given_name IS NULL OR btrim(NEW.given_name)=''
     OR NEW.family_name IS NULL OR btrim(NEW.family_name)='' THEN
    RAISE EXCEPTION 'every canonical person requires given and family names';
  END IF;
  v_full_name := concat_ws(' ',NULLIF(btrim(NEW.given_name),''),NULLIF(btrim(NEW.middle_name),''),NULLIF(btrim(NEW.family_name),''));
  SELECT world_tick INTO v_tick FROM sw_core.simulation_event WHERE event_id=NEW.last_event_id;
  IF v_tick IS NULL THEN RAISE EXCEPTION 'person naming requires its committed event'; END IF;

  IF TG_OP='UPDATE' THEN
    v_prior := concat_ws(' ',NULLIF(btrim(OLD.given_name),''),NULLIF(btrim(OLD.middle_name),''),NULLIF(btrim(OLD.family_name),''));
  END IF;

  v_new_id := sw_names.reserve_name(
    'PERSON',NEW.person_id,'canonical',v_full_name,
    COALESCE(NEW.source_ref,'person:'||NEW.person_id::text),
    'domain-trigger',CASE WHEN TG_OP='INSERT' THEN 'person creation' ELSE 'person profile change' END,
    v_tick,v_generation_batch_id
  );

  IF TG_OP='UPDATE' AND sw_names.normalize_name(v_prior) <> sw_names.normalize_name(v_full_name) THEN
    SELECT reservation_id INTO v_old_id FROM sw_names.name_reservation
      WHERE entity_type='PERSON' AND entity_id=NEW.person_id
        AND normalized_key=sw_names.normalize_name(v_prior) AND name_form='canonical';
    IF v_old_id IS NOT NULL AND sw_names.latest_status(v_old_id)='active' THEN
      PERFORM sw_names.change_status(v_old_id,'superseded',v_tick,
        COALESCE(NEW.source_ref,'person:'||NEW.person_id::text),
        'domain-trigger','person canonical name changed');
    END IF;
  END IF;
  RETURN NEW;
END
$$;

DO $checkpoint_adapters$
BEGIN
  IF to_regprocedure('sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)') IS NOT NULL THEN
    EXECUTE $sql$
CREATE OR REPLACE FUNCTION sw_runtime.capture_checkpoint_manifest(
  p_source_environment text,p_source_project text,p_source_branch text,
  p_source_database text,p_actor_ref text,p_approval_ref text
) RETURNS uuid
LANGUAGE plpgsql AS $bp39$
DECLARE
  state_row sw_runtime.state%ROWTYPE;
  schema_mark integer;
  event_total bigint;
  event_watermark bigint;
  work_counts jsonb;
  sched_counts jsonb;
  people_total integer;
  business_total bigint;
  digest_value text;
  new_id uuid:=gen_random_uuid();
BEGIN
  IF current_setting('transaction_isolation') NOT IN ('repeatable read','serializable') THEN
    RAISE EXCEPTION 'checkpoint capture requires repeatable read or serializable transaction';
  END IF;
  IF p_source_environment IS NULL OR length(p_source_environment) NOT BETWEEN 1 AND 80
     OR p_source_project IS NULL OR length(p_source_project) NOT BETWEEN 1 AND 120
     OR p_source_branch IS NULL OR length(p_source_branch) NOT BETWEEN 1 AND 120
     OR p_source_database IS NULL OR length(p_source_database) NOT BETWEEN 1 AND 120
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_approval_ref IS NULL OR length(p_approval_ref) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'checkpoint source identity, actor and approval are required';
  END IF;
  SELECT * INTO state_row FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime singleton is missing'; END IF;
  SELECT COALESCE(max(version),0) INTO schema_mark FROM sw_ops.schema_migration;
  SELECT count(*),max(event_id) INTO event_total,event_watermark FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO work_counts
    FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO sched_counts
    FROM (SELECT status,count(*) n FROM sw_runtime.schedule GROUP BY status) q;
  SELECT living_included INTO people_total FROM sw_bp03.population_counter WHERE singleton=1;
  business_total:=sw_runtime.count_canonical_businesses();
  digest_value:=md5(concat_ws('|',new_id::text,1,p_source_environment,p_source_project,
    p_source_branch,p_source_database,schema_mark,state_row.state,state_row.player_present,
    state_row.world_tick,event_watermark,event_total,
    work_counts::text,sched_counts::text,people_total,business_total,'repeatable_read',
    p_actor_ref,p_approval_ref));
  INSERT INTO sw_runtime.checkpoint_manifest(
    checkpoint_id,source_environment,source_project,source_branch,source_database,
    schema_watermark,runtime_state,player_present,world_tick,last_event_id,event_count,
    event_work_counts,schedule_counts,population_count,business_count,manifest_digest,
    actor_ref,approval_ref
  ) VALUES (
    new_id,p_source_environment,p_source_project,p_source_branch,p_source_database,
    schema_mark,state_row.state,state_row.player_present,state_row.world_tick,
    event_watermark,event_total,work_counts,sched_counts,people_total,
    business_total,digest_value,p_actor_ref,p_approval_ref
  );
  RETURN new_id;
END
$bp39$;
$sql$;
  END IF;
  IF to_regprocedure('sw_runtime.validate_checkpoint_manifest(uuid)') IS NOT NULL THEN
    EXECUTE $sql$
CREATE OR REPLACE FUNCTION sw_runtime.validate_checkpoint_manifest(p_checkpoint_id uuid)
RETURNS jsonb
LANGUAGE plpgsql AS $bp39$
DECLARE m sw_runtime.checkpoint_manifest%ROWTYPE;
  s sw_runtime.state%ROWTYPE;
  schema_now integer;
  event_now bigint;
  event_max bigint;
  work_now jsonb;
  sched_now jsonb;
  people_now integer;
  business_total bigint;
  gates jsonb;
  ok boolean;
BEGIN
  SELECT * INTO m FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=p_checkpoint_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkpoint manifest does not exist'; END IF;
  SELECT * INTO s FROM sw_runtime.state WHERE singleton=1;
  SELECT COALESCE(max(version),0) INTO schema_now FROM sw_ops.schema_migration;
  SELECT count(*),max(event_id) INTO event_now,event_max FROM sw_core.simulation_event;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO work_now
    FROM (SELECT status,count(*) n FROM sw_runtime.event_work GROUP BY status) q;
  SELECT COALESCE(jsonb_object_agg(status,n),'{}'::jsonb) INTO sched_now
    FROM (SELECT status,count(*) n FROM sw_runtime.schedule GROUP BY status) q;
  SELECT living_included INTO people_now FROM sw_bp03.population_counter WHERE singleton=1;
  business_total:=sw_runtime.count_canonical_businesses();
  gates:=jsonb_build_object(
    'schema_watermark',jsonb_build_object('status',CASE WHEN schema_now=m.schema_watermark THEN 'pass' ELSE 'fail' END),
    'runtime_and_tick',jsonb_build_object('status',CASE WHEN s.state=m.runtime_state AND s.player_present=m.player_present AND s.world_tick=m.world_tick THEN 'pass' ELSE 'fail' END),
    'event_watermark',jsonb_build_object('status',CASE WHEN event_now=m.event_count AND event_max IS NOT DISTINCT FROM m.last_event_id THEN 'pass' ELSE 'fail' END),
    'event_work',jsonb_build_object('status',CASE WHEN work_now=m.event_work_counts THEN 'pass' ELSE 'fail' END),
    'schedules',jsonb_build_object('status',CASE WHEN sched_now=m.schedule_counts THEN 'pass' ELSE 'fail' END),
    'population_cap',jsonb_build_object('status',CASE WHEN people_now=m.population_count AND people_now<=10000 THEN 'pass' ELSE 'fail' END),
    'business_minimum',jsonb_build_object('status',CASE WHEN business_total IS NULL THEN 'not_executed' WHEN business_total>=10000 AND business_total=m.business_count THEN 'pass' ELSE 'fail' END),
    'manifest_identity',jsonb_build_object('status',CASE WHEN m.manifest_digest=md5(concat_ws('|',m.checkpoint_id::text,m.format_version,m.source_environment,m.source_project,m.source_branch,m.source_database,m.schema_watermark,m.runtime_state,m.player_present,m.world_tick,m.last_event_id,m.event_count,m.event_work_counts::text,m.schedule_counts::text,m.population_count,m.business_count,'repeatable_read',m.actor_ref,m.approval_ref)) THEN 'pass' ELSE 'fail' END),
    'structural_integrity',jsonb_build_object('status',CASE WHEN NOT EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND NOT convalidated) THEN 'pass' ELSE 'fail' END),
    'append_only_history',jsonb_build_object('status',CASE WHEN EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_work_attempt_immutable' AND NOT tgisinternal) AND EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='event_claim_recovery_immutable' AND NOT tgisinternal) THEN 'pass' ELSE 'fail' END),
    'permission_hidden_truth',jsonb_build_object('status','not_executed'),
    'player_absence_freeze',jsonb_build_object('status',CASE WHEN NOT s.player_present OR s.state<>2 THEN 'pass' ELSE 'not_executed' END),
    'evidence_identity',jsonb_build_object('status',CASE WHEN m.actor_ref<>'' AND m.approval_ref<>'' AND m.source_environment<>'' THEN 'pass' ELSE 'fail' END)
  );
  SELECT bool_and(value->>'status'='pass') INTO ok FROM jsonb_each(gates);
  UPDATE sw_runtime.checkpoint_manifest SET validation_state=CASE WHEN ok THEN 'validated' ELSE 'failed' END
    WHERE checkpoint_id=p_checkpoint_id;
  RETURN jsonb_build_object('checkpoint_id',p_checkpoint_id,'valid',ok,'gates',gates);
END
$bp39$;
$sql$;
  END IF;
END
$checkpoint_adapters$;

DO $retirement_preflight$
DECLARE
  v_fk_count integer;
  v_people_legacy bigint;
  v_people_canonical bigint;
  v_source_count bigint;
  v_target_count bigint;
  v_external_function_refs text;
  item record;
BEGIN
  IF current_setting('saltwater.allow_legacy_bp03_retirement',true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'legacy BP03 retirement is disabled; explicit cutover setting is required';
  END IF;

  IF to_regnamespace('sw_people') IS NULL OR to_regclass('sw_bp03.person') IS NULL THEN
    RAISE EXCEPTION 'expected both legacy sw_people and canonical sw_bp03 schemas before retirement';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_core.world_config
    WHERE living_population_limit IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'obsolete population ceiling remains; migration 0117 must be applied before BP03 retirement';
  END IF;
  IF to_regprocedure('sw_people.enforce_population_cap()') IS NOT NULL
     OR EXISTS (
       SELECT 1 FROM pg_trigger t
       JOIN pg_class rel ON rel.oid=t.tgrelid
       JOIN pg_namespace n ON n.oid=rel.relnamespace
       WHERE n.nspname='sw_people' AND rel.relname='population_state'
         AND t.tgname='population_cap_guard' AND NOT t.tgisinternal
     ) THEN
    RAISE EXCEPTION 'legacy population cap trigger/function remains; migration 0117 is incomplete';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_core.world_config
    WHERE world_id=1 AND living_population_limit=10000
  ) THEN
    RAISE EXCEPTION 'canonical cutover must preserve Saltwater hard population ceiling of 10,000';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='sw_bp03.population_counter'::regclass
      AND contype='c' AND pg_get_constraintdef(oid) ILIKE '%10000%'
  ) THEN
    RAISE EXCEPTION 'canonical BP03 population counter is missing its hard 10,000-person check';
  END IF;

  SELECT count(*) INTO v_fk_count
  FROM pg_constraint con
  JOIN pg_class target ON target.oid=con.confrelid
  JOIN pg_namespace target_ns ON target_ns.oid=target.relnamespace
  JOIN pg_class source ON source.oid=con.conrelid
  JOIN pg_namespace source_ns ON source_ns.oid=source.relnamespace
  WHERE con.contype='f'
    AND target_ns.nspname='sw_people'
    AND source_ns.nspname<>'sw_people';
  IF v_fk_count<>6 THEN
    RAISE EXCEPTION 'expected exactly six external legacy person FKs before retirement, found %',v_fk_count;
  END IF;

  IF (SELECT count(*) FROM pg_constraint con
      WHERE con.conname IN (
        'principal_person_id_bp03_fkey','session_active_person_id_bp03_fkey',
        'event_person_ref_person_id_bp03_fkey','identity_binding_person_id_bp03_fkey',
        'personnel_person_id_bp03_fkey','personnel_supervisor_person_id_bp03_fkey'
      ) AND con.convalidated)<>6 THEN
    RAISE EXCEPTION 'all six canonical shared identity FKs must be validated before legacy FK removal';
  END IF;

  SELECT string_agg(format('%I.%I(%s)',n.nspname,p.proname,
             pg_get_function_identity_arguments(p.oid)), ', ' ORDER BY n.nspname,p.proname)
  INTO v_external_function_refs
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname<>'sw_people' AND p.prokind IN ('f','p')
    AND (p.prosrc ILIKE '%sw_people.%' OR pg_get_functiondef(p.oid) ILIKE '%sw_people.%');
  IF v_external_function_refs IS NOT NULL THEN
    RAISE EXCEPTION 'external stored functions still reference sw_people: %',
      v_external_function_refs;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_depend d
    JOIN pg_rewrite rw ON d.classid='pg_rewrite'::regclass AND d.objid=rw.oid
    JOIN pg_class view_rel ON view_rel.oid=rw.ev_class
    JOIN pg_namespace view_ns ON view_ns.oid=view_rel.relnamespace
    JOIN pg_class target_rel ON target_rel.oid=d.refobjid
    JOIN pg_namespace target_ns ON target_ns.oid=target_rel.relnamespace
    WHERE target_ns.nspname='sw_people' AND view_ns.nspname<>'sw_people'
  ) THEN
    RAISE EXCEPTION 'external view or materialized view still depends on sw_people';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class rel ON rel.oid=t.tgrelid
    JOIN pg_namespace rel_ns ON rel_ns.oid=rel.relnamespace
    JOIN pg_proc fn ON fn.oid=t.tgfoid
    JOIN pg_namespace fn_ns ON fn_ns.oid=fn.pronamespace
    WHERE NOT t.tgisinternal
      AND rel_ns.nspname<>'sw_people'
      AND fn_ns.nspname='sw_people'
  ) THEN
    RAISE EXCEPTION 'external trigger still calls a function owned by sw_people';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname<>'sw_people'
      AND (COALESCE(qual,'') ILIKE '%sw_people.%'
        OR COALESCE(with_check,'') ILIKE '%sw_people.%')
  ) THEN
    RAISE EXCEPTION 'external row-security policy still references sw_people';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_attrdef d
    JOIN pg_class rel ON rel.oid=d.adrelid
    JOIN pg_namespace n ON n.oid=rel.relnamespace
    WHERE n.nspname<>'sw_people'
      AND pg_get_expr(d.adbin,d.adrelid) ILIKE '%sw_people.%'
  ) THEN
    RAISE EXCEPTION 'external column default still references sw_people';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint con
    JOIN pg_class rel ON rel.oid=con.conrelid
    JOIN pg_namespace n ON n.oid=rel.relnamespace
    WHERE n.nspname<>'sw_people' AND con.contype<>'f'
      AND pg_get_constraintdef(con.oid,true) ILIKE '%sw_people.%'
  ) THEN
    RAISE EXCEPTION 'external non-foreign-key constraint still references sw_people';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname<>'sw_people' AND indexdef ILIKE '%sw_people.%'
  ) THEN
    RAISE EXCEPTION 'external index expression still references sw_people';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_attribute a
    JOIN pg_class rel ON rel.oid=a.attrelid
    JOIN pg_namespace rel_ns ON rel_ns.oid=rel.relnamespace
    JOIN pg_type typ ON typ.oid=a.atttypid
    JOIN pg_namespace type_ns ON type_ns.oid=typ.typnamespace
    WHERE rel_ns.nspname<>'sw_people' AND type_ns.nspname='sw_people'
      AND a.attnum>0 AND NOT a.attisdropped
  ) THEN
    RAISE EXCEPTION 'external table column still uses a type owned by sw_people';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace fn_ns ON fn_ns.oid=p.pronamespace
    JOIN pg_type return_type ON return_type.oid=p.prorettype
    JOIN pg_namespace return_ns ON return_ns.oid=return_type.typnamespace
    LEFT JOIN LATERAL unnest(p.proargtypes::oid[]) arg(type_oid) ON true
    LEFT JOIN pg_type arg_type ON arg_type.oid=arg.type_oid
    LEFT JOIN pg_namespace arg_ns ON arg_ns.oid=arg_type.typnamespace
    WHERE fn_ns.nspname<>'sw_people'
      AND (return_ns.nspname='sw_people' OR arg_ns.nspname='sw_people')
  ) THEN
    RAISE EXCEPTION 'external routine signature still uses a type owned by sw_people';
  END IF;

  SELECT count(*) INTO v_people_legacy FROM sw_people.person;
  SELECT count(*) INTO v_people_canonical FROM sw_bp03.person;
  IF v_people_canonical<v_people_legacy THEN
    RAISE EXCEPTION 'canonical BP03 person transfer is incomplete: legacy %, canonical %',
      v_people_legacy,v_people_canonical;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_people.population_history h
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_bp03.person_lifecycle_event e
      WHERE e.event_id=h.event_id AND e.person_id=h.person_id
        AND ROW(e.old_life_status,e.new_life_status,e.old_scope_status,e.new_scope_status,
                e.effective_tick,e.recorded_at)
            IS NOT DISTINCT FROM
            ROW(h.old_life_status,h.new_life_status,h.old_scope_status,h.new_scope_status,
                h.effective_tick,h.recorded_at)
    )
  ) THEN
    RAISE EXCEPTION 'legacy population lifecycle history is not fully present in canonical BP03';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_people.profile_history h
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_bp03.person_profile_event e
      WHERE e.event_id=h.event_id AND e.person_id=h.person_id
        AND ROW(e.old_given_name,e.new_given_name,e.old_middle_name,e.new_middle_name,
                e.old_family_name,e.new_family_name,e.old_source_ref,e.new_source_ref,
                e.effective_tick,e.recorded_at)
            IS NOT DISTINCT FROM
            ROW(h.old_given_name,h.new_given_name,h.old_middle_name,h.new_middle_name,
                h.old_family_name,h.new_family_name,h.old_source_ref,h.new_source_ref,
                h.effective_tick,h.recorded_at)
    )
  ) THEN
    RAISE EXCEPTION 'legacy person profile history is not fully present in canonical BP03';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_people.population_qualification_history h
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_bp03.population_qualification_event e
      WHERE e.event_id=h.event_id AND e.person_id=h.person_id
        AND ROW(e.old_usual_resident,e.new_usual_resident,e.old_physically_present,
                e.new_physically_present,e.old_active_police_service,e.new_active_police_service,
                e.effective_tick,e.recorded_at)
            IS NOT DISTINCT FROM
            ROW(h.old_usual_resident,h.new_usual_resident,h.old_physically_present,
                h.new_physically_present,h.old_active_police_service,h.new_active_police_service,
                h.effective_tick,h.recorded_at)
    )
  ) THEN
    RAISE EXCEPTION 'legacy population qualification history is not fully present in canonical BP03';
  END IF;

  FOR item IN
    SELECT * FROM (VALUES
      ('person_residence','person_residence'),
      ('person_residence_history','residence_event'),
      ('person_simulation_state','person_simulation_profile'),
      ('person_simulation_history','person_simulation_event'),
      ('person_routine','person_routine'),
      ('person_movement_event','person_movement'),
      ('person_relevance_promotion','person_relevance_promotion'),
      ('person_knowledge_item','person_knowledge'),
      ('person_attribute_claim','person_attribute_claim'),
      ('household','household'),
      ('household_member','household_member'),
      ('household_history','household_event')
    ) AS x(legacy_table,canonical_table)
  LOOP
    IF to_regclass(format('%I.%I','sw_people',item.legacy_table)) IS NOT NULL THEN
      EXECUTE format('SELECT count(*) FROM sw_people.%I',item.legacy_table) INTO v_source_count;
      EXECUTE format('SELECT count(*) FROM sw_bp03.%I',item.canonical_table) INTO v_target_count;
      IF v_target_count<v_source_count THEN
        RAISE EXCEPTION 'legacy table % has % rows but canonical table % has only %',
          item.legacy_table,v_source_count,item.canonical_table,v_target_count;
      END IF;
    END IF;
  END LOOP;

  IF to_regclass('sw_people.residence') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM sw_people.residence' INTO v_source_count;
    IF v_source_count<>0 THEN
      RAISE EXCEPTION 'legacy sw_people.residence contains % rows and has no canonical BP03 destination',v_source_count;
    END IF;
  END IF;
END
$retirement_preflight$;

ALTER TABLE sw_auth.principal DROP CONSTRAINT principal_person_id_fkey;
ALTER TABLE sw_auth.session DROP CONSTRAINT session_active_person_id_fkey;
ALTER TABLE sw_core.event_person_ref DROP CONSTRAINT event_person_ref_person_id_fkey;
ALTER TABLE sw_player.identity_binding DROP CONSTRAINT identity_binding_person_id_fkey;
ALTER TABLE sw_police.personnel DROP CONSTRAINT personnel_person_id_fkey;
ALTER TABLE sw_police.personnel DROP CONSTRAINT personnel_supervisor_person_id_fkey;

DROP SCHEMA sw_people CASCADE;

DO $postflight$
BEGIN
  IF to_regnamespace('sw_people') IS NOT NULL THEN
    RAISE EXCEPTION 'legacy sw_people schema remains after retirement';
  END IF;
END
$postflight$;

COMMIT;

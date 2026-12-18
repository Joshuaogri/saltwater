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

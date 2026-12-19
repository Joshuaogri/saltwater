-- SW-UNS controlled registry routines, owner validation and append-only event writes.
-- This migration creates no world entities or generated names.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_names_owner;

-- The geography domain can contain exactly the two approved Saltwater roots.
-- Candidate rows therefore retain ordinals; duplicate normalized keys are
-- validated by preflight rather than forbidden by a blanket unique constraint.
ALTER TABLE sw_names.generation_batch_candidate
  DROP CONSTRAINT IF EXISTS generation_batch_candidate_generation_batch_id_normalized_k_key;

CREATE UNIQUE INDEX IF NOT EXISTS name_reservation_active_business_form_uq
  ON sw_names.name_reservation(entity_ref,name_form)
  WHERE status='active' AND entity_type='BUSINESS' AND name_form IN ('trading','legal');

CREATE TABLE sw_names.generation_batch_preflight (
  generation_batch_id bigint PRIMARY KEY
    REFERENCES sw_names.generation_batch(generation_batch_id) ON DELETE RESTRICT,
  preflight_xid xid8 NOT NULL,
  candidate_count integer NOT NULL CHECK (candidate_count > 0),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TRIGGER generation_batch_preflight_append_only
BEFORE UPDATE OR DELETE ON sw_names.generation_batch_preflight
FOR EACH ROW EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER generation_batch_preflight_no_truncate
BEFORE TRUNCATE ON sw_names.generation_batch_preflight
FOR EACH STATEMENT EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE OR REPLACE FUNCTION sw_names.assert_entity_exists(
  p_entity_type text,p_entity_id bigint,p_entity_ref text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_connected boolean;
BEGIN
  SELECT connected INTO v_connected
  FROM sw_names.entity_type_contract
  WHERE entity_type=p_entity_type
  FOR SHARE;

  IF NOT FOUND OR NOT v_connected THEN
    RAISE EXCEPTION 'SW-UNS owner % is not connected to its approved domain table',p_entity_type
      USING ERRCODE='55000';
  END IF;

  CASE p_entity_type
    WHEN 'GEOGRAPHY' THEN
      PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
    WHEN 'PERSON' THEN
      PERFORM 1 FROM sw_people.person WHERE person_id=p_entity_id FOR UPDATE;
    WHEN 'BUSINESS' THEN
      PERFORM 1 FROM sw_property.business WHERE business_id=p_entity_ref FOR UPDATE;
    WHEN 'PROPERTY' THEN
      PERFORM 1 FROM sw_property.property WHERE property_id=p_entity_ref FOR UPDATE;
    WHEN 'BUILDING' THEN
      PERFORM 1 FROM sw_property.building WHERE building_id=p_entity_ref FOR UPDATE;
    WHEN 'PREMISES' THEN
      PERFORM 1 FROM sw_property.premises WHERE premises_id=p_entity_ref FOR UPDATE;
    WHEN 'ORGANISATION' THEN
      PERFORM 1 FROM sw_property.organisation WHERE organisation_id=p_entity_ref FOR UPDATE;
    ELSE
      RAISE EXCEPTION 'unsupported SW-UNS entity type %',p_entity_type
        USING ERRCODE='22023';
  END CASE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SW-UNS owner entity does not exist: type %, numeric ID %, text ID %',
      p_entity_type,p_entity_id,p_entity_ref
      USING ERRCODE='23503';
  END IF;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.is_saltwater_root(p_entity_id bigint)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
BEGIN
  RETURN EXISTS (
    SELECT 1
    FROM sw_geo.entity e
    WHERE e.spatial_id=p_entity_id
      AND e.entity_code IN ('saltwater-state','saltwater-city')
      AND e.kind IN (1,2)
  );
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.guard_name_reservation_insert()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_batch_domain text;
  v_batch_normalizer smallint;
BEGIN
  IF current_user <> 'sw_names_owner' THEN
    RAISE EXCEPTION 'direct name_reservation inserts are prohibited; use an approved SW-UNS function'
      USING ERRCODE='P0001';
  END IF;

  IF NEW.normalizer_version <> 1 THEN
    RAISE EXCEPTION 'unsupported SW-UNS normalizer version %',NEW.normalizer_version
      USING ERRCODE='22023';
  END IF;

  NEW.normalized_key := sw_names.normalize_name(NEW.display_name);

  IF NEW.normalized_key='saltwater' THEN
    IF NEW.entity_type <> 'GEOGRAPHY'
       OR NEW.name_form <> 'canonical'
       OR NEW.display_name <> 'Saltwater'
       OR NOT sw_names.is_saltwater_root(NEW.entity_id) THEN
      RAISE EXCEPTION 'Saltwater is reserved for the sovereign and city root entities'
        USING ERRCODE='P0001';
    END IF;
    NEW.namespace_slot := 'SOVEREIGN_ROOT';
  ELSE
    NEW.namespace_slot := 'GLOBAL';
  END IF;

  PERFORM sw_names.assert_entity_exists(NEW.entity_type,NEW.entity_id,NEW.entity_ref);

  IF NEW.generation_batch_id IS NOT NULL THEN
    SELECT domain,normalizer_version
      INTO v_batch_domain,v_batch_normalizer
    FROM sw_names.generation_batch
    WHERE generation_batch_id=NEW.generation_batch_id;
    IF NOT FOUND OR v_batch_domain <> NEW.entity_type OR v_batch_normalizer <> NEW.normalizer_version THEN
      RAISE EXCEPTION 'reservation does not match its approved generation batch'
        USING ERRCODE='P0001';
    END IF;
    PERFORM 1
    FROM sw_names.generation_batch_preflight pf
    WHERE pf.generation_batch_id=NEW.generation_batch_id
      AND pf.preflight_xid=pg_current_xact_id();
    IF NOT FOUND THEN
      RAISE EXCEPTION 'generation-batch preflight must be in the same transaction as reservations'
        USING ERRCODE='P0001';
    END IF;
    PERFORM 1
    FROM sw_names.generation_batch_candidate c
    WHERE c.generation_batch_id=NEW.generation_batch_id
      AND c.normalized_key=NEW.normalized_key;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'reservation name was not included in its generation-batch preflight'
        USING ERRCODE='P0001';
    END IF;
  END IF;

  RETURN NEW;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.append_name_reservation_event()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_names
AS $fn$
BEGIN
  INSERT INTO sw_names.name_event(
    reservation_id,event_code,previous_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  )
  VALUES(
    NEW.reservation_id,
    CASE WHEN NEW.name_form='alias' THEN 'alias_added' ELSE 'reserved' END,
    NULL,NEW.status,NEW.effective_tick,NEW.source_ref,NEW.actor_ref,NEW.reason
  );
  RETURN NEW;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.guard_name_reservation_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_names
AS $fn$
BEGIN
  IF TG_OP IN ('DELETE','TRUNCATE') THEN
    RAISE EXCEPTION 'name reservations are permanent and cannot be deleted or truncated'
      USING ERRCODE='55000';
  END IF;

  IF ROW(
      NEW.entity_type,NEW.entity_id,NEW.entity_ref,NEW.namespace_slot,NEW.name_form,
      NEW.display_name,NEW.normalized_key,NEW.normalizer_version,
      NEW.source_ref,NEW.actor_ref,NEW.reason,NEW.effective_tick,
      NEW.generation_batch_id,NEW.created_at
    ) IS DISTINCT FROM ROW(
      OLD.entity_type,OLD.entity_id,OLD.entity_ref,OLD.namespace_slot,OLD.name_form,
      OLD.display_name,OLD.normalized_key,OLD.normalizer_version,
      OLD.source_ref,OLD.actor_ref,OLD.reason,OLD.effective_tick,
      OLD.generation_batch_id,OLD.created_at
    ) THEN
    RAISE EXCEPTION 'name reservation identity, spelling and provenance are immutable'
      USING ERRCODE='55000';
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status
     AND NOT (
       (OLD.status='active' AND NEW.status IN ('superseded','retired','rejected'))
       OR (OLD.status IN ('superseded','retired') AND NEW.status='active')
     ) THEN
    RAISE EXCEPTION 'invalid name-reservation status transition: % -> %',OLD.status,NEW.status
      USING ERRCODE='55000';
  END IF;

  RETURN NEW;
END
$fn$;

DROP TRIGGER IF EXISTS name_reservation_insert_guard ON sw_names.name_reservation;
CREATE TRIGGER name_reservation_insert_guard
BEFORE INSERT ON sw_names.name_reservation
FOR EACH ROW EXECUTE FUNCTION sw_names.guard_name_reservation_insert();

DROP TRIGGER IF EXISTS name_reservation_append_event ON sw_names.name_reservation;
CREATE TRIGGER name_reservation_append_event
AFTER INSERT ON sw_names.name_reservation
FOR EACH ROW EXECUTE FUNCTION sw_names.append_name_reservation_event();

CREATE OR REPLACE FUNCTION sw_names.reserve_core(
  p_entity_type text,p_entity_id bigint,p_entity_ref text,p_name_form text,
  p_display_name text,p_source_ref text,p_actor_ref text,p_reason text,
  p_effective_tick bigint,p_generation_batch_id bigint
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_key text;
  v_slot text;
  v_id bigint;
  v_existing_id bigint;
  v_existing_status text;
  v_old record;
  v_conflict record;
  v_batch_domain text;
  v_batch_normalizer smallint;
  v_previous_threshold text;
  v_has_conflict boolean;
BEGIN
  v_key := sw_names.normalize_name(p_display_name);
  IF p_effective_tick < 0 OR btrim(p_source_ref)='' OR btrim(p_actor_ref)='' OR btrim(p_reason)='' THEN
    RAISE EXCEPTION 'reservation provenance and non-negative effective tick are required'
      USING ERRCODE='22023';
  END IF;

  v_slot := CASE WHEN v_key='saltwater' THEN 'SOVEREIGN_ROOT' ELSE 'GLOBAL' END;
  IF v_slot='SOVEREIGN_ROOT' THEN
    IF p_entity_type <> 'GEOGRAPHY'
       OR p_name_form <> 'canonical'
       OR p_display_name <> 'Saltwater'
       OR NOT sw_names.is_saltwater_root(p_entity_id) THEN
      RAISE EXCEPTION 'Saltwater is reserved for the sovereign and city root entities'
        USING ERRCODE='P0001';
    END IF;
  END IF;

  IF p_generation_batch_id IS NOT NULL THEN
    SELECT domain,normalizer_version
      INTO v_batch_domain,v_batch_normalizer
    FROM sw_names.generation_batch
    WHERE generation_batch_id=p_generation_batch_id;
    IF NOT FOUND OR v_batch_domain <> p_entity_type OR v_batch_normalizer <> 1 THEN
      RAISE EXCEPTION 'generation batch is absent or incompatible with this reservation'
        USING ERRCODE='P0001';
    END IF;
    PERFORM 1
    FROM sw_names.generation_batch_preflight pf
    WHERE pf.generation_batch_id=p_generation_batch_id
      AND pf.preflight_xid=pg_current_xact_id();
    IF NOT FOUND THEN
      RAISE EXCEPTION 'generation-batch preflight must be in the same transaction as reservations'
        USING ERRCODE='P0001';
    END IF;
    PERFORM 1
    FROM sw_names.generation_batch_candidate c
    WHERE c.generation_batch_id=p_generation_batch_id
      AND c.normalized_key=v_key;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'reservation name was not included in its generation-batch preflight'
        USING ERRCODE='P0001';
    END IF;
  END IF;

  SELECT reservation_id,status
    INTO v_existing_id,v_existing_status
  FROM sw_names.name_reservation
  WHERE entity_type=p_entity_type
    AND entity_id IS NOT DISTINCT FROM p_entity_id
    AND entity_ref IS NOT DISTINCT FROM p_entity_ref
    AND name_form=p_name_form
    AND namespace_slot=v_slot
    AND normalized_key=v_key
    AND status <> 'rejected'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing_status='active' THEN
      RETURN v_existing_id;
    END IF;

    IF v_existing_status IN ('superseded','retired') THEN
      IF p_name_form='canonical' THEN
        FOR v_old IN
          SELECT reservation_id
          FROM sw_names.name_reservation
          WHERE entity_type=p_entity_type
            AND entity_id IS NOT DISTINCT FROM p_entity_id
            AND entity_ref IS NOT DISTINCT FROM p_entity_ref
            AND name_form='canonical'
            AND status='active'
          FOR UPDATE
        LOOP
          UPDATE sw_names.name_reservation
          SET status='superseded'
          WHERE reservation_id=v_old.reservation_id;
          INSERT INTO sw_names.name_event(
            reservation_id,event_code,previous_status,new_status,effective_tick,
            source_ref,actor_ref,reason
          ) VALUES (
            v_old.reservation_id,'superseded','active','superseded',
            p_effective_tick,p_source_ref,p_actor_ref,p_reason
          );
        END LOOP;
      END IF;

      UPDATE sw_names.name_reservation
      SET status='active'
      WHERE reservation_id=v_existing_id;
      INSERT INTO sw_names.name_event(
        reservation_id,event_code,previous_status,new_status,effective_tick,
        source_ref,actor_ref,reason
      ) VALUES (
        v_existing_id,'reactivated',v_existing_status,'active',
        p_effective_tick,p_source_ref,p_actor_ref,p_reason
      );
      RETURN v_existing_id;
    END IF;
  END IF;

  IF v_slot='GLOBAL' AND EXISTS (
    SELECT 1 FROM sw_names.name_reservation r
    WHERE r.namespace_slot='GLOBAL'
      AND r.normalized_key=v_key
      AND r.status <> 'rejected'
  ) THEN
    RAISE EXCEPTION 'name is already reserved in the global namespace: %',p_display_name
      USING ERRCODE='P0001';
  ELSIF v_slot='SOVEREIGN_ROOT' AND EXISTS (
    SELECT 1 FROM sw_names.name_reservation r
    WHERE r.namespace_slot='SOVEREIGN_ROOT'
      AND r.normalized_key=v_key
      AND r.status <> 'rejected'
      AND r.entity_id <> p_entity_id
      AND NOT sw_names.is_saltwater_root(r.entity_id)
  ) THEN
    RAISE EXCEPTION 'Saltwater root namespace contains an unapproved entity'
      USING ERRCODE='P0001';
  END IF;

  IF v_slot='GLOBAL' AND p_generation_batch_id IS NULL THEN
    PERFORM sw_names.similarity('','');
    v_previous_threshold := current_setting('pg_trgm.similarity_threshold');
    PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);
    SELECT r.reservation_id,r.display_name
      INTO v_conflict
    FROM sw_names.name_reservation r
    WHERE r.namespace_slot='GLOBAL'
      AND r.status <> 'rejected'
      AND r.normalized_key <> v_key
      AND NOT (
        r.entity_type=p_entity_type
        AND r.entity_id IS NOT DISTINCT FROM p_entity_id
        AND r.entity_ref IS NOT DISTINCT FROM p_entity_ref
      )
      AND r.normalized_key OPERATOR(sw_names.%) v_key
      AND sw_names.similarity(r.normalized_key,v_key) >= 0.90
    ORDER BY sw_names.similarity(r.normalized_key,v_key) DESC,r.reservation_id
    LIMIT 1;
    v_has_conflict := FOUND;
    PERFORM set_config('pg_trgm.similarity_threshold',v_previous_threshold,true);
    IF v_has_conflict THEN
      RAISE EXCEPTION 'near-duplicate name requires review: % conflicts with %',
        p_display_name,v_conflict.display_name
        USING ERRCODE='P0001';
    END IF;
  END IF;

  IF p_name_form='canonical' THEN
    FOR v_old IN
      SELECT reservation_id
      FROM sw_names.name_reservation
      WHERE entity_type=p_entity_type
        AND entity_id IS NOT DISTINCT FROM p_entity_id
        AND entity_ref IS NOT DISTINCT FROM p_entity_ref
        AND name_form='canonical'
        AND status='active'
      FOR UPDATE
    LOOP
      UPDATE sw_names.name_reservation
      SET status='superseded'
      WHERE reservation_id=v_old.reservation_id;
      INSERT INTO sw_names.name_event(
        reservation_id,event_code,previous_status,new_status,effective_tick,
        source_ref,actor_ref,reason
      ) VALUES (
        v_old.reservation_id,'superseded','active','superseded',
        p_effective_tick,p_source_ref,p_actor_ref,p_reason
      );
    END LOOP;
  END IF;

  INSERT INTO sw_names.name_reservation(
    entity_type,entity_id,entity_ref,namespace_slot,name_form,
    display_name,normalized_key,normalizer_version,status,ambiguous,
    source_ref,actor_ref,reason,effective_tick,generation_batch_id
  )
  VALUES(
    p_entity_type,p_entity_id,p_entity_ref,v_slot,p_name_form,
    p_display_name,v_key,1,'active',false,
    p_source_ref,p_actor_ref,p_reason,p_effective_tick,p_generation_batch_id
  )
  RETURNING reservation_id INTO v_id;

  RETURN v_id;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.reserve_name(
  p_entity_type text,p_entity_id bigint,p_name_form text,p_display_name text,
  p_source_ref text,p_actor_ref text,p_reason text,p_effective_tick bigint,
  p_generation_batch_id bigint DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE v_key text;
BEGIN
  IF p_entity_type NOT IN ('GEOGRAPHY','PERSON') THEN
    RAISE EXCEPTION 'reserve_name accepts only numeric-ID GEOGRAPHY or PERSON entities'
      USING ERRCODE='22023';
  END IF;
  v_key := sw_names.normalize_name(p_display_name);
  PERFORM pg_advisory_xact_lock(hashtextextended('SW-UNS:'||v_key,0));
  PERFORM sw_names.assert_entity_exists(p_entity_type,p_entity_id,NULL);
  RETURN sw_names.reserve_core(
    p_entity_type,p_entity_id,NULL,p_name_form,p_display_name,
    p_source_ref,p_actor_ref,p_reason,p_effective_tick,p_generation_batch_id
  );
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.reserve_business_name(
  p_business_id text,p_name_form text,p_display_name text,p_source_ref text,
  p_actor_ref text,p_reason text,p_effective_tick bigint,
  p_generation_batch_id bigint DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_key text;
  v_connected boolean;
BEGIN
  IF p_name_form NOT IN ('trading','legal') THEN
    RAISE EXCEPTION 'business name_form must be trading or legal'
      USING ERRCODE='22023';
  END IF;
  IF p_business_id IS NULL OR btrim(p_business_id)='' THEN
    RAISE EXCEPTION 'stable text business ID is required'
      USING ERRCODE='22023';
  END IF;

  v_key := sw_names.normalize_name(p_display_name);
  PERFORM pg_advisory_xact_lock(hashtextextended('SW-UNS:'||v_key,0));

  SELECT connected INTO v_connected
  FROM sw_names.entity_type_contract
  WHERE entity_type='BUSINESS'
  FOR SHARE;
  IF NOT FOUND OR NOT v_connected THEN
    RAISE EXCEPTION 'SW-UNS BUSINESS owner is not connected'
      USING ERRCODE='55000';
  END IF;

  -- Global name lock is deliberately acquired before the owner-row lock.
  PERFORM 1 FROM sw_property.business
  WHERE business_id=p_business_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'business ID does not exist: %',p_business_id
      USING ERRCODE='23503';
  END IF;

  RETURN sw_names.reserve_core(
    'BUSINESS',NULL,p_business_id,p_name_form,p_display_name,
    p_source_ref,p_actor_ref,p_reason,p_effective_tick,p_generation_batch_id
  );
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.reserve_text_entity_name(
  p_entity_type text,p_entity_ref text,p_name_form text,p_display_name text,
  p_source_ref text,p_actor_ref text,p_reason text,p_effective_tick bigint,
  p_generation_batch_id bigint DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE v_key text;
BEGIN
  IF p_entity_type NOT IN ('PROPERTY','BUILDING','PREMISES','ORGANISATION') THEN
    RAISE EXCEPTION 'unsupported text-ID naming entity type %',p_entity_type
      USING ERRCODE='22023';
  END IF;
  IF p_name_form <> 'canonical' THEN
    RAISE EXCEPTION 'text entity canonical reservation requires name_form canonical'
      USING ERRCODE='22023';
  END IF;
  v_key := sw_names.normalize_name(p_display_name);
  PERFORM pg_advisory_xact_lock(hashtextextended('SW-UNS:'||v_key,0));
  PERFORM sw_names.assert_entity_exists(p_entity_type,NULL,p_entity_ref);
  RETURN sw_names.reserve_core(
    p_entity_type,NULL,p_entity_ref,p_name_form,p_display_name,
    p_source_ref,p_actor_ref,p_reason,p_effective_tick,p_generation_batch_id
  );
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.search_name(p_value text)
RETURNS TABLE(
  reservation_id bigint,entity_type text,entity_id bigint,
  name_form text,display_name text,status text,ambiguous boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
  SELECT r.reservation_id,r.entity_type,r.entity_id,r.name_form,
         r.display_name,r.status,
         (count(*) OVER (PARTITION BY r.normalized_key)>1) AS ambiguous
  FROM sw_names.name_reservation r
  WHERE r.normalized_key=sw_names.normalize_name(p_value)
    AND r.status <> 'rejected'
  ORDER BY r.entity_type,r.entity_id,r.entity_ref,r.reservation_id
$fn$;

CREATE OR REPLACE FUNCTION sw_names.search_business_name(p_value text)
RETURNS TABLE(
  reservation_id bigint,entity_type text,entity_ref text,
  name_form text,display_name text,status text,ambiguous boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
  SELECT r.reservation_id,r.entity_type,r.entity_ref,r.name_form,
         r.display_name,r.status,
         (count(*) OVER (PARTITION BY r.normalized_key)>1) AS ambiguous
  FROM sw_names.name_reservation r
  WHERE r.entity_type='BUSINESS'
    AND r.normalized_key=sw_names.normalize_name(p_value)
    AND r.status <> 'rejected'
  ORDER BY r.entity_ref,r.reservation_id
$fn$;

CREATE OR REPLACE FUNCTION sw_names.search_text_entity_name(p_entity_type text,p_value text)
RETURNS TABLE(
  reservation_id bigint,entity_type text,entity_ref text,
  name_form text,display_name text,status text,ambiguous boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
  SELECT r.reservation_id,r.entity_type,r.entity_ref,r.name_form,
         r.display_name,r.status,
         (count(*) OVER (PARTITION BY r.normalized_key)>1) AS ambiguous
  FROM sw_names.name_reservation r
  WHERE r.entity_type=p_entity_type
    AND r.normalized_key=sw_names.normalize_name(p_value)
    AND r.status <> 'rejected'
  ORDER BY r.entity_ref,r.reservation_id
$fn$;

CREATE OR REPLACE FUNCTION sw_names.record_generation_batch(
  p_domain text,p_generator_version smallint,p_normalizer_version smallint,
  p_config_version text,p_seed bigint,p_manifest_sha256 bytea,
  p_candidate_count integer,p_source_ref text,p_actor_ref text,p_reason text
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE v_id bigint; v_count integer;
BEGIN
  IF p_normalizer_version <> 1 OR p_generator_version <= 0
     OR p_candidate_count <= 0 OR octet_length(p_manifest_sha256) <> 32
     OR btrim(p_config_version)='' OR btrim(p_source_ref)=''
     OR btrim(p_actor_ref)='' OR btrim(p_reason)='' THEN
    RAISE EXCEPTION 'invalid or unsupported generation-batch manifest'
      USING ERRCODE='22023';
  END IF;

  INSERT INTO sw_names.generation_batch(
    domain,generator_version,normalizer_version,config_version,seed,
    manifest_sha256,candidate_count,source_ref,actor_ref,reason
  )
  VALUES(
    upper(p_domain),p_generator_version,p_normalizer_version,p_config_version,p_seed,
    p_manifest_sha256,p_candidate_count,p_source_ref,p_actor_ref,p_reason
  )
  ON CONFLICT(domain,generator_version,normalizer_version,config_version,seed,manifest_sha256)
  DO NOTHING
  RETURNING generation_batch_id INTO v_id;

  IF v_id IS NULL THEN
    SELECT generation_batch_id,candidate_count
      INTO v_id,v_count
    FROM sw_names.generation_batch
    WHERE domain=upper(p_domain)
      AND generator_version=p_generator_version
      AND normalizer_version=p_normalizer_version
      AND config_version=p_config_version
      AND seed=p_seed
      AND manifest_sha256=p_manifest_sha256;
    IF v_count <> p_candidate_count THEN
      RAISE EXCEPTION 'generation-batch manifest replay changed candidate count'
        USING ERRCODE='P0001';
    END IF;
  END IF;
  RETURN v_id;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.preflight_generation_batch(
  p_generation_batch_id bigint,p_display_names text[]
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_batch sw_names.generation_batch%ROWTYPE;
  v_count integer;
  v_existing integer;
  v_preflight_xid xid8;
  v_key text;
  v_previous_threshold text;
  v_saltwater_count integer;
BEGIN
  SELECT * INTO v_batch
  FROM sw_names.generation_batch
  WHERE generation_batch_id=p_generation_batch_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'generation batch does not exist: %',p_generation_batch_id
      USING ERRCODE='23503';
  END IF;
  IF v_batch.normalizer_version <> 1 THEN
    RAISE EXCEPTION 'unsupported generation-batch normalizer version %',v_batch.normalizer_version
      USING ERRCODE='22023';
  END IF;
  IF p_display_names IS NULL OR cardinality(p_display_names) <> v_batch.candidate_count THEN
    RAISE EXCEPTION 'preflight candidate count does not match the immutable batch manifest'
      USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(p_display_names) AS x(value) WHERE value IS NULL OR btrim(value)='') THEN
    RAISE EXCEPTION 'generation batch contains an empty candidate'
      USING ERRCODE='22023';
  END IF;

  SELECT count(*) INTO v_saltwater_count
  FROM unnest(p_display_names) AS x(value)
  WHERE sw_names.normalize_name(value)='saltwater';
  IF v_saltwater_count > 0
     AND NOT (v_batch.domain='GEOGRAPHY' AND v_saltwater_count=2) THEN
    RAISE EXCEPTION 'Saltwater may appear only as the two geography root candidates'
      USING ERRCODE='P0001';
  END IF;

  IF EXISTS (
    SELECT 1 FROM (
      SELECT sw_names.normalize_name(value) AS normalized_key,count(*) AS occurrences
      FROM unnest(p_display_names) AS x(value)
      GROUP BY 1 HAVING count(*)>1
    ) d
    WHERE NOT (v_batch.domain='GEOGRAPHY' AND d.normalized_key='saltwater' AND d.occurrences=2)
  ) THEN
    RAISE EXCEPTION 'generation batch contains duplicate normalized names'
      USING ERRCODE='P0001';
  END IF;

  SELECT preflight_xid INTO v_preflight_xid
  FROM sw_names.generation_batch_preflight
  WHERE generation_batch_id=p_generation_batch_id;
  IF FOUND THEN
    IF v_preflight_xid <> pg_current_xact_id() THEN
      RAISE EXCEPTION 'generation batch was preflighted in a different transaction'
        USING ERRCODE='P0001';
    END IF;
    SELECT count(*) INTO v_existing
    FROM sw_names.generation_batch_candidate
    WHERE generation_batch_id=p_generation_batch_id;
    IF v_existing <> cardinality(p_display_names) OR EXISTS (
      SELECT 1
      FROM unnest(p_display_names) WITH ORDINALITY AS p(display_name,ordinal)
      LEFT JOIN sw_names.generation_batch_candidate c
        ON c.generation_batch_id=p_generation_batch_id AND c.ordinal=p.ordinal
      WHERE c.display_name IS DISTINCT FROM p.display_name
    ) THEN
      RAISE EXCEPTION 'generation-batch preflight replay changed candidate content'
        USING ERRCODE='P0001';
    END IF;
    RETURN v_existing;
  END IF;

  SELECT count(*) INTO v_existing
  FROM sw_names.generation_batch_candidate
  WHERE generation_batch_id=p_generation_batch_id;
  IF v_existing <> 0 THEN
    RAISE EXCEPTION 'candidate rows exist without an authoritative preflight record'
      USING ERRCODE='55000';
  END IF;

  -- Lock candidate keys in deterministic order before inspecting the global registry.
  FOR v_key IN
    SELECT DISTINCT sw_names.normalize_name(value)
    FROM unnest(p_display_names) AS x(value)
    ORDER BY 1
  LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('SW-UNS:'||v_key,0));
  END LOOP;

  INSERT INTO sw_names.generation_batch_candidate(
    generation_batch_id,ordinal,display_name
  )
  SELECT p_generation_batch_id,ordinal,display_name
  FROM unnest(p_display_names) WITH ORDINALITY AS p(display_name,ordinal);

  IF EXISTS (
    SELECT 1
    FROM sw_names.generation_batch_candidate c
    JOIN sw_names.name_reservation r
      ON r.namespace_slot='GLOBAL'
     AND r.normalized_key=c.normalized_key
     AND r.status <> 'rejected'
    WHERE c.generation_batch_id=p_generation_batch_id
      AND NOT (v_batch.domain='GEOGRAPHY' AND c.normalized_key='saltwater')
  ) THEN
    RAISE EXCEPTION 'generation batch contains an exact name already reserved globally'
      USING ERRCODE='P0001';
  END IF;

  PERFORM sw_names.similarity('','');
  v_previous_threshold := current_setting('pg_trgm.similarity_threshold');
  PERFORM set_config('pg_trgm.similarity_threshold','0.90',true);

  IF EXISTS (
    SELECT 1
    FROM sw_names.generation_batch_candidate c
    JOIN sw_names.name_reservation r
      ON r.namespace_slot='GLOBAL'
     AND r.status <> 'rejected'
     AND r.normalized_key <> c.normalized_key
     AND r.normalized_key OPERATOR(sw_names.%) c.normalized_key
     AND sw_names.similarity(r.normalized_key,c.normalized_key) >= 0.90
    WHERE c.generation_batch_id=p_generation_batch_id
      AND NOT (v_batch.domain='GEOGRAPHY' AND c.normalized_key='saltwater')
  ) OR EXISTS (
    SELECT 1
    FROM sw_names.generation_batch_candidate a
    JOIN sw_names.generation_batch_candidate b
      ON b.generation_batch_id=a.generation_batch_id
     AND a.ordinal < b.ordinal
     AND a.normalized_key <> b.normalized_key
     AND a.normalized_key OPERATOR(sw_names.%) b.normalized_key
     AND sw_names.similarity(a.normalized_key,b.normalized_key) >= 0.90
    WHERE a.generation_batch_id=p_generation_batch_id
  ) THEN
    PERFORM set_config('pg_trgm.similarity_threshold',v_previous_threshold,true);
    RAISE EXCEPTION 'generation batch contains a near-duplicate name requiring review'
      USING ERRCODE='P0001';
  END IF;

  PERFORM set_config('pg_trgm.similarity_threshold',v_previous_threshold,true);
  SELECT count(*) INTO v_count
  FROM sw_names.generation_batch_candidate
  WHERE generation_batch_id=p_generation_batch_id;

  INSERT INTO sw_names.generation_batch_preflight(
    generation_batch_id,preflight_xid,candidate_count
  ) VALUES(
    p_generation_batch_id,pg_current_xact_id(),v_count
  );

  RETURN v_count;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.add_alias(
  p_entity_type text,p_entity_id bigint,p_alias text,p_source_ref text,
  p_actor_ref text,p_reason text,p_effective_tick bigint
)
RETURNS bigint
LANGUAGE sql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
  SELECT sw_names.reserve_name(
    p_entity_type,p_entity_id,'alias',p_alias,p_source_ref,p_actor_ref,
    p_reason,p_effective_tick,NULL
  )
$fn$;

CREATE OR REPLACE FUNCTION sw_names.change_status(
  p_reservation_id bigint,p_event_code text,p_effective_tick bigint,
  p_source_ref text,p_actor_ref text,p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
DECLARE
  v_entity_type text;
  v_entity_id bigint;
  v_entity_ref text;
  v_key text;
  v_name_form text;
  v_old_status text;
  v_new_status text;
  v_owner record;
BEGIN
  SELECT entity_type,entity_id,entity_ref,normalized_key,name_form
    INTO v_entity_type,v_entity_id,v_entity_ref,v_key,v_name_form
  FROM sw_names.name_reservation
  WHERE reservation_id=p_reservation_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'name reservation does not exist: %',p_reservation_id
      USING ERRCODE='23503';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('SW-UNS:'||v_key,0));
  PERFORM sw_names.assert_entity_exists(v_entity_type,v_entity_id,v_entity_ref);

  SELECT status INTO v_old_status
  FROM sw_names.name_reservation
  WHERE reservation_id=p_reservation_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'name reservation disappeared during status change'
      USING ERRCODE='40001';
  END IF;

  CASE p_event_code
    WHEN 'reactivated' THEN v_new_status := 'active';
    WHEN 'retired' THEN v_new_status := 'retired';
    WHEN 'rejected' THEN v_new_status := 'rejected';
    WHEN 'superseded' THEN v_new_status := 'superseded';
    WHEN 'corrected' THEN v_new_status := 'superseded';
    ELSE
      RAISE EXCEPTION 'unsupported name status event %',p_event_code
        USING ERRCODE='22023';
  END CASE;

  IF p_event_code='reactivated' AND v_old_status NOT IN ('superseded','retired') THEN
    RAISE EXCEPTION 'only superseded or retired reservations can be reactivated'
      USING ERRCODE='55000';
  ELSIF p_event_code <> 'reactivated' AND v_old_status <> 'active' THEN
    RAISE EXCEPTION 'only active reservations can transition to %',v_new_status
      USING ERRCODE='55000';
  END IF;

  IF p_event_code='reactivated' AND v_name_form='canonical' THEN
    FOR v_owner IN
      SELECT reservation_id
      FROM sw_names.name_reservation
      WHERE entity_type=v_entity_type
        AND entity_id IS NOT DISTINCT FROM v_entity_id
        AND entity_ref IS NOT DISTINCT FROM v_entity_ref
        AND name_form='canonical'
        AND status='active'
        AND reservation_id<>p_reservation_id
      FOR UPDATE
    LOOP
      UPDATE sw_names.name_reservation
      SET status='superseded'
      WHERE reservation_id=v_owner.reservation_id;
      INSERT INTO sw_names.name_event(
        reservation_id,event_code,previous_status,new_status,effective_tick,
        source_ref,actor_ref,reason
      ) VALUES(
        v_owner.reservation_id,'superseded','active','superseded',
        p_effective_tick,p_source_ref,p_actor_ref,p_reason
      );
    END LOOP;
  END IF;

  UPDATE sw_names.name_reservation
  SET status=v_new_status
  WHERE reservation_id=p_reservation_id;

  INSERT INTO sw_names.name_event(
    reservation_id,event_code,previous_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  ) VALUES(
    p_reservation_id,p_event_code,v_old_status,v_new_status,
    p_effective_tick,p_source_ref,p_actor_ref,p_reason
  );
END
$fn$;

CREATE OR REPLACE FUNCTION sw_names.latest_status(p_reservation_id bigint)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog,sw_names
AS $fn$
  SELECT COALESCE(
    (SELECT e.new_status FROM sw_names.name_event e
     WHERE e.reservation_id=p_reservation_id
     ORDER BY e.name_event_id DESC LIMIT 1),
    (SELECT r.status FROM sw_names.name_reservation r
     WHERE r.reservation_id=p_reservation_id)
  )
$fn$;

REVOKE ALL ON FUNCTION sw_names.assert_entity_exists(text,bigint,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.is_saltwater_root(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.guard_name_reservation_insert() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.append_name_reservation_event() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.guard_name_reservation_mutation() FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.reserve_core(text,bigint,text,text,text,text,text,text,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.reserve_business_name(text,text,text,text,text,text,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.reserve_text_entity_name(text,text,text,text,text,text,text,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.search_name(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.search_business_name(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.search_text_entity_name(text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.record_generation_batch(text,smallint,smallint,text,bigint,bytea,integer,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.preflight_generation_batch(bigint,text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.add_alias(text,bigint,text,text,text,text,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.change_status(bigint,text,bigint,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_names.latest_status(bigint) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint),
  sw_names.reserve_business_name(text,text,text,text,text,text,bigint,bigint),
  sw_names.reserve_text_entity_name(text,text,text,text,text,text,text,bigint,bigint),
  sw_names.record_generation_batch(text,smallint,smallint,text,bigint,bytea,integer,text,text,text),
  sw_names.preflight_generation_batch(bigint,text[]),
  sw_names.add_alias(text,bigint,text,text,text,text,bigint),
  sw_names.change_status(bigint,text,bigint,text,text,text)
TO sw_game_command;

GRANT SELECT ON sw_names.generation_batch_preflight TO sw_schema_verifier;

GRANT EXECUTE ON FUNCTION sw_names.search_name(text),
  sw_names.search_business_name(text),
  sw_names.search_text_entity_name(text,text),
  sw_names.latest_status(bigint)
TO sw_game_readonly,sw_game_command;

GRANT EXECUTE ON FUNCTION sw_names.search_name(text),
  sw_names.search_business_name(text),
  sw_names.search_text_entity_name(text,text),
  sw_names.latest_status(bigint)
TO sw_schema_verifier;

RESET ROLE;
COMMIT;

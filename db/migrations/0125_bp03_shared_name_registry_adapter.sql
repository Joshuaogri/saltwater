-- Saltwater migration 0125: shared name registry adapter for clean BP03 identities.
-- Preserve the existing registry policy while recognizing canonical identities in sw_bp03.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_names.name_reservation') IS NULL
     OR to_regclass('sw_names.name_event') IS NULL
     OR to_regprocedure('sw_names.normalize_name(text)') IS NULL
     OR to_regclass('sw_bp03.person') IS NULL THEN
    RAISE EXCEPTION 'BP03 name adapter requires the shared registry and clean BP03 person table';
  END IF;
  IF to_regprocedure('sw_names.guard_reservation()') IS NULL THEN
    RAISE EXCEPTION 'shared name reservation guard is missing';
  END IF;
END
$preflight$;

-- Keep the global exact/fuzzy uniqueness, batch-manifest, geographic-root,
-- canonical-name and namespace rules. Only the PERSON identity lookup changes:
-- the clean BP03 table is authoritative when present, with legacy lookup retained
-- for identities that have not yet been transferred.
CREATE OR REPLACE FUNCTION sw_names.guard_reservation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_names,sw_geo,sw_people,sw_bp03,sw_core
AS $function$
DECLARE v_code text; v_kind smallint; v_person_exists boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(725101001::bigint);
  IF NEW.normalized_key <> sw_names.normalize_name(NEW.display_name) THEN
    RAISE EXCEPTION 'normalized key does not match the authoritative normalizer';
  END IF;

  IF NEW.entity_type='GEOGRAPHY' THEN
    PERFORM 1 FROM sw_geo.entity WHERE spatial_id=NEW.entity_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'geography identity does not exist'; END IF;
  ELSIF NEW.entity_type='PERSON' THEN
    v_person_exists := false;
    IF to_regclass('sw_bp03.person') IS NOT NULL THEN
      PERFORM 1 FROM sw_bp03.person WHERE person_id=NEW.entity_id FOR UPDATE;
      v_person_exists := FOUND;
    END IF;
    IF NOT v_person_exists AND to_regclass('sw_people.person') IS NOT NULL THEN
      PERFORM 1 FROM sw_people.person WHERE person_id=NEW.entity_id FOR UPDATE;
      v_person_exists := FOUND;
    END IF;
    IF NOT v_person_exists THEN RAISE EXCEPTION 'person identity does not exist'; END IF;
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

COMMIT;

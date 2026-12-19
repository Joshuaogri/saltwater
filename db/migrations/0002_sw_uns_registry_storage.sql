-- SW-UNS storage and normalization baseline.
-- pg_trgm is installed only in the owned sw_names schema; no world data is seeded.
-- This migration creates no entity records and imports no canon/population/business data.
BEGIN;

DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname='sw_names') THEN
    RAISE EXCEPTION 'sw_names schema already exists outside the fresh migration history';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_names_owner') THEN
    RAISE EXCEPTION 'sw_names_owner role already exists outside the fresh migration history';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_trgm') THEN
    RAISE EXCEPTION 'pg_trgm is already installed; refusing an untracked extension';
  END IF;
END
$guard$;

SET LOCAL ROLE sw_migration_executor;
CREATE ROLE sw_names_owner
  NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
-- PostgreSQL grants the CREATEROLE creator an implicit ADMIN membership
-- (no SET option). Add the separate SET-only membership needed for DDL.
GRANT sw_names_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;
RESET ROLE;

-- pg_trgm is a trusted, relocatable provider-supported extension. Grant database
-- CREATE only for the extension installation, then revoke it before commit.
DO $grant_extension_create$
BEGIN
  EXECUTE format(
    'GRANT CREATE ON DATABASE %I TO sw_names_owner',
    current_database()
  );
END
$grant_extension_create$;

CREATE SCHEMA sw_names AUTHORIZATION sw_names_owner;

SET LOCAL ROLE sw_names_owner;
CREATE EXTENSION pg_trgm WITH SCHEMA sw_names;
RESET ROLE;

DO $revoke_extension_create$
BEGIN
  EXECUTE format(
    'REVOKE CREATE ON DATABASE %I FROM sw_names_owner',
    current_database()
  );
END
$revoke_extension_create$;

SET LOCAL ROLE sw_names_owner;

CREATE FUNCTION sw_names.normalize_name(p_value text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
STRICT
PARALLEL SAFE
SET search_path = pg_catalog
AS $normalize$
DECLARE
  v_value text;
BEGIN
  v_value := normalize(p_value, NFKC);
  IF v_value ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'name contains a control character'
      USING ERRCODE='22023';
  END IF;

  v_value := casefold(v_value COLLATE "und-x-icu");
  v_value := translate(v_value, chr(39) || '‘’‚‛ʼ', '');
  v_value := translate(v_value, '‐‑‒–—−-', '       ');
  v_value := translate(v_value, '“”„‟', '    ');
  v_value := regexp_replace(v_value COLLATE "und-x-icu", '[^[:alnum:]_]+', ' ', 'g');
  v_value := btrim(regexp_replace(v_value, '[[:space:]]+', ' ', 'g'));

  IF v_value = '' THEN
    RAISE EXCEPTION 'name has no searchable characters'
      USING ERRCODE='22023';
  END IF;

  IF v_value ~ '(^| )rd$' THEN
    v_value := regexp_replace(v_value, ' rd$', ' road');
  ELSIF v_value ~ '(^| )st$' THEN
    v_value := regexp_replace(v_value, ' st$', ' street');
  ELSIF v_value ~ '(^| )ave$' THEN
    v_value := regexp_replace(v_value, ' ave$', ' avenue');
  ELSIF v_value ~ '(^| )av$' THEN
    v_value := regexp_replace(v_value, ' av$', ' avenue');
  ELSIF v_value ~ '(^| )cres$' THEN
    v_value := regexp_replace(v_value, ' cres$', ' crescent');
  ELSIF v_value ~ '(^| )cl$' THEN
    v_value := regexp_replace(v_value, ' cl$', ' close');
  ELSIF v_value ~ '(^| )ln$' THEN
    v_value := regexp_replace(v_value, ' ln$', ' lane');
  ELSIF v_value ~ '(^| )dr$' THEN
    v_value := regexp_replace(v_value, ' dr$', ' drive');
  ELSIF v_value ~ '(^| )sq$' THEN
    v_value := regexp_replace(v_value, ' sq$', ' square');
  ELSIF v_value ~ '(^| )pl$' THEN
    v_value := regexp_replace(v_value, ' pl$', ' place');
  ELSIF v_value ~ '(^| )ct$' THEN
    v_value := regexp_replace(v_value, ' ct$', ' court');
  END IF;

  RETURN v_value;
END
$normalize$;

CREATE TABLE sw_names.entity_type_contract (
  entity_type text PRIMARY KEY,
  owner_blueprint text NOT NULL,
  owner_schema text NOT NULL,
  owner_relation text NOT NULL,
  identity_column text NOT NULL,
  identity_kind text NOT NULL CHECK (identity_kind IN ('numeric','text')),
  connected boolean NOT NULL DEFAULT false,
  disabled_reason text,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (connected OR disabled_reason IS NOT NULL)
);

INSERT INTO sw_names.entity_type_contract
  (entity_type,owner_blueprint,owner_schema,owner_relation,identity_column,identity_kind,connected,disabled_reason)
VALUES
  ('GEOGRAPHY','BP02','sw_geo','entity','spatial_id','numeric',false,'Awaiting fresh BP02 owner schema and stable source-ID mapping'),
  ('PERSON','BP03','sw_people','person','person_id','numeric',false,'Awaiting fresh BP03 person identity schema'),
  ('BUSINESS','BP04','sw_property','business','business_id','text',false,'Awaiting approved BP04 business owner schema'),
  ('PROPERTY','BP04','sw_property','property','property_id','text',false,'Awaiting approved BP04 property owner schema'),
  ('BUILDING','BP04','sw_property','building','building_id','text',false,'Awaiting approved BP04 building owner schema'),
  ('PREMISES','BP04','sw_property','premises','premises_id','text',false,'Awaiting approved BP04 premises owner schema'),
  ('ORGANISATION','BP04','sw_property','organisation','organisation_id','text',false,'Awaiting approved organisation owner schema');

CREATE TABLE sw_names.generation_batch (
  generation_batch_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  domain text NOT NULL CHECK (domain ~ '^[A-Z][A-Z0-9_]{1,31}$'),
  generator_version smallint NOT NULL CHECK (generator_version > 0),
  normalizer_version smallint NOT NULL CHECK (normalizer_version > 0),
  config_version text NOT NULL CHECK (btrim(config_version) <> ''),
  seed bigint NOT NULL,
  manifest_sha256 bytea NOT NULL CHECK (octet_length(manifest_sha256)=32),
  candidate_count integer NOT NULL CHECK (candidate_count > 0),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (domain,generator_version,normalizer_version,config_version,seed,manifest_sha256)
);

CREATE TABLE sw_names.generation_batch_candidate (
  generation_batch_id bigint NOT NULL
    REFERENCES sw_names.generation_batch(generation_batch_id) ON DELETE RESTRICT,
  ordinal integer NOT NULL CHECK (ordinal > 0),
  display_name text NOT NULL CHECK (btrim(display_name) <> ''),
  normalized_key text GENERATED ALWAYS AS (sw_names.normalize_name(display_name)) STORED,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (generation_batch_id,ordinal),
  UNIQUE (generation_batch_id,normalized_key)
);

CREATE TABLE sw_names.name_reservation (
  reservation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entity_type text NOT NULL
    REFERENCES sw_names.entity_type_contract(entity_type) ON DELETE RESTRICT,
  entity_id bigint,
  entity_ref text,
  namespace_slot text NOT NULL DEFAULT 'GLOBAL'
    CHECK (namespace_slot IN ('GLOBAL','SOVEREIGN_ROOT')),
  name_form text NOT NULL CHECK (
    name_form IN ('canonical','preferred','alias','trading','legal','former','call_sign')
  ),
  display_name text NOT NULL CHECK (btrim(display_name) <> '' AND length(display_name) <= 240),
  normalized_key text NOT NULL,
  normalizer_version smallint NOT NULL DEFAULT 1 CHECK (normalizer_version > 0),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','superseded','retired','rejected')),
  ambiguous boolean NOT NULL DEFAULT false,
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  effective_tick bigint NOT NULL DEFAULT 0 CHECK (effective_tick >= 0),
  generation_batch_id bigint
    REFERENCES sw_names.generation_batch(generation_batch_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (
    (entity_type IN ('GEOGRAPHY','PERSON') AND entity_id IS NOT NULL AND entity_ref IS NULL)
    OR
    (entity_type IN ('BUSINESS','PROPERTY','BUILDING','PREMISES','ORGANISATION')
      AND entity_id IS NULL AND entity_ref IS NOT NULL AND btrim(entity_ref) <> '')
  ),
  CHECK (normalized_key = sw_names.normalize_name(display_name)),
  CHECK (
    (namespace_slot='GLOBAL' AND normalized_key <> 'saltwater')
    OR
    (namespace_slot='SOVEREIGN_ROOT' AND normalized_key='saltwater' AND entity_type='GEOGRAPHY')
  )
);

CREATE TABLE sw_names.name_event (
  name_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reservation_id bigint NOT NULL
    REFERENCES sw_names.name_reservation(reservation_id) ON DELETE RESTRICT,
  event_code text NOT NULL
    CHECK (event_code IN ('reserved','superseded','reactivated','retired','rejected','alias_added','corrected')),
  previous_status text,
  new_status text NOT NULL
    CHECK (new_status IN ('active','superseded','retired','rejected')),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  source_ref text NOT NULL CHECK (btrim(source_ref) <> ''),
  actor_ref text NOT NULL CHECK (btrim(actor_ref) <> ''),
  reason text NOT NULL CHECK (btrim(reason) <> ''),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE UNIQUE INDEX name_reservation_global_key_uq
  ON sw_names.name_reservation(normalized_key)
  WHERE status <> 'rejected' AND namespace_slot='GLOBAL';

CREATE UNIQUE INDEX name_reservation_saltwater_root_uq
  ON sw_names.name_reservation(entity_type,entity_id)
  WHERE status <> 'rejected' AND namespace_slot='SOVEREIGN_ROOT';

CREATE UNIQUE INDEX name_reservation_active_canonical_numeric_uq
  ON sw_names.name_reservation(entity_type,entity_id)
  WHERE status='active' AND name_form='canonical' AND entity_id IS NOT NULL;

CREATE UNIQUE INDEX name_reservation_active_canonical_text_uq
  ON sw_names.name_reservation(entity_type,entity_ref)
  WHERE status='active' AND name_form='canonical' AND entity_ref IS NOT NULL;

CREATE INDEX name_reservation_normalized_key_btree_idx
  ON sw_names.name_reservation(normalized_key);

CREATE INDEX name_reservation_normalized_key_trgm_idx
  ON sw_names.name_reservation USING gin(normalized_key sw_names.gin_trgm_ops);

CREATE INDEX name_reservation_numeric_owner_idx
  ON sw_names.name_reservation(entity_type,entity_id,name_form,status)
  WHERE entity_id IS NOT NULL;

CREATE INDEX name_reservation_text_owner_idx
  ON sw_names.name_reservation(entity_type,entity_ref,name_form,status)
  WHERE entity_ref IS NOT NULL;

CREATE INDEX name_event_reservation_order_idx
  ON sw_names.name_event(reservation_id,name_event_id);

CREATE INDEX generation_batch_candidate_key_idx
  ON sw_names.generation_batch_candidate(normalized_key);

CREATE VIEW sw_names.registry
WITH (security_barrier=true)
AS
SELECT reservation_id,entity_type,entity_id,entity_ref,namespace_slot,
       name_form,display_name,normalized_key,normalizer_version,status,
       ambiguous,source_ref,actor_ref,reason,effective_tick,
       generation_batch_id,created_at
FROM sw_names.name_reservation
WHERE status <> 'rejected';

CREATE FUNCTION sw_names.reject_append_only_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $append_only$
BEGIN
  RAISE EXCEPTION '% is append-only; % is prohibited',
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, TG_OP
    USING ERRCODE='55000';
END
$append_only$;

CREATE FUNCTION sw_names.guard_name_reservation_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $reservation_guard$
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
    RAISE EXCEPTION 'name reservation identity and spelling are immutable'
      USING ERRCODE='55000';
  END IF;
  RETURN NEW;
END
$reservation_guard$;

CREATE TRIGGER name_event_append_only
BEFORE UPDATE OR DELETE ON sw_names.name_event
FOR EACH ROW EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER name_event_no_truncate
BEFORE TRUNCATE ON sw_names.name_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER generation_batch_append_only
BEFORE UPDATE OR DELETE ON sw_names.generation_batch
FOR EACH ROW EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER generation_batch_no_truncate
BEFORE TRUNCATE ON sw_names.generation_batch
FOR EACH STATEMENT EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER generation_batch_candidate_append_only
BEFORE UPDATE OR DELETE ON sw_names.generation_batch_candidate
FOR EACH ROW EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER generation_batch_candidate_no_truncate
BEFORE TRUNCATE ON sw_names.generation_batch_candidate
FOR EACH STATEMENT EXECUTE FUNCTION sw_names.reject_append_only_mutation();

CREATE TRIGGER name_reservation_no_update_delete
BEFORE UPDATE OR DELETE ON sw_names.name_reservation
FOR EACH ROW EXECUTE FUNCTION sw_names.guard_name_reservation_mutation();

CREATE TRIGGER name_reservation_no_truncate
BEFORE TRUNCATE ON sw_names.name_reservation
FOR EACH STATEMENT EXECUTE FUNCTION sw_names.reject_append_only_mutation();

REVOKE ALL ON SCHEMA sw_names FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_names TO sw_game_command,sw_game_readonly,sw_schema_verifier;
REVOKE ALL ON ALL TABLES IN SCHEMA sw_names FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_names FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION sw_names.normalize_name(text) FROM PUBLIC;

GRANT SELECT ON
  sw_names.entity_type_contract,
  sw_names.generation_batch,
  sw_names.generation_batch_candidate,
  sw_names.name_reservation,
  sw_names.name_event
TO sw_schema_verifier;
GRANT SELECT ON sw_names.registry TO sw_schema_verifier;

GRANT EXECUTE ON FUNCTION sw_names.normalize_name(text)
TO sw_game_command,sw_game_readonly,sw_schema_verifier;

ALTER DEFAULT PRIVILEGES FOR ROLE sw_names_owner IN SCHEMA sw_names
  REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_names_owner IN SCHEMA sw_names
  REVOKE ALL ON SEQUENCES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE sw_names_owner IN SCHEMA sw_names
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

RESET ROLE;

COMMIT;

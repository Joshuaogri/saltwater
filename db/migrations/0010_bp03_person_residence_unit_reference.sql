-- BP03 append-only residence records with exact BP04 dwelling-unit source references.
-- BP02 address and BP04 unit identity remain owned by their respective source blueprints.
BEGIN;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_geo_owner;
GRANT USAGE ON SCHEMA sw_geo TO sw_people_owner;
GRANT SELECT,REFERENCES ON sw_geo.bp02_address TO sw_people_owner;
GRANT SELECT ON sw_geo.bp02_parcel TO sw_people_owner;
GRANT USAGE ON SCHEMA sw_geo TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT SELECT ON sw_geo.bp02_address,sw_geo.bp02_parcel,sw_geo.bp02_release TO sw_game_command,sw_game_readonly,sw_schema_verifier;
RESET ROLE;

SET LOCAL ROLE sw_people_owner;
CREATE TABLE sw_people.person_residence_record (
  residence_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_people.person(person_id) ON DELETE RESTRICT,
  residence_kind text NOT NULL CHECK(residence_kind IN ('permanent','temporary','institutional')),
  address_source_id text NOT NULL REFERENCES sw_geo.bp02_address(source_id) ON DELETE RESTRICT,
  bp04_source_dataset_id text,
  bp04_unit_source_id text,
  bp04_property_source_id text,
  bp04_building_source_id text,
  bp04_premises_source_id text,
  bp04_address_id text,
  bp04_source_candidate_parcel_id text,
  bp04_address_source_ref text,
  bp02_parcel_source_id text,
  bp04_property_world_sha256 text,
  bp03_allocation_manifest_sha256 text,
  allocation_ref text,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 240),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  supersedes_residence_id bigint REFERENCES sw_people.person_residence_record(residence_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  UNIQUE(supersedes_residence_id),
  CHECK(supersedes_residence_id IS NULL OR supersedes_residence_id<>residence_id),
  CHECK (
    residence_kind<>'permanent'
    OR (
      bp04_source_dataset_id='SW-PROPERTY-WORLD-V1'
      AND length(btrim(bp04_unit_source_id))>0
      AND length(btrim(bp04_property_source_id))>0
      AND length(btrim(bp04_building_source_id))>0
      AND length(btrim(bp04_premises_source_id))>0
      AND length(btrim(bp04_address_id))>0
      AND length(btrim(bp04_source_candidate_parcel_id))>0
      AND length(btrim(bp04_address_source_ref))>0
      AND length(btrim(bp02_parcel_source_id))>0
      AND bp04_property_world_sha256 ~ '^[0-9a-f]{64}$'
      AND bp03_allocation_manifest_sha256 ~ '^[0-9a-f]{64}$'
      AND allocation_ref IS NOT NULL
    )
  )
);
CREATE INDEX person_residence_person_tick_idx
  ON sw_people.person_residence_record(person_id,effective_tick DESC,residence_id DESC);
CREATE INDEX person_residence_bp04_unit_idx
  ON sw_people.person_residence_record(bp04_unit_source_id)
  WHERE bp04_unit_source_id IS NOT NULL;
CREATE INDEX person_residence_bp02_address_idx
  ON sw_people.person_residence_record(address_source_id);

CREATE FUNCTION sw_people.reject_residence_mutation() RETURNS trigger
LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'person residence records are append-only; record a superseding residence instead'; END
$guard$;
CREATE TRIGGER person_residence_append_only
BEFORE UPDATE OR DELETE ON sw_people.person_residence_record
FOR EACH ROW EXECUTE FUNCTION sw_people.reject_residence_mutation();
CREATE TRIGGER person_residence_no_truncate
BEFORE TRUNCATE ON sw_people.person_residence_record
FOR EACH STATEMENT EXECUTE FUNCTION sw_people.reject_residence_mutation();

CREATE VIEW sw_people.person_residence AS
SELECT r.residence_id,r.person_id,r.residence_kind,
  CASE WHEN EXISTS(
    SELECT 1 FROM sw_people.person_residence_record successor
    WHERE successor.supersedes_residence_id=r.residence_id
  ) THEN 'historical' ELSE 'current' END AS residence_status,
  r.address_source_id,r.bp04_source_dataset_id,r.bp04_unit_source_id,
  r.bp04_property_source_id,r.bp04_building_source_id,r.bp04_premises_source_id,
  r.bp04_address_id,r.bp04_source_candidate_parcel_id,r.bp04_address_source_ref,
  r.bp02_parcel_source_id,r.bp04_property_world_sha256,r.bp03_allocation_manifest_sha256,
  r.allocation_ref,r.source_ref,r.actor_ref,r.reason,r.effective_tick,r.last_event_id,
  r.supersedes_residence_id,r.recorded_at
FROM sw_people.person_residence_record r;

CREATE VIEW sw_people.person_residence_current AS
SELECT r.* FROM sw_people.person_residence r WHERE r.residence_status='current';

CREATE FUNCTION sw_people.set_person_residence(
 p_person_id integer,
 p_bp02_address_source_id text,
 p_residence_kind text,
 p_source_ref text,
 p_actor_ref text,
 p_reason text,
 p_bp04_unit_source_id text,
 p_bp04_property_source_id text,
 p_bp04_building_source_id text,
 p_bp04_premises_source_id text,
 p_bp04_address_id text,
 p_bp04_source_candidate_parcel_id text,
 p_bp04_address_source_ref text,
 p_bp02_parcel_source_id text,
 p_bp04_property_world_sha256 text,
 p_bp03_allocation_manifest_sha256 text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_people,sw_runtime,sw_core,sw_geo
AS $fn$
DECLARE
  v_person integer;
  v_population sw_people.population_state%ROWTYPE;
  v_address sw_geo.bp02_address%ROWTYPE;
  v_parcel sw_geo.bp02_parcel%ROWTYPE;
  v_existing sw_people.person_residence_record%ROWTYPE;
  v_current sw_people.person_residence_record%ROWTYPE;
  v_supersedes bigint;
  v_tick bigint;
  v_event_id bigint;
  v_residence_id bigint;
  v_allocation_ref text;
  v_key text;
BEGIN
  IF p_person_id IS NULL
    OR p_bp02_address_source_id IS NULL OR length(btrim(p_bp02_address_source_id)) NOT BETWEEN 1 AND 160
    OR p_residence_kind NOT IN ('permanent','temporary','institutional')
    OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
    OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
    OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
    RAISE EXCEPTION 'person, address, residence kind and bounded provenance are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP03:RESIDENCE:'||p_person_id,0));
  SELECT person_id INTO v_person FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
  SELECT * INTO v_population FROM sw_people.population_state WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND OR v_population.life_status<>1 THEN
    RAISE EXCEPTION 'only a living canonical person can receive a residence';
  END IF;
  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;

  SELECT * INTO v_address FROM sw_geo.bp02_address WHERE source_id=p_bp02_address_source_id;
  IF NOT FOUND OR v_address.operational_status<>'ACTIVE_IN_GAME' THEN
    RAISE EXCEPTION 'residence BP02 address is missing or not active in the accepted geography';
  END IF;

  IF p_residence_kind='permanent' THEN
    IF p_bp04_unit_source_id IS NULL OR length(btrim(p_bp04_unit_source_id))=0
      OR p_bp04_property_source_id IS NULL OR length(btrim(p_bp04_property_source_id))=0
      OR p_bp04_building_source_id IS NULL OR length(btrim(p_bp04_building_source_id))=0
      OR p_bp04_premises_source_id IS NULL OR length(btrim(p_bp04_premises_source_id))=0
      OR p_bp04_address_id IS NULL OR length(btrim(p_bp04_address_id))=0
      OR p_bp04_source_candidate_parcel_id IS NULL OR length(btrim(p_bp04_source_candidate_parcel_id))=0
      OR p_bp04_address_source_ref IS NULL OR length(btrim(p_bp04_address_source_ref))=0
      OR p_bp02_parcel_source_id IS NULL OR length(btrim(p_bp02_parcel_source_id))=0
      OR p_bp04_property_world_sha256 IS NULL OR p_bp04_property_world_sha256 !~ '^[0-9a-f]{64}$'
      OR p_bp03_allocation_manifest_sha256 IS NULL OR p_bp03_allocation_manifest_sha256 !~ '^[0-9a-f]{64}$' THEN
      RAISE EXCEPTION 'permanent residence requires a complete BP04 dwelling reference and source hashes';
    END IF;
    IF p_bp04_address_source_ref<>'SW-GEO-V1:'||p_bp04_source_candidate_parcel_id THEN
      RAISE EXCEPTION 'BP04 address source provenance does not match its candidate parcel';
    END IF;
    IF v_address.parcel_source_id<>p_bp02_parcel_source_id
      OR v_address.record->>'source_address_id'<>p_bp04_address_id
      OR v_address.record->>'source_candidate_parcel_id'<>p_bp04_source_candidate_parcel_id
      OR v_address.record->'source_address_attributes'->>'source_ref'<>p_bp04_address_source_ref THEN
      RAISE EXCEPTION 'BP02 address does not match the supplied BP04 address/parcel crosswalk';
    END IF;
    SELECT * INTO v_parcel FROM sw_geo.bp02_parcel WHERE source_id=p_bp02_parcel_source_id;
    IF NOT FOUND OR v_parcel.operational_status<>'ACTIVE_IN_GAME'
      OR v_parcel.record->>'source_candidate_parcel_id'<>p_bp04_source_candidate_parcel_id THEN
      RAISE EXCEPTION 'BP02 parcel does not match the supplied BP04 property source';
    END IF;
    v_allocation_ref:=CASE
      WHEN left(p_source_ref,length('SW-BP03:OPENING-RESIDENCE:'))='SW-BP03:OPENING-RESIDENCE:'
      THEN substr(p_source_ref,length('SW-BP03:OPENING-RESIDENCE:')+1)
      ELSE NULL END;
  END IF;

  SELECT * INTO v_existing FROM sw_people.person_residence_record WHERE source_ref=p_source_ref;
  IF FOUND THEN
    IF ROW(v_existing.person_id,v_existing.residence_kind,v_existing.address_source_id,
      v_existing.bp04_unit_source_id,v_existing.bp04_property_source_id,v_existing.bp04_building_source_id,
      v_existing.bp04_premises_source_id,v_existing.bp04_address_id,v_existing.bp04_source_candidate_parcel_id,
      v_existing.bp04_address_source_ref,v_existing.bp02_parcel_source_id,
      v_existing.bp04_property_world_sha256,v_existing.bp03_allocation_manifest_sha256)
      IS DISTINCT FROM ROW(p_person_id,p_residence_kind,p_bp02_address_source_id,
      p_bp04_unit_source_id,p_bp04_property_source_id,p_bp04_building_source_id,
      p_bp04_premises_source_id,p_bp04_address_id,p_bp04_source_candidate_parcel_id,
      p_bp04_address_source_ref,p_bp02_parcel_source_id,
      p_bp04_property_world_sha256,p_bp03_allocation_manifest_sha256) THEN
      RAISE EXCEPTION 'residence source_ref already exists with different dwelling/address data';
    END IF;
    RETURN v_existing.residence_id;
  END IF;

  SELECT * INTO v_current
  FROM sw_people.person_residence_record r
  WHERE r.person_id=p_person_id
    AND NOT EXISTS (
      SELECT 1 FROM sw_people.person_residence_record successor
      WHERE successor.supersedes_residence_id=r.residence_id
    )
  ORDER BY r.residence_id DESC
  LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    IF ROW(v_current.residence_kind,v_current.address_source_id,v_current.bp04_unit_source_id,
      v_current.bp04_property_world_sha256)
      IS NOT DISTINCT FROM ROW(p_residence_kind,p_bp02_address_source_id,p_bp04_unit_source_id,p_bp04_property_world_sha256) THEN
      RETURN v_current.residence_id;
    END IF;
    v_supersedes:=v_current.residence_id;
  ELSE
    v_supersedes:=NULL;
  END IF;

  v_key:='SW-BP03:RESIDENCE:'||p_person_id||':'||md5(p_source_ref);
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key)
  SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
    jsonb_build_object('operation','person_residence_recorded','residence_kind',p_residence_kind,
      'bp04_unit_source_id',p_bp04_unit_source_id,'bp04_address_id',p_bp04_address_id,
      'bp02_address_source_id',p_bp02_address_source_id,'actor_ref',p_actor_ref,'reason',p_reason),
    v_key
  FROM sw_core.event_type WHERE event_code='RESIDENCE_CHANGED'
  RETURNING event_id INTO v_event_id;
  IF v_event_id IS NULL THEN RAISE EXCEPTION 'RESIDENCE_CHANGED event type is missing'; END IF;

  INSERT INTO sw_people.person_residence_record(
    person_id,residence_kind,address_source_id,bp04_source_dataset_id,bp04_unit_source_id,
    bp04_property_source_id,bp04_building_source_id,bp04_premises_source_id,bp04_address_id,
    bp04_source_candidate_parcel_id,bp04_address_source_ref,bp02_parcel_source_id,
    bp04_property_world_sha256,bp03_allocation_manifest_sha256,allocation_ref,
    source_ref,actor_ref,reason,effective_tick,last_event_id,supersedes_residence_id
  ) VALUES (
    p_person_id,p_residence_kind,p_bp02_address_source_id,
    CASE WHEN p_residence_kind='permanent' THEN 'SW-PROPERTY-WORLD-V1' END,
    p_bp04_unit_source_id,p_bp04_property_source_id,p_bp04_building_source_id,p_bp04_premises_source_id,
    p_bp04_address_id,p_bp04_source_candidate_parcel_id,p_bp04_address_source_ref,p_bp02_parcel_source_id,
    p_bp04_property_world_sha256,p_bp03_allocation_manifest_sha256,v_allocation_ref,
    p_source_ref,p_actor_ref,p_reason,v_tick,v_event_id,v_supersedes
  ) RETURNING residence_id INTO v_residence_id;

  IF p_residence_kind='permanent' THEN
    PERFORM sw_people.set_population_qualifications(
      p_person_id,true,v_population.physically_present,v_population.active_police_service,
      p_source_ref||':usual-resident',p_actor_ref,p_reason
    );
  END IF;
  RETURN v_residence_id;
END
$fn$;

GRANT SELECT ON sw_people.person_residence_record TO sw_game_readonly,sw_schema_verifier;
GRANT SELECT ON sw_people.person_residence,sw_people.person_residence_current
  TO sw_game_command,sw_game_readonly,sw_schema_verifier;
GRANT EXECUTE ON FUNCTION sw_people.set_person_residence(
 integer,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON sw_people.person_residence_record FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_people.set_person_residence(
 integer,text,text,text,text,text,text,text,text,text,text,text,text,text,text,text
) FROM PUBLIC;
COMMENT ON TABLE sw_people.person_residence_record IS
 'BP03 append-only residence history. Permanent records retain exact BP04 dwelling-unit source IDs, BP02 address/parcel crosswalk and source hashes; household membership is not inferred.';
COMMENT ON VIEW sw_people.person_residence IS
 'BP03 residence history with current/historical status projected from append-only supersession links.';
RESET ROLE;
COMMIT;

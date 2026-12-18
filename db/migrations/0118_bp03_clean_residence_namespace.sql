-- Saltwater migration 0118: complete clean BP03 domain schema.
-- This is a clean-install schema. Data transfer is a separate migration.
-- No legacy BP03 relation is read, altered, or dropped here.
BEGIN;

DO $preflight$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command')
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    RAISE EXCEPTION 'BP03 requires the established game execution roles';
  END IF;
  IF to_regclass('sw_core.simulation_event') IS NULL
     OR to_regclass('sw_runtime.state') IS NULL
     OR to_regclass('sw_geo.bp02_address') IS NULL
     OR to_regclass('sw_geo.bp02_parcel') IS NULL THEN
    RAISE EXCEPTION 'BP03 shared event, runtime and BP02 geography contracts are required';
  END IF;
  IF to_regclass('sw_bp03.person') IS NOT NULL THEN
    RAISE EXCEPTION 'sw_bp03 already exists; clean install must not overwrite an existing BP03 schema';
  END IF;
END
$preflight$;

CREATE SCHEMA sw_bp03;
COMMENT ON SCHEMA sw_bp03 IS 'Authoritative clean BP03 person, household, residence and individual simulation domain';

-- Canonical BP03 identity. IDs are supplied during data transfer and preserved.
CREATE TABLE sw_bp03.person (
  person_id integer PRIMARY KEY,
  given_name text,
  middle_name text,
  family_name text,
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  source_ref text,
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(given_name IS NULL OR length(btrim(given_name)) BETWEEN 1 AND 100),
  CHECK(middle_name IS NULL OR length(btrim(middle_name)) BETWEEN 1 AND 100),
  CHECK(family_name IS NULL OR length(btrim(family_name)) BETWEEN 1 AND 100),
  CHECK(source_ref IS NULL OR length(btrim(source_ref)) BETWEEN 1 AND 200)
);
CREATE UNIQUE INDEX person_source_ref_uq ON sw_bp03.person(source_ref) WHERE source_ref IS NOT NULL;

CREATE TABLE sw_bp03.person_lifecycle (
  person_id integer PRIMARY KEY REFERENCES sw_bp03.person(person_id),
  life_status smallint NOT NULL CHECK(life_status IN (1,2)),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id)
);

CREATE TABLE sw_bp03.person_qualification (
  person_id integer PRIMARY KEY REFERENCES sw_bp03.person(person_id),
  usual_resident boolean NOT NULL DEFAULT false,
  physically_present boolean NOT NULL DEFAULT false,
  active_police_service boolean NOT NULL DEFAULT false,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  CHECK(usual_resident OR physically_present OR active_police_service OR true)
);
CREATE INDEX person_qualification_flags_idx
 ON sw_bp03.person_qualification(usual_resident,physically_present,active_police_service);

CREATE TABLE sw_bp03.population_qualification_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  old_usual_resident boolean NOT NULL,
  new_usual_resident boolean NOT NULL,
  old_physically_present boolean NOT NULL,
  new_physically_present boolean NOT NULL,
  old_active_police_service boolean NOT NULL,
  new_active_police_service boolean NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sw_bp03.population_counter (
  singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
  living_included integer NOT NULL CHECK(living_included>=0),
  updated_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_bp03.household (
  household_id integer PRIMARY KEY,
  household_ref text NOT NULL UNIQUE CHECK(length(btrim(household_ref)) BETWEEN 1 AND 120),
  address_source_id text NOT NULL REFERENCES sw_geo.bp02_address(source_id),
  household_status text NOT NULL CHECK(household_status IN ('current','closed')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  last_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  CHECK((household_status='current' AND effective_to_tick IS NULL)
     OR (household_status='closed' AND effective_to_tick>=effective_from_tick))
);
CREATE INDEX household_address_idx ON sw_bp03.household(address_source_id);

CREATE TABLE sw_bp03.household_membership (
  household_member_id bigint PRIMARY KEY,
  household_id integer NOT NULL REFERENCES sw_bp03.household(household_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  member_role text NOT NULL CHECK(member_role IN ('member','household_contact','other')),
  membership_status text NOT NULL CHECK(membership_status IN ('current','ended')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  last_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  CHECK((membership_status='current' AND effective_to_tick IS NULL)
     OR (membership_status='ended' AND effective_to_tick>=effective_from_tick))
);
CREATE UNIQUE INDEX household_person_one_current_membership
 ON sw_bp03.household_membership(person_id) WHERE membership_status='current';
CREATE INDEX household_membership_household_idx
 ON sw_bp03.household_membership(household_id,membership_status);

CREATE TABLE sw_bp03.household_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  household_id integer NOT NULL REFERENCES sw_bp03.household(household_id),
  person_id integer REFERENCES sw_bp03.person(person_id),
  event_kind text NOT NULL CHECK(event_kind IN ('household_created','member_added','member_ended','household_closed')),
  prior_role text,
  new_role text,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_bp03.person_residence (
  residence_id bigint PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  address_source_id text NOT NULL REFERENCES sw_geo.bp02_address(source_id),
  residence_kind text NOT NULL CHECK(residence_kind IN ('permanent','temporary','institutional')),
  residence_status text NOT NULL CHECK(residence_status IN ('current','ended')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  last_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK((residence_status='current' AND effective_to_tick IS NULL)
     OR (residence_status='ended' AND effective_to_tick>=effective_from_tick))
);
CREATE UNIQUE INDEX person_one_current_residence
 ON sw_bp03.person_residence(person_id) WHERE residence_status='current';
CREATE INDEX person_residence_address_history
 ON sw_bp03.person_residence(address_source_id,person_id);

CREATE TABLE sw_bp03.residence_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  event_kind text NOT NULL CHECK(event_kind IN ('residence_assigned','residence_changed','residence_ended')),
  prior_address_source_id text REFERENCES sw_geo.bp02_address(source_id),
  new_address_source_id text REFERENCES sw_geo.bp02_address(source_id),
  prior_residence_kind text,
  new_residence_kind text,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  reason text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sw_bp03.person_simulation_profile (
  person_id integer PRIMARY KEY REFERENCES sw_bp03.person(person_id),
  detail_tier smallint NOT NULL DEFAULT 0 CHECK(detail_tier BETWEEN 0 AND 3),
  tier_reason text NOT NULL CHECK(length(btrim(tier_reason)) BETWEEN 1 AND 240),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  last_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  updated_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE TABLE sw_bp03.person_simulation_event (
  event_id bigint PRIMARY KEY REFERENCES sw_core.simulation_event(event_id),
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  prior_tier smallint CHECK(prior_tier BETWEEN 0 AND 3),
  new_tier smallint NOT NULL CHECK(new_tier BETWEEN 0 AND 3),
  trigger_kind text NOT NULL,
  trigger_ref text NOT NULL,
  reason text NOT NULL,
  actor_ref text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(prior_tier IS NULL OR prior_tier<>new_tier)
);
CREATE TABLE sw_bp03.person_relevance_promotion (
  person_id integer PRIMARY KEY REFERENCES sw_bp03.person(person_id),
  promoted_tick bigint NOT NULL CHECK(promoted_tick>=0),
  trigger_kind text NOT NULL,
  trigger_ref text NOT NULL,
  reason text NOT NULL,
  actor_ref text NOT NULL,
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  permanent boolean NOT NULL DEFAULT true CHECK(permanent),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_bp03.person_routine (
  routine_id bigint PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  routine_code text NOT NULL CHECK(length(btrim(routine_code)) BETWEEN 1 AND 80),
  location_ref text NOT NULL CHECK(length(btrim(location_ref)) BETWEEN 1 AND 200),
  schedule_spec jsonb NOT NULL CHECK(jsonb_typeof(schedule_spec)='object'),
  valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
  valid_to_tick bigint,
  supersedes_routine_id bigint REFERENCES sw_bp03.person_routine(routine_id),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  actor_ref text NOT NULL,
  reason text NOT NULL,
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(valid_to_tick IS NULL OR valid_to_tick>valid_from_tick),
  CHECK(supersedes_routine_id IS NULL OR supersedes_routine_id<>routine_id)
);
CREATE UNIQUE INDEX person_routine_one_successor
 ON sw_bp03.person_routine(supersedes_routine_id) WHERE supersedes_routine_id IS NOT NULL;
CREATE INDEX person_routine_person_validity
 ON sw_bp03.person_routine(person_id,routine_code,valid_from_tick DESC);

CREATE TABLE sw_bp03.person_movement (
  movement_id bigint PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  from_location_ref text NOT NULL,
  to_location_ref text NOT NULL,
  movement_kind text NOT NULL CHECK(movement_kind IN ('observed','estimated','verified')),
  travel_mode text NOT NULL CHECK(travel_mode IN ('walking','cycling','driving','public_transport','other','unknown')),
  confidence numeric(4,3) NOT NULL CHECK(confidence BETWEEN 0 AND 1),
  occurred_tick bigint NOT NULL CHECK(occurred_tick>=0),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(from_location_ref<>to_location_ref),
  CHECK(occurred_tick<=recorded_tick),
  CHECK(movement_kind<>'verified' OR confidence=1)
);
CREATE INDEX person_movement_person_time
 ON sw_bp03.person_movement(person_id,occurred_tick DESC,movement_id DESC);

CREATE TABLE sw_bp03.person_knowledge (
  knowledge_id bigint PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  knowledge_kind text NOT NULL CHECK(knowledge_kind IN ('observed','received','inferred')),
  information_ref text NOT NULL,
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  source_person_id integer REFERENCES sw_bp03.person(person_id),
  acquired_tick bigint NOT NULL CHECK(acquired_tick>=0),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  confidence numeric(4,3) NOT NULL CHECK(confidence BETWEEN 0 AND 1),
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(acquired_tick<=recorded_tick)
);

CREATE TABLE sw_bp03.person_attribute_claim (
  claim_id bigint PRIMARY KEY,
  person_id integer NOT NULL REFERENCES sw_bp03.person(person_id),
  attribute_code text NOT NULL CHECK(attribute_code IN (
    'preferred_name','language','nationality_descriptor','birth_date','birth_place_ref',
    'age_range','occupation_ref','education_ref','skill_ref','routine_preference','residency_descriptor'
  )),
  attribute_value jsonb NOT NULL CHECK(attribute_value<>'null'::jsonb),
  claim_status text NOT NULL CHECK(claim_status IN ('confirmed','estimated','reported','disputed')),
  confidence numeric(4,3) NOT NULL CHECK(confidence BETWEEN 0 AND 1),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  supersedes_claim_id bigint REFERENCES sw_bp03.person_attribute_claim(claim_id),
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  reason text NOT NULL,
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(effective_tick<=recorded_tick),
  CHECK(supersedes_claim_id IS NULL OR supersedes_claim_id<>claim_id)
);
CREATE UNIQUE INDEX person_attribute_one_successor
 ON sw_bp03.person_attribute_claim(supersedes_claim_id) WHERE supersedes_claim_id IS NOT NULL;
CREATE INDEX person_attribute_person_code
 ON sw_bp03.person_attribute_claim(person_id,attribute_code,effective_tick DESC,claim_id DESC);

-- Append-only evidence tables. Current-state tables remain mutable only through owner functions.
CREATE FUNCTION sw_bp03.reject_append_only_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03 AS $immutable$
BEGIN
  RAISE EXCEPTION '% is append-only; record a sourced correction instead',TG_TABLE_NAME;
END
$immutable$;

CREATE TRIGGER population_qualification_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.population_qualification_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER household_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.household_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER residence_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.residence_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_simulation_event_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_simulation_event
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_routine_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_routine
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_movement_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_movement
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_knowledge_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_knowledge
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_attribute_claim_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.person_attribute_claim
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();

CREATE VIEW sw_bp03.population_summary AS
SELECT count(*) FILTER (WHERE l.life_status=1 AND
 (q.usual_resident OR q.physically_present OR q.active_police_service))::integer AS total_living_countable,
 count(*) FILTER (WHERE l.life_status=1 AND q.usual_resident)::integer AS usual_residents,
 count(*) FILTER (WHERE l.life_status=1 AND q.physically_present)::integer AS physically_present,
 count(*) FILTER (WHERE l.life_status=1 AND q.active_police_service)::integer AS active_police_service_members
FROM sw_bp03.person_lifecycle l
JOIN sw_bp03.person_qualification q USING(person_id);

CREATE VIEW sw_bp03.household_summary AS
SELECT h.household_id,h.household_ref,h.address_source_id,
 count(m.household_member_id) FILTER (WHERE m.membership_status='current')::integer AS current_member_count,
 count(m.household_member_id) FILTER (WHERE m.membership_status='current' AND m.member_role='household_contact')::integer AS contact_count
FROM sw_bp03.household h
LEFT JOIN sw_bp03.household_membership m USING(household_id)
WHERE h.household_status='current'
GROUP BY h.household_id,h.household_ref,h.address_source_id;

CREATE VIEW sw_bp03.person_simulation_summary AS
SELECT p.person_id,COALESCE(s.detail_tier,0)::smallint AS detail_tier,
 (r.person_id IS NOT NULL) AS permanently_promoted,r.trigger_kind,r.trigger_ref,r.promoted_tick
FROM sw_bp03.person p
LEFT JOIN sw_bp03.person_simulation_profile s USING(person_id)
LEFT JOIN sw_bp03.person_relevance_promotion r USING(person_id);

CREATE VIEW sw_bp03.person_knowledge_summary AS
SELECT person_id,count(*)::bigint AS knowledge_item_count,max(acquired_tick) AS latest_acquisition_tick
FROM sw_bp03.person_knowledge GROUP BY person_id;

CREATE VIEW sw_bp03.person_attribute_claim_current AS
SELECT c.* FROM sw_bp03.person_attribute_claim c
CROSS JOIN sw_runtime.state rs
WHERE rs.singleton=1 AND c.effective_tick<=rs.world_tick
 AND NOT EXISTS (SELECT 1 FROM sw_bp03.person_attribute_claim n
  WHERE n.supersedes_claim_id=c.claim_id AND n.effective_tick<=rs.world_tick);

CREATE VIEW sw_bp03.person_attribute_claim_summary AS
SELECT person_id,attribute_code,count(*)::bigint AS claim_count,
 count(*) FILTER(WHERE claim_status='disputed')::bigint AS disputed_claim_count,
 max(effective_tick) AS latest_effective_tick
FROM sw_bp03.person_attribute_claim GROUP BY person_id,attribute_code;

GRANT USAGE ON SCHEMA sw_bp03 TO sw_game_command,sw_game_readonly;
REVOKE ALL ON ALL TABLES IN SCHEMA sw_bp03 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA sw_bp03 TO sw_game_readonly;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_bp03 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.reject_append_only_mutation() TO sw_game_command;

COMMIT;

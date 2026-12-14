-- BP36 persistence contract proposal under BP38 structural ownership.
-- DESIGN ONLY: this file is NOT a production migration and must not be applied.
-- BP03 remains person authority; BP04 remains premises authority; BP36 owns social facts.
-- BP42 must authorize each service operation before any database connection/write.
-- BP39 owns checkpoint/restore execution. No Neon operation is authorized here.

BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_social;

CREATE TABLE sw_social.relationship_record (
  relationship_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  relationship_type text NOT NULL CHECK(length(btrim(relationship_type)) BETWEEN 1 AND 64),
  directionality text NOT NULL CHECK(directionality IN ('RECIPROCAL','DIRECTED','MULTI_PARTY')),
  status text NOT NULL CHECK(status IN ('ASSERTED','ACTIVE','DISPUTED','ENDED','SUPERSEDED')),
  verification text NOT NULL CHECK(verification IN ('UNVERIFIED','VERIFIED','DISPUTED')),
  confidence text NOT NULL CHECK(confidence IN ('UNASSESSED','LOW','MEDIUM','HIGH')),
  visibility text NOT NULL CHECK(visibility IN ('PUBLIC','INTERNAL','RESTRICTED','CONFIDENTIAL')),
  basis text NOT NULL CHECK(length(btrim(basis)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  last_tick bigint NOT NULL CHECK(last_tick>=created_tick),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(status<>'ACTIVE' OR verification<>'UNVERIFIED')
);

-- Relationship identity and parties are immutable. Current status is the leaf
-- of this append-only successor chain, not an UPDATE to relationship_record.
CREATE TABLE sw_social.relationship_state_version (
  version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  relationship_id uuid NOT NULL REFERENCES sw_social.relationship_record(relationship_id),
  status text NOT NULL CHECK(status IN ('ASSERTED','ACTIVE','DISPUTED','ENDED','SUPERSEDED')),
  verification text NOT NULL CHECK(verification IN ('UNVERIFIED','VERIFIED','DISPUTED')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_kind text NOT NULL CHECK(actor_kind IN ('player','npc_director','service')),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  supersedes_version_id uuid UNIQUE REFERENCES sw_social.relationship_state_version(version_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(status<>'ACTIVE' OR verification='VERIFIED'),
  CHECK(status<>'DISPUTED' OR verification='DISPUTED')
);
CREATE INDEX relationship_state_current_idx
  ON sw_social.relationship_state_version(relationship_id,effective_tick,version_id);

CREATE TABLE sw_social.relationship_party (
  relationship_id uuid NOT NULL REFERENCES sw_social.relationship_record(relationship_id),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  party_position smallint NOT NULL CHECK(party_position>=1),
  PRIMARY KEY(relationship_id,person_id),
  UNIQUE(relationship_id,party_position)
);

CREATE TABLE sw_social.household_record (
  household_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  premises_ref text,
  temporary_basis text,
  status text NOT NULL CHECK(status IN ('ACTIVE','DISSOLVED')),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_tick bigint NOT NULL CHECK(created_tick>=0),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK ((premises_ref IS NOT NULL AND length(btrim(premises_ref)) BETWEEN 1 AND 240
          AND temporary_basis IS NULL)
      OR (premises_ref IS NULL AND temporary_basis IS NOT NULL
          AND length(btrim(temporary_basis)) BETWEEN 1 AND 240))
);

CREATE TABLE sw_social.household_membership (
  membership_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  household_id uuid NOT NULL REFERENCES sw_social.household_record(household_id),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  role text NOT NULL CHECK(length(btrim(role)) BETWEEN 1 AND 80),
  status text NOT NULL CHECK(status IN ('ACTIVE','ENDED')),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  supersedes_membership_id uuid REFERENCES sw_social.household_membership(membership_id),
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  end_tick bigint,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  CHECK(end_tick IS NULL OR end_tick>=start_tick),
  CHECK((status='ACTIVE' AND end_tick IS NULL) OR
        (status='ENDED' AND end_tick IS NOT NULL))
);
-- Current membership state is the leaf of an append-only successor chain.
-- Do not constrain every historical ACTIVE version with a partial unique index.
CREATE INDEX household_membership_household_person_idx
  ON sw_social.household_membership(household_id,person_id,start_tick,membership_id);
CREATE UNIQUE INDEX household_membership_one_successor_idx
  ON sw_social.household_membership(supersedes_membership_id)
  WHERE supersedes_membership_id IS NOT NULL;

CREATE TABLE sw_social.social_context_event (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aggregate_kind text NOT NULL CHECK(aggregate_kind IN ('relationship','household','membership')),
  aggregate_id uuid NOT NULL,
  event_kind text NOT NULL CHECK(length(btrim(event_kind)) BETWEEN 1 AND 80),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_kind text NOT NULL CHECK(actor_kind IN ('player','npc_director','service')),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(
    idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
  ),
  event_payload jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK(jsonb_typeof(event_payload)='object'),
  recorded_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX social_context_event_aggregate_idx
  ON sw_social.social_context_event(aggregate_kind,aggregate_id,effective_tick,event_id);
CREATE INDEX relationship_party_person_idx
  ON sw_social.relationship_party(person_id,relationship_id);
CREATE INDEX household_membership_person_history_idx
  ON sw_social.household_membership(person_id,start_tick,membership_id);

-- All history is append-only. Corrections are new events/state transitions, never edits.
CREATE FUNCTION sw_social.reject_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP36 social-context history is append-only';
END
$guard$;
CREATE TRIGGER relationship_record_append_only
BEFORE UPDATE OR DELETE ON sw_social.relationship_record
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();
CREATE TRIGGER relationship_state_version_append_only
BEFORE UPDATE OR DELETE ON sw_social.relationship_state_version
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();
CREATE TRIGGER relationship_party_append_only
BEFORE UPDATE OR DELETE ON sw_social.relationship_party
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();
CREATE TRIGGER household_record_append_only
BEFORE UPDATE OR DELETE ON sw_social.household_record
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();
CREATE TRIGGER household_membership_append_only
BEFORE UPDATE OR DELETE ON sw_social.household_membership
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();
CREATE TRIGGER social_context_event_append_only
BEFORE UPDATE OR DELETE ON sw_social.social_context_event
FOR EACH ROW EXECUTE FUNCTION sw_social.reject_history_mutation();

-- Direct table access is intentionally withheld. A BP42-authorized service boundary
-- and controlled writer functions must be designed and tested before this proposal
-- can become a numbered migration. No broad table grants are implied here.
REVOKE ALL ON ALL TABLES IN SCHEMA sw_social FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA sw_social FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON SCHEMA sw_social IS
 'BP36-owned social facts. BP03 owns people; BP04 owns premises; BP42 controls access; BP39 controls recovery.';

COMMIT;

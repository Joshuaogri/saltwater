-- BP05 stable-identity, append-only ownership transfer foundation.
-- This is a ledger/read-model foundation only; no transfer command is exposed.
BEGIN;

CREATE TABLE sw_police.organisation_reorganisation (
  reorganisation_id text PRIMARY KEY,
  structure_change_event_id bigint NOT NULL UNIQUE
    REFERENCES sw_police.structure_change_event(structure_change_event_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  manifest_sha256 text NOT NULL CHECK(manifest_sha256 ~ '^[0-9a-f]{64}$'),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_police.position_component_transfer (
  transfer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL
    REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
  from_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  to_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  CHECK(from_component_id<>to_component_id),
  UNIQUE(reorganisation_id,position_id),
  CHECK(length(trim(source_ref))>0)
);
CREATE INDEX position_component_transfer_history_idx
  ON sw_police.position_component_transfer(position_id,effective_tick DESC,transfer_id DESC);

CREATE TABLE sw_police.authorised_post_component_transfer (
  transfer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL
    REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  post_id text NOT NULL REFERENCES sw_police.authorised_post(post_id),
  from_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  to_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  CHECK(from_component_id<>to_component_id),
  UNIQUE(reorganisation_id,post_id),
  CHECK(length(trim(source_ref))>0)
);
CREATE INDEX authorised_post_component_transfer_history_idx
  ON sw_police.authorised_post_component_transfer(post_id,effective_tick DESC,transfer_id DESC);

CREATE FUNCTION sw_police.position_component_owner_at(p_position_id text,p_tick bigint)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp05$
  SELECT COALESCE(
    (SELECT t.to_component_id
       FROM sw_police.position_component_transfer t
      WHERE t.position_id=p_position_id AND t.effective_tick<=p_tick
      ORDER BY t.effective_tick DESC,t.transfer_id DESC LIMIT 1),
    (SELECT p.component_id FROM sw_police.position_definition p
      WHERE p.position_id=p_position_id)
  )
$bp05$;

CREATE FUNCTION sw_police.authorised_post_component_owner_at(p_post_id text,p_tick bigint)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp05$
  SELECT COALESCE(
    (SELECT t.to_component_id
       FROM sw_police.authorised_post_component_transfer t
      WHERE t.post_id=p_post_id AND t.effective_tick<=p_tick
      ORDER BY t.effective_tick DESC,t.transfer_id DESC LIMIT 1),
    (SELECT p.component_id FROM sw_police.authorised_post p
      WHERE p.post_id=p_post_id)
  )
$bp05$;

CREATE VIEW sw_police.position_component_ownership_current AS
SELECT p.position_id,p.position_code,
       sw_police.position_component_owner_at(p.position_id,
         (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)) AS component_id
FROM sw_police.position_definition p;

CREATE VIEW sw_police.authorised_post_component_ownership_current AS
SELECT p.post_id,p.post_code,p.position_id,
       sw_police.authorised_post_component_owner_at(p.post_id,
         (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)) AS component_id
FROM sw_police.authorised_post p;

CREATE FUNCTION sw_police.reject_reorganisation_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new reorganisation event',TG_TABLE_NAME;
END
$bp05$;

CREATE TRIGGER organisation_reorganisation_immutable
BEFORE UPDATE OR DELETE ON sw_police.organisation_reorganisation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();
CREATE TRIGGER organisation_reorganisation_no_truncate
BEFORE TRUNCATE ON sw_police.organisation_reorganisation
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();
CREATE TRIGGER position_component_transfer_immutable
BEFORE UPDATE OR DELETE ON sw_police.position_component_transfer
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();
CREATE TRIGGER position_component_transfer_no_truncate
BEFORE TRUNCATE ON sw_police.position_component_transfer
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();
CREATE TRIGGER authorised_post_component_transfer_immutable
BEFORE UPDATE OR DELETE ON sw_police.authorised_post_component_transfer
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();
CREATE TRIGGER authorised_post_component_transfer_no_truncate
BEFORE TRUNCATE ON sw_police.authorised_post_component_transfer
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_reorganisation_ledger_mutation();

REVOKE ALL ON sw_police.organisation_reorganisation,
  sw_police.position_component_transfer,
  sw_police.authorised_post_component_transfer
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.organisation_reorganisation,\n  sw_police.position_component_transfer,\n  sw_police.authorised_post_component_transfer\n  TO sw_game_readonly;\nGRANT SELECT ON sw_police.position_component_ownership_current,\n  sw_police.authorised_post_component_ownership_current\n  TO sw_game_readonly;\n\nREVOKE ALL ON FUNCTION sw_police.reject_reorganisation_ledger_mutation()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.position_component_owner_at(text,bigint),
  sw_police.authorised_post_component_owner_at(text,bigint)
  FROM PUBLIC,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.position_component_owner_at(text,bigint),
  sw_police.authorised_post_component_owner_at(text,bigint)
  TO sw_game_readonly;

COMMIT;

-- Minimal real-owner contract fixture for BP32. No production identities or awards.
CREATE ROLE sw_game_command NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_game_readonly NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_training_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_governance_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE ROLE sw_runtime_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_training_owner,sw_police_owner,sw_police_personnel_owner,sw_governance_owner,sw_runtime_owner TO postgres;

CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner;
GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner;
SET ROLE sw_police_personnel_owner;
CREATE TABLE sw_police.personnel(
  personnel_id uuid PRIMARY KEY,
  person_id integer NOT NULL UNIQUE,
  service_status text NOT NULL
);
CREATE TABLE sw_police.personnel_qualification_reference(
  qualification_record_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  issuer_ref text NOT NULL,
  verification_status text NOT NULL,
  effective_from_tick bigint NOT NULL,
  valid_to_tick bigint,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_issuer_ref text,p_verification_status text,p_effective_from_tick bigint,
  p_valid_to_tick bigint,p_actor_ref text,p_authority_ref text,p_reason text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp06_fixture$
DECLARE v_id bigint;
BEGIN
  SELECT qualification_record_id INTO v_id
  FROM sw_police.personnel_qualification_reference
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN RETURN v_id; END IF;
  INSERT INTO sw_police.personnel_qualification_reference(
    personnel_id,qualification_ref,qualification_version,issuer_ref,
    verification_status,effective_from_tick,valid_to_tick,actor_ref,
    authority_ref,reason,source_ref,idempotency_key
  ) VALUES(
    p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_verification_status,p_effective_from_tick,p_valid_to_tick,p_actor_ref,
    p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING qualification_record_id INTO v_id;
  RETURN v_id;
END
$bp06_fixture$;
RESET ROLE;

CREATE SCHEMA sw_governance AUTHORIZATION sw_governance_owner;
SET ROLE sw_governance_owner;
CREATE TABLE sw_governance.governance_decision(decision_id text PRIMARY KEY);
INSERT INTO sw_governance.governance_decision(decision_id) VALUES('BP30:DEC-APPROVED');
CREATE FUNCTION sw_governance.decision_authorises(
  p_decision_id text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $decision_fixture$
  SELECT p_decision_id='BP30:DEC-APPROVED'
     AND p_actor_ref='npc:chief'
     AND p_action IN ('qualification_definition','qualification_award')
     AND p_scope_kind='qualification'
     AND p_scope_ref='SWPS-QUAL-TEST'
     AND p_tick>=0
$decision_fixture$;
RESET ROLE;

CREATE SCHEMA sw_runtime AUTHORIZATION sw_runtime_owner;
SET ROLE sw_runtime_owner;
CREATE TABLE sw_runtime.state(
  singleton smallint PRIMARY KEY CHECK(singleton=1),
  state smallint NOT NULL,
  player_present boolean NOT NULL,
  bootstrap_open boolean NOT NULL,
  world_tick bigint NOT NULL
);
INSERT INTO sw_runtime.state VALUES(1,2,true,false,0);
RESET ROLE;

INSERT INTO sw_police.personnel(personnel_id,person_id,service_status)
VALUES('00000000-0000-0000-0000-000000000001',1001,'active');


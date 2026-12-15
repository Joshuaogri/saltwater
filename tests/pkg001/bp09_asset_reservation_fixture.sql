-- Disposable contract fixture for BP09 asset-reservation lifecycle acceptance.
-- This deliberately models only the upstream contracts consumed by proposal 0169.
CREATE SCHEMA sw_core;
CREATE SCHEMA sw_runtime;
CREATE SCHEMA sw_police;
CREATE SCHEMA sw_governance;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    CREATE ROLE sw_game_readonly;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    CREATE ROLE sw_game_command;
  END IF;
END
$roles$;

CREATE TABLE sw_core.event_type (
  event_type_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_code text NOT NULL UNIQUE,
  description text NOT NULL
);
CREATE TABLE sw_core.simulation_event (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type_id smallint NOT NULL REFERENCES sw_core.event_type(event_type_id),
  occurred_at timestamptz NOT NULL,
  world_tick bigint NOT NULL,
  subject_kind text NOT NULL,
  subject_id bigint,
  subject_ref text NOT NULL,
  source_ref text NOT NULL,
  attributes jsonb NOT NULL,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE sw_runtime.state (
  singleton integer PRIMARY KEY CHECK(singleton=1),
  state integer NOT NULL,
  player_present boolean NOT NULL,
  world_tick bigint NOT NULL CHECK(world_tick>=0)
);
INSERT INTO sw_runtime.state(singleton,state,player_present,world_tick)
VALUES(1,2,true,5);

CREATE TABLE sw_police.resource_asset (
  asset_id text PRIMARY KEY,
  lifecycle_state text NOT NULL,
  serviceability_state text NOT NULL,
  location_ref text NOT NULL
);
CREATE FUNCTION sw_police.reject_resource_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $immutable$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new resource event',TG_TABLE_NAME;
END
$immutable$;

CREATE TABLE sw_governance.test_authority (
  decision_id text NOT NULL,
  actor_ref text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  valid_from_tick bigint NOT NULL,
  valid_to_tick bigint
);
CREATE FUNCTION sw_governance.decision_authorises(
  p_decision_id text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE
SET search_path=pg_catalog,sw_governance
AS $authority$
  SELECT EXISTS (
    SELECT 1 FROM sw_governance.test_authority a
    WHERE a.decision_id=p_decision_id
      AND a.actor_ref=p_actor_ref
      AND a.permitted_action=p_action
      AND a.scope_kind=p_scope_kind
      AND a.scope_ref=p_scope_ref
      AND a.valid_from_tick<=p_tick
      AND (a.valid_to_tick IS NULL OR a.valid_to_tick>p_tick)
  )
$authority$;

INSERT INTO sw_police.resource_asset(
  asset_id,lifecycle_state,serviceability_state,location_ref
) VALUES('ASSET-CAMERA-01','available','serviceable','location:1');

INSERT INTO sw_governance.test_authority VALUES
 ('AUTH-RESERVE','player','resource.asset.reserve','resource_asset','ASSET-CAMERA-01',0,NULL),
 ('AUTH-RELEASE','player','resource.asset.reservation.release','resource_asset','ASSET-CAMERA-01',0,NULL),
 ('AUTH-FULFIL','player','resource.asset.reservation.fulfil','resource_asset','ASSET-CAMERA-01',0,NULL);

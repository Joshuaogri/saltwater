-- Test-only minimum of the already-existing runtime spatial foundation.
-- This fixture is used only by the disposable BP02 PostgreSQL acceptance workflow.
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_runtime;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_command') THEN
    CREATE ROLE sw_game_command NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='sw_game_readonly') THEN
    CREATE ROLE sw_game_readonly NOLOGIN;
  END IF;
END
$roles$;

CREATE TABLE sw_geo.entity (
  spatial_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entity_code text NOT NULL UNIQUE,
  kind smallint NOT NULL CHECK (kind BETWEEN 1 AND 12),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sw_geo.version (
  spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id),
  version_no smallint NOT NULL CHECK (version_no>0),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick>=0),
  parent_id integer REFERENCES sw_geo.entity(spatial_id),
  name text NOT NULL,
  active boolean NOT NULL DEFAULT true,
  geometry_format smallint,
  geometry_payload bytea,
  geometry_sha256 bytea,
  source_ref text,
  reason_code smallint,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(spatial_id,version_no),
  CHECK(parent_id IS NULL OR parent_id<>spatial_id),
  CHECK (
    (geometry_payload IS NULL AND geometry_format IS NULL AND geometry_sha256 IS NULL)
    OR (geometry_payload IS NOT NULL AND geometry_format IS NOT NULL
        AND geometry_sha256 IS NOT NULL AND octet_length(geometry_sha256)=32)
  )
);

CREATE FUNCTION sw_geo.guard_version_insert()
RETURNS trigger LANGUAGE plpgsql AS $guard$
DECLARE
  prior_version smallint;
  prior_tick bigint;
  has_cycle boolean;
BEGIN
  SELECT max(version_no),max(effective_from_tick)
    INTO prior_version,prior_tick
    FROM sw_geo.version WHERE spatial_id=NEW.spatial_id;
  IF NEW.version_no<>COALESCE(prior_version,0)+1 THEN
    RAISE EXCEPTION 'spatial version numbers must be sequential';
  END IF;
  IF prior_tick IS NOT NULL AND NEW.effective_from_tick<prior_tick THEN
    RAISE EXCEPTION 'spatial effective time cannot move backwards';
  END IF;
  IF NEW.parent_id IS NOT NULL THEN
    WITH RECURSIVE ancestors(spatial_id) AS (
      SELECT NEW.parent_id
      UNION
      SELECT v.parent_id
      FROM sw_geo.version v
      JOIN ancestors a ON a.spatial_id=v.spatial_id
      WHERE v.version_no=(
        SELECT max(v2.version_no) FROM sw_geo.version v2
        WHERE v2.spatial_id=v.spatial_id
      ) AND v.parent_id IS NOT NULL
    )
    SELECT EXISTS(SELECT 1 FROM ancestors WHERE spatial_id=NEW.spatial_id)
      INTO has_cycle;
    IF has_cycle THEN RAISE EXCEPTION 'spatial parent relationship would create a cycle'; END IF;
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER spatial_version_insert_guard
BEFORE INSERT ON sw_geo.version
FOR EACH ROW EXECUTE FUNCTION sw_geo.guard_version_insert();

CREATE TABLE sw_runtime.state (
  singleton smallint PRIMARY KEY CHECK(singleton=1),
  state smallint NOT NULL,
  player_present boolean NOT NULL DEFAULT false,
  bootstrap_open boolean NOT NULL DEFAULT true,
  world_tick bigint NOT NULL DEFAULT 0,
  calendar_day integer NOT NULL DEFAULT 0,
  minute_of_day smallint NOT NULL DEFAULT 0,
  last_event_id bigint,
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO sw_geo.entity(entity_code,kind)
VALUES ('saltwater-state',1),('saltwater-city',2);
INSERT INTO sw_geo.version(spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code)
SELECT spatial_id,1,0,NULL,
       CASE entity_code WHEN 'saltwater-state' THEN 'Saltwater' ELSE 'Saltwater City' END,
       TRUE,'SW-ROOT-V1:'||entity_code,1
FROM sw_geo.entity
WHERE entity_code IN ('saltwater-state','saltwater-city');
INSERT INTO sw_runtime.state(singleton,state,player_present,bootstrap_open,world_tick)
VALUES (1,2,TRUE,FALSE,0);

GRANT USAGE ON SCHEMA sw_geo,sw_runtime TO sw_game_command,sw_game_readonly;
COMMIT;

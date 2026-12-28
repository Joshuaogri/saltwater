-- BP26-owned detention facility and cell profiles.
-- The baseline uses existing BP02 parcel geography and the existing custody unit roster.
BEGIN;

-- neondb_owner has the reviewed admin option on sw_police_owner.
GRANT sw_police_owner TO sw_migration_executor WITH INHERIT FALSE, SET TRUE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_geo_owner;
GRANT SELECT, REFERENCES ON TABLE sw_geo.bp02_parcel TO sw_police_owner;
RESET ROLE;
SET LOCAL ROLE sw_migration_executor;
SET LOCAL ROLE sw_police_owner;

CREATE TABLE sw_police.bp26_custody_facility_profile (
  facility_id text PRIMARY KEY,
  facility_code text NOT NULL UNIQUE,
  facility_name text NOT NULL,
  location_ref text NOT NULL REFERENCES sw_geo.bp02_parcel(source_id) ON DELETE RESTRICT,
  owner_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id) ON DELETE RESTRICT,
  staffing_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
  capacity integer NOT NULL CHECK (capacity > 0),
  minimum_staffing_count smallint NOT NULL CHECK (minimum_staffing_count > 0),
  operational_state text NOT NULL CHECK (operational_state IN ('operational','maintenance','closed')),
  source_ref text NOT NULL UNIQUE,
  created_tick bigint NOT NULL DEFAULT 0 CHECK (created_tick >= 0)
);

CREATE TABLE sw_police.bp26_custody_cell_profile (
  cell_id text PRIMARY KEY,
  facility_id text NOT NULL REFERENCES sw_police.bp26_custody_facility_profile(facility_id) ON DELETE RESTRICT,
  cell_code text NOT NULL UNIQUE,
  capacity smallint NOT NULL CHECK (capacity > 0),
  accessible boolean NOT NULL,
  separation_groups text[] NOT NULL CHECK (cardinality(separation_groups) > 0),
  operational_state text NOT NULL CHECK (operational_state IN ('operational','maintenance','closed')),
  source_ref text NOT NULL UNIQUE,
  created_tick bigint NOT NULL DEFAULT 0 CHECK (created_tick >= 0),
  CHECK (array_position(separation_groups, NULL) IS NULL)
);

CREATE INDEX bp26_custody_cell_facility_idx
  ON sw_police.bp26_custody_cell_profile(facility_id, operational_state);

COMMENT ON TABLE sw_police.bp26_custody_facility_profile IS
  'BP26-owned fictional custody facility profile. Location is a BP02 canonical parcel reference; staffing is derived from serving BP08 unit memberships.';
COMMENT ON TABLE sw_police.bp26_custody_cell_profile IS
  'BP26-owned cell capacity, accessibility, separation and operational profile. Occupancy is derived from current BP38 custody episode versions, not BP09 facility-use records.';

GRANT SELECT ON sw_police.bp26_custody_facility_profile TO sw_game_command, sw_game_readonly;
GRANT SELECT ON sw_police.bp26_custody_cell_profile TO sw_game_command, sw_game_readonly;

INSERT INTO sw_police.bp26_custody_facility_profile(
  facility_id,facility_code,facility_name,location_ref,owner_component_id,
  staffing_unit_id,capacity,minimum_staffing_count,operational_state,source_ref,created_tick
) VALUES (
  'SW-CUSTODY-FAC-001','SWCUST-001','Saltwater Central Custody Centre',
  'SWP-000F036946B17757','SWPS-UNIT-CUSTODY','SWPS-UNIT-CUSTODY',
  8,1,'operational','BP26:CANONICAL:CUSTODY-FACILITY:001',0
);

INSERT INTO sw_police.bp26_custody_cell_profile(
  cell_id,facility_id,cell_code,capacity,accessible,separation_groups,
  operational_state,source_ref,created_tick
) VALUES
 ('SW-CUSTODY-CELL-001','SW-CUSTODY-FAC-001','CELL-A01',2,true, ARRAY['STANDARD']::text[],'operational','BP26:CANONICAL:CUSTODY-CELL:001',0),
 ('SW-CUSTODY-CELL-002','SW-CUSTODY-FAC-001','CELL-A02',2,false,ARRAY['STANDARD']::text[],'operational','BP26:CANONICAL:CUSTODY-CELL:002',0),
 ('SW-CUSTODY-CELL-003','SW-CUSTODY-FAC-001','CELL-B01',2,false,ARRAY['SEPARATION-A']::text[],'operational','BP26:CANONICAL:CUSTODY-CELL:003',0),
 ('SW-CUSTODY-CELL-004','SW-CUSTODY-FAC-001','CELL-B02',2,false,ARRAY['SEPARATION-B']::text[],'operational','BP26:CANONICAL:CUSTODY-CELL:004',0);

DO $verify$
DECLARE
  v_staff integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_geo.bp02_parcel
    WHERE source_id='SWP-000F036946B17757'
      AND operational_status='ACTIVE_IN_GAME'
      AND record->>'canonical'='true'
      AND record->>'identity_status'='CANONICAL'
  ) THEN RAISE EXCEPTION 'BP26 facility location is not an active canonical BP02 parcel'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.organisation_component
    WHERE component_id='SWPS-UNIT-CUSTODY' AND component_type='unit'
  ) THEN RAISE EXCEPTION 'BP26 Custody Management owner unit is missing'; END IF;

  SELECT count(*) INTO v_staff
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel p USING(personnel_id)
  WHERE m.unit_id='SWPS-UNIT-CUSTODY'
    AND m.actual_end_tick IS NULL
    AND p.dossier_state='serving';

  IF v_staff < 1 THEN RAISE EXCEPTION 'BP26 facility has no serving assigned custody staff'; END IF;

  IF (SELECT count(*) FROM sw_police.bp26_custody_facility_profile
      WHERE facility_id='SW-CUSTODY-FAC-001' AND capacity=8
        AND minimum_staffing_count=1 AND operational_state='operational') <> 1
  THEN RAISE EXCEPTION 'BP26 facility profile failed verification'; END IF;

  IF (SELECT count(*) FROM sw_police.bp26_custody_cell_profile
      WHERE facility_id='SW-CUSTODY-FAC-001') <> 4
     OR (SELECT coalesce(sum(capacity),0) FROM sw_police.bp26_custody_cell_profile
         WHERE facility_id='SW-CUSTODY-FAC-001') <> 8
     OR (SELECT count(*) FROM sw_police.bp26_custody_cell_profile
         WHERE facility_id='SW-CUSTODY-FAC-001' AND accessible) <> 1
  THEN RAISE EXCEPTION 'BP26 cell count, total capacity or accessibility baseline failed'; END IF;
END
$verify$;

RESET ROLE;
COMMIT;

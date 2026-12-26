\set ON_ERROR_STOP on
\ir bp33_fixture.sql

-- Seed the canonical BP35 lifecycle event vocabulary used by RuntimeKernel.
-- The production owner migration installs these codes; this fixture mirrors it.
INSERT INTO sw_core.event_type(event_code,description) VALUES
  ('RUNTIME_READY','Simulation runtime ready for initialisation'),
  ('RUNTIME_START','Simulation runtime started'),
  ('RUNTIME_PAUSE','Simulation paused'),
  ('RUNTIME_RESUME','Simulation resumed'),
  ('RUNTIME_STOP','Simulation stopped'),
  ('RUNTIME_RECOVERY','Simulation recovery transition')
ON CONFLICT(event_code) DO NOTHING;

-- Align the shared runtime fixture with the production BP35 kernel contract.
-- BP33's generic fixture intentionally starts in a running session; BP08 must
-- validate a completed, player-absent, tick-zero opening bootstrap instead.
ALTER TABLE sw_runtime.state
  ADD COLUMN IF NOT EXISTS calendar_day integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS minute_of_day smallint NOT NULL DEFAULT 0;
UPDATE sw_runtime.state
SET state=0, player_present=false, bootstrap_open=true, world_tick=0,
    calendar_day=0, minute_of_day=0, last_event_id=NULL
WHERE singleton=1;

-- BP02/BP37 provider-owner fixtures for the extended BP08 migration chain.
CREATE ROLE sw_geo_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
GRANT sw_geo_owner TO postgres;
CREATE SCHEMA sw_geo AUTHORIZATION sw_geo_owner;
SET ROLE sw_geo_owner;
CREATE FUNCTION sw_geo.resolve_bp02_location_record(p_location_ref text)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_geo
AS $bp02_fixture$
  SELECT jsonb_build_object('location_ref',p_location_ref,'source_dataset','BP08-DISPOSABLE-FIXTURE')
  WHERE p_location_ref IS NOT NULL AND length(btrim(p_location_ref)) BETWEEN 1 AND 160
$bp02_fixture$;
REVOKE ALL ON FUNCTION sw_geo.resolve_bp02_location_record(text) FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_geo TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_geo.resolve_bp02_location_record(text) TO sw_police_owner;
RESET ROLE;
SET ROLE sw_runtime_owner;
CREATE FUNCTION sw_runtime.get_active_temporal_configuration()
RETURNS TABLE(
  config_ref text,
  version integer,
  lifecycle_state text,
  configuration jsonb,
  approved_at timestamptz,
  approved_by text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37_fixture$
  SELECT NULL::text,NULL::integer,NULL::text,NULL::jsonb,NULL::timestamptz,NULL::text
  WHERE false
$bp37_fixture$;
CREATE FUNCTION sw_runtime.world_date_at_tick(p_tick bigint)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime
AS $bp37_world_date_fixture$
  SELECT jsonb_build_object(
    'configuration_id','bp08-disposable-temporal',
    'configuration_version',1,
    'year',1,'month',1,'day',1,'tick_of_day',0
  )
  WHERE p_tick>=0
$bp37_world_date_fixture$;
CREATE FUNCTION sw_runtime.anniversary_tick(p_utc_tick bigint,p_years integer)
RETURNS bigint
LANGUAGE sql IMMUTABLE SECURITY DEFINER
SET search_path=pg_catalog
AS $bp37_anniversary_fixture$
  SELECT p_utc_tick + p_years::bigint * 518400
  WHERE p_utc_tick>=0 AND p_years>=0
$bp37_anniversary_fixture$;
REVOKE ALL ON FUNCTION sw_runtime.world_date_at_tick(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION sw_runtime.anniversary_tick(bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_runtime.world_date_at_tick(bigint) TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_runtime.anniversary_tick(bigint,integer) TO sw_police_owner;
RESET ROLE;

-- BP42 decision-scoped permission matcher contract stub for BP08 tests.
-- It returns no grants by default; the BP42 suite tests the authoritative grant semantics.
SET ROLE sw_auth_owner;
CREATE FUNCTION sw_auth.matching_permission_grants(
  p_session_id uuid,
  p_permission_code text,
  p_resource_ref text,
  p_purpose text,
  p_as_of timestamptz
)
RETURNS TABLE(effect text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_auth
AS $bp42_fixture$
  SELECT 'deny'::text WHERE false
$bp42_fixture$;
REVOKE ALL ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) TO sw_police_owner;
RESET ROLE;

-- BP05/BP06/BP07 provider-owned contracts required by BP08's real migration runner.
ALTER TABLE sw_police.position_definition ADD COLUMN position_code text;
ALTER TABLE sw_police.career_episode
  ADD COLUMN career_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN player_id integer,
  ADD COLUMN career_status text DEFAULT 'active',
  ADD COLUMN started_tick bigint DEFAULT 0;
ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN position_appointment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN career_id uuid,
  ADD COLUMN appointment_type text DEFAULT 'substantive',
  ADD COLUMN effective_to_tick bigint;
CREATE UNIQUE INDEX bp08_fixture_career_appointment_id_uq
  ON sw_police.career_post_appointment(position_appointment_id);

SET ROLE sw_police_owner;
CREATE TABLE sw_police.organisation_component(
  component_id text PRIMARY KEY,
  component_type text NOT NULL,
  official_name text NOT NULL,
  created_tick bigint NOT NULL DEFAULT 0
);
INSERT INTO sw_police.organisation_component(component_id,component_type,official_name) VALUES
('SWPS-UNIT-PATROL','unit','Patrol'),
('SWPS-UNIT-TRAFFIC','unit','Traffic'),
('SWPS-UNIT-PORT','unit','Port Police'),
('SWPS-UNIT-PUBLICORDER','unit','Public Order'),
('SWPS-UNIT-CALLTAKE','unit','Call Taking'),
('SWPS-UNIT-DISPATCH','unit','Dispatch'),
('SWPS-UNIT-RADIO','unit','Radio'),
('SWPS-UNIT-GENINV','unit','General Investigations'),
('SWPS-UNIT-MAJOR','unit','Major Investigations'),
('SWPS-UNIT-FINCRIME','unit','Financial Crime'),
('SWPS-UNIT-CYBER','unit','Cybercrime'),
('SWPS-UNIT-MARITIME','unit','Maritime'),
('SWPS-UNIT-CRIMEAN','unit','Crime Analysis'),
('SWPS-UNIT-INTELDEV','unit','Intelligence Development'),
('SWPS-UNIT-THREAT','unit','Threat Assessment'),
('SWPS-UNIT-TACTICAL','unit','Tactical'),
('SWPS-UNIT-SCENES','unit','Scenes of Crime'),
('SWPS-UNIT-SAFE','unit','Safeguarding'),
('SWPS-UNIT-MISSING','unit','Missing Persons'),
('SWPS-UNIT-COMPLAINTS','unit','Complaints'),
('SWPS-UNIT-INTERNAL','unit','Internal Affairs'),
('SWPS-UNIT-INTEGRITY','unit','Integrity'),
('SWPS-UNIT-RECRUIT','unit','Recruitment'),
('SWPS-UNIT-ACADEMY','unit','Academy'),
('SWPS-UNIT-FLEET','unit','Fleet'),
('SWPS-UNIT-IT','unit','IT'),
('SWPS-UNIT-LOGISTICS','unit','Logistics'),
('SWPS-UNIT-CUSTODY','unit','Custody'),
('SWPS-UNIT-LEGAL','unit','Legal'),
('SWPS-UNIT-RECORDS','unit','Records'),
('SWPS-UNIT-PERF','unit','Performance');
CREATE VIEW sw_police.current_organisation_component AS
SELECT component_id,official_name,component_type FROM sw_police.organisation_component;


INSERT INTO sw_police.position_definition(position_id,position_title,position_type,component_id,minimum_rank_order,maximum_rank_order)
VALUES('BP08-FIXTURE-POSITION','Fixture unit commander','sworn','SWPS-UNIT-PATROL',1,9);
INSERT INTO sw_police.authorised_post(post_id,position_id,component_id,post_status,authorised_tick)
VALUES('BP08-FIXTURE-POST','BP08-FIXTURE-POSITION','SWPS-UNIT-PATROL','vacant',0);
INSERT INTO sw_police.position_definition(
  position_id,position_code,position_title,position_type,component_id,minimum_rank_order,maximum_rank_order
) VALUES
('SWPS-POS-CALLHANDLER','CALLHANDLER','Call Handler','civilian','SWPS-UNIT-CALLTAKE',NULL,NULL),
('SWPS-POS-DISPATCHER','DISPATCHER','Dispatcher','civilian','SWPS-UNIT-DISPATCH',NULL,NULL),
('SWPS-POS-ANALYST','ANALYST','Intelligence Analyst','civilian','SWPS-UNIT-CRIMEAN',NULL,NULL),
('SWPS-POS-RECRUIT','RECRUIT','Recruitment Officer','civilian','SWPS-UNIT-RECRUIT',NULL,NULL),
('SWPS-POS-RESOURCE','RESOURCE','Resource Officer','civilian','SWPS-UNIT-LOGISTICS',NULL,NULL),
('SWPS-POS-RECORDS','RECORDS','Records Officer','civilian','SWPS-UNIT-RECORDS',NULL,NULL);
INSERT INTO sw_police.position_definition(
  position_id,position_code,position_title,position_type,component_id,minimum_rank_order,maximum_rank_order
) VALUES
('SWPS-POS-UNITSUP','UNIT_SUPERVISOR','Unit Supervisor','sworn','SWPS-UNIT-PATROL',2,6),
('SWPS-POS-CUSTODY','CUSTODY_OFFICER','Custody Officer','mixed','SWPS-UNIT-CUSTODY',1,4),
('SWPS-POS-SAFEGUARD','SAFEGUARDING_OFFICER','Safeguarding Officer','mixed','SWPS-UNIT-SAFE',1,4),
('SWPS-POS-TRAINING','TRAINING_OFFICER','Training Officer','mixed','SWPS-UNIT-ACADEMY',1,5),
('SWPS-POS-PATROL','PATROL','Patrol Officer','sworn','SWPS-UNIT-PATROL',1,9),
('SWPS-POS-TRAFFIC','TRAFFIC','Traffic Officer','sworn','SWPS-UNIT-TRAFFIC',1,9),
('SWPS-POS-PORT','PORT','Port Officer','sworn','SWPS-UNIT-PORT',1,9),
('SWPS-POS-PUBLICORDER','PUBLICORDER','Public Order Officer','sworn','SWPS-UNIT-PUBLICORDER',1,9),
('SWPS-POS-INVESTIGATOR','INVESTIGATOR','Investigator','sworn','SWPS-UNIT-GENINV',1,9);



SET ROLE sw_police_owner;
CREATE TABLE sw_police.authorised_post_component_transfer(
  transfer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  post_id text NOT NULL,
  to_component_id text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0)
);
CREATE FUNCTION sw_police.authorised_post_component_owner_at(p_post_id text,p_tick bigint)
RETURNS text
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp08_fixture$
  SELECT COALESCE(
    (SELECT t.to_component_id FROM sw_police.authorised_post_component_transfer t
     WHERE t.post_id=p_post_id AND t.effective_tick<=p_tick
     ORDER BY t.effective_tick DESC,t.transfer_id DESC LIMIT 1),
    (SELECT p.component_id FROM sw_police.authorised_post p WHERE p.post_id=p_post_id)
  )
$bp08_fixture$;
RESET ROLE;

CREATE TABLE sw_police.position_reporting_relationship(
  relationship_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subordinate_post_id text NOT NULL,
  supervisor_post_id text NOT NULL,
  relationship_type text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint
);
SET ROLE sw_police_career_owner;
CREATE TABLE sw_police.career_rank_assignment(
  career_rank_assignment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  personnel_id uuid NOT NULL,
  career_id uuid NOT NULL,
  rank_code text NOT NULL,
  assignment_type text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint
);
RESET ROLE;
SET ROLE sw_police_owner;
CREATE TABLE sw_police.rank_definition(rank_code text PRIMARY KEY,rank_order smallint NOT NULL);
RESET ROLE;
SET ROLE sw_police_personnel_owner;
CREATE TABLE sw_police.personnel_qualification_reference(
  qualification_record_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL DEFAULT '1',
  verification_status text NOT NULL,
  valid_to_tick bigint,
  effective_from_tick bigint NOT NULL
);
CREATE VIEW sw_police.personnel_service_current AS
SELECT personnel_id,personnel_category,service_state,effective_from_tick,effective_to_tick
FROM sw_police.personnel_service_engagement
WHERE is_primary;
RESET ROLE;
CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text,p_tick bigint,p_personnel_id uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08_fixture$
  SELECT p.post_status FROM sw_police.authorised_post p
  WHERE p.post_id=p_post_id AND p.authorised_tick<=p_tick
$bp08_fixture$;

GRANT SELECT ON sw_police.organisation_component,sw_police.current_organisation_component,
  sw_police.position_reporting_relationship,sw_police.rank_definition TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid) TO sw_police_owner;


-- Minimal BP09 resource-provider contract for BP08 incident-dispatch reservation tests.
-- These are empty schema fixtures, not operational assets or allocations.
SET ROLE sw_police_owner;
CREATE TABLE sw_police.resource_model(
  resource_model_id text PRIMARY KEY,
  category_code text NOT NULL
);
CREATE TABLE sw_police.resource_asset(
  asset_id text PRIMARY KEY,
  resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
  lifecycle_state text NOT NULL,
  serviceability_state text NOT NULL
);
CREATE TABLE sw_police.resource_allocation(
  allocation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  unit_id text NOT NULL,
  status text NOT NULL,
  effective_to_tick bigint
);
CREATE VIEW sw_police.resource_vehicle_readiness AS
SELECT a.asset_id,
       (a.lifecycle_state='allocated'
        AND a.serviceability_state='serviceable'
        AND EXISTS (
          SELECT 1 FROM sw_police.resource_allocation ra
          WHERE ra.asset_id=a.asset_id
            AND ra.status='active'
            AND ra.effective_to_tick IS NULL
        )) AS vehicle_resource_ready
FROM sw_police.resource_asset a
JOIN sw_police.resource_model m ON m.resource_model_id=a.resource_model_id
WHERE m.category_code='vehicle';
RESET ROLE;


-- Minimal BP09 resource-provider contract for BP08 incident-dispatch reservation tests.
-- These are empty schema fixtures, not operational assets or allocations.
SET ROLE sw_police_owner;
CREATE TABLE sw_police.resource_model(
  resource_model_id text PRIMARY KEY,
  category_code text NOT NULL
);
CREATE TABLE sw_police.resource_asset(
  asset_id text PRIMARY KEY,
  resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
  lifecycle_state text NOT NULL,
  serviceability_state text NOT NULL
);
CREATE TABLE sw_police.resource_allocation(
  allocation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  unit_id text NOT NULL,
  status text NOT NULL,
  effective_to_tick bigint
);
CREATE VIEW sw_police.resource_vehicle_readiness AS
SELECT a.asset_id,
       (a.lifecycle_state='allocated'
        AND a.serviceability_state='serviceable'
        AND EXISTS (
          SELECT 1 FROM sw_police.resource_allocation ra
          WHERE ra.asset_id=a.asset_id
            AND ra.status='active'
            AND ra.effective_to_tick IS NULL
        )) AS vehicle_resource_ready
FROM sw_police.resource_asset a
JOIN sw_police.resource_model m ON m.resource_model_id=a.resource_model_id
WHERE m.category_code='vehicle';
RESET ROLE;

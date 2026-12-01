-- BP09 persistent occurrence records with a strict player/hidden-truth boundary.
-- Applied only after BP02, BP03 and BP12 foundations exist.
BEGIN;
CREATE SCHEMA IF NOT EXISTS sw_crime;

CREATE TABLE sw_crime.occurrence (
  occurrence_id text PRIMARY KEY CHECK (length(btrim(occurrence_id)) BETWEEN 1 AND 120),
  incident_id integer NOT NULL UNIQUE REFERENCES sw_incident.incident(incident_id),
  scenario_type_id text NOT NULL,
  offence_concept_code text NOT NULL,
  offence_family_code text NOT NULL,
  scenario_title text NOT NULL,
  location_ref text NOT NULL,
  spatial_id integer NOT NULL REFERENCES sw_geo.entity(spatial_id),
  occurred_tick bigint NOT NULL CHECK (occurred_tick >= 0),
  solution_fixed_tick bigint NOT NULL CHECK (solution_fixed_tick >= occurred_tick),
  source_ref text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE TABLE sw_crime.occurrence_fact (
  fact_id text PRIMARY KEY CHECK (length(btrim(fact_id)) BETWEEN 1 AND 160),
  occurrence_id text NOT NULL REFERENCES sw_crime.occurrence(occurrence_id),
  channel text NOT NULL CHECK (channel IN (
    'physical_trace','witness_observation','access_record','movement_record',
    'timeline','financial_record','document_record','digital_record',
    'communications_record','organisational_record','alternative_hypothesis'
  )),
  description text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  occurred_tick bigint NOT NULL CHECK (occurred_tick >= 0),
  discovered_tick bigint NOT NULL CHECK (discovered_tick >= occurred_tick),
  is_exculpatory boolean NOT NULL DEFAULT false,
  CHECK ((channel='alternative_hypothesis') = is_exculpatory)
);
CREATE INDEX occurrence_fact_discovery_idx
  ON sw_crime.occurrence_fact(occurrence_id,discovered_tick,fact_id);

-- NPC knowledge is deliberately separate from player-visible facts.
CREATE TABLE sw_crime.fact_knowledge (
  fact_id text NOT NULL REFERENCES sw_crime.occurrence_fact(fact_id),
  person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  source_ref text NOT NULL,
  PRIMARY KEY (fact_id,person_id)
);

-- The complete solution is never included in the public incident projection.
CREATE TABLE sw_crime.hidden_truth (
  occurrence_id text PRIMARY KEY REFERENCES sw_crime.occurrence(occurrence_id),
  perpetrator_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  victim_person_id integer NOT NULL REFERENCES sw_people.person(person_id),
  motive text NOT NULL,
  method_pattern_code text NOT NULL,
  chronology jsonb NOT NULL CHECK (jsonb_typeof(chronology)='array'),
  solution_fixed_tick bigint NOT NULL CHECK (solution_fixed_tick >= 0),
  CHECK (perpetrator_person_id <> victim_person_id)
);

CREATE VIEW sw_crime.player_occurrence AS
SELECT occurrence_id,incident_id,scenario_type_id,offence_concept_code,
       offence_family_code,scenario_title,location_ref,spatial_id,occurred_tick
FROM sw_crime.occurrence;

CREATE FUNCTION sw_crime.player_facts(
  p_occurrence_id text,
  p_as_of_tick bigint
) RETURNS TABLE (
  fact_id text,
  channel text,
  description text,
  source_ref text,
  occurred_tick bigint,
  discovered_tick bigint,
  is_exculpatory boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_crime,sw_runtime AS $facts$
DECLARE v_world_tick bigint;
BEGIN
  IF p_occurrence_id IS NULL OR length(btrim(p_occurrence_id))=0
     OR p_as_of_tick IS NULL OR p_as_of_tick<0 THEN
    RAISE EXCEPTION 'invalid occurrence fact read';
  END IF;
  SELECT world_tick INTO v_world_tick FROM sw_runtime.state WHERE singleton=1;
  IF v_world_tick IS NULL OR p_as_of_tick>v_world_tick THEN
    RAISE EXCEPTION 'fact read cannot exceed current simulation time';
  END IF;
  RETURN QUERY
    SELECT f.fact_id,f.channel,f.description,f.source_ref,
           f.occurred_tick,f.discovered_tick,f.is_exculpatory
    FROM sw_crime.occurrence_fact f
    WHERE f.occurrence_id=p_occurrence_id
      AND f.discovered_tick<=p_as_of_tick
    ORDER BY f.discovered_tick,f.fact_id;
END
$facts$;

REVOKE ALL ON SCHEMA sw_crime FROM PUBLIC;
GRANT USAGE ON SCHEMA sw_crime TO sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL TABLES IN SCHEMA sw_crime FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA sw_crime FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_crime.player_facts(text,bigint) FROM PUBLIC,sw_game_command;
GRANT SELECT ON sw_crime.player_occurrence TO sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_crime.player_facts(text,bigint) TO sw_game_readonly;
COMMIT;

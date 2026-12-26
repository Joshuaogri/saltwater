-- BP13 append-only decisions. Occurrence references are opaque; no BP14 truth is read.
CREATE TABLE sw_crime.classification_decision(
 decision_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 decision_ref text NOT NULL UNIQUE,
 source_type text NOT NULL CHECK(source_type IN('incident','occurrence','other')),
 source_ref text NOT NULL,
 incident_id integer REFERENCES sw_incident.incident(incident_id),
 category_code text REFERENCES sw_crime.classification_category(category_code),
 classification_kind text NOT NULL CHECK(classification_kind IN('crime','non_crime','unclassified')),
 status text NOT NULL CHECK(status IN('PROVISIONAL','CONFIRMED','WITHDRAWN')),
 actor_ref text NOT NULL,
 reason text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 supersedes_decision_id bigint REFERENCES sw_crime.classification_decision(decision_id),
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK((source_type='incident' AND incident_id IS NOT NULL) OR (source_type<>'incident' AND incident_id IS NULL)),
 CHECK((classification_kind='unclassified' AND category_code IS NULL) OR (classification_kind IN('crime','non_crime') AND category_code IS NOT NULL))
);
CREATE UNIQUE INDEX classification_decision_one_root_per_source_uq
 ON sw_crime.classification_decision(source_type,source_ref) WHERE supersedes_decision_id IS NULL;
CREATE UNIQUE INDEX classification_decision_one_successor_uq
 ON sw_crime.classification_decision(supersedes_decision_id) WHERE supersedes_decision_id IS NOT NULL;
CREATE INDEX classification_decision_source_history_idx
 ON sw_crime.classification_decision(source_type,source_ref,decision_id);
CREATE INDEX classification_decision_incident_idx
 ON sw_crime.classification_decision(incident_id,decision_id) WHERE incident_id IS NOT NULL;

CREATE FUNCTION sw_crime.reject_classification_mutation() RETURNS trigger
LANGUAGE plpgsql AS $bp13$
BEGIN
 RAISE EXCEPTION 'BP13 classification decisions are append-only; record a successor decision';
END
$bp13$;
CREATE TRIGGER classification_decision_immutable
 BEFORE UPDATE OR DELETE ON sw_crime.classification_decision
 FOR EACH ROW EXECUTE FUNCTION sw_crime.reject_classification_mutation();

CREATE FUNCTION sw_crime.record_classification(
 p_decision_ref text,p_source_type text,p_source_ref text,p_incident_id integer,
 p_category_code text,p_status text,p_actor_ref text,p_reason text,p_effective_tick bigint,
 p_supersedes_decision_ref text DEFAULT NULL
) RETURNS sw_crime.classification_decision
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_crime,sw_incident
AS $bp13$
DECLARE
 v_kind text;
 v_prior sw_crime.classification_decision%ROWTYPE;
 v_result sw_crime.classification_decision%ROWTYPE;
 v_incident_ref text;
BEGIN
 IF p_decision_ref IS NULL OR btrim(p_decision_ref)='' OR p_source_ref IS NULL OR btrim(p_source_ref)=''
    OR p_actor_ref IS NULL OR btrim(p_actor_ref)='' OR p_reason IS NULL OR btrim(p_reason)='' THEN
  RAISE EXCEPTION 'BP13 decision reference, source, actor and reason are required';
 END IF;
 IF p_source_type IS NULL OR p_source_type NOT IN('incident','occurrence','other')
    OR (p_source_type='incident' AND p_incident_id IS NULL)
    OR (p_source_type<>'incident' AND p_incident_id IS NOT NULL) THEN
  RAISE EXCEPTION 'BP13 source type and incident identity do not match';
 END IF;
 IF p_source_type='incident' THEN
  SELECT incident_ref INTO v_incident_ref FROM sw_incident.incident WHERE incident_id=p_incident_id;
  IF NOT FOUND OR p_source_ref NOT IN('incident:'||p_incident_id::text,v_incident_ref) THEN
   RAISE EXCEPTION 'BP13 incident source must reference the canonical BP12 incident';
  END IF;
 END IF;
 IF p_actor_ref<>'player' AND p_actor_ref !~ '^npc-director:[A-Za-z0-9][A-Za-z0-9:._-]{0,114}$' THEN
  RAISE EXCEPTION 'BP13 actor must be the player or NPC Director';
 END IF;
 IF p_status IS NULL OR p_status NOT IN('PROVISIONAL','CONFIRMED','WITHDRAWN')
    OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'BP13 status or effective tick is invalid';
 END IF;
 IF p_category_code IS NULL THEN
  v_kind:='unclassified';
 ELSE
  SELECT category_kind INTO v_kind FROM sw_crime.classification_category WHERE category_code=p_category_code;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown BP13 category code'; END IF;
 END IF;
 IF p_supersedes_decision_ref IS NOT NULL THEN
  SELECT * INTO v_prior FROM sw_crime.classification_decision
   WHERE decision_ref=p_supersedes_decision_ref FOR UPDATE;
  IF NOT FOUND OR v_prior.source_type<>p_source_type OR v_prior.source_ref<>p_source_ref
     OR EXISTS(SELECT 1 FROM sw_crime.classification_decision WHERE supersedes_decision_id=v_prior.decision_id) THEN
   RAISE EXCEPTION 'BP13 successor must supersede the current decision for the same source';
  END IF;
 ELSE
  IF EXISTS(SELECT 1 FROM sw_crime.classification_decision WHERE source_type=p_source_type AND source_ref=p_source_ref) THEN
   RAISE EXCEPTION 'BP13 source already has a decision; a reclassification must name its predecessor';
  END IF;
 END IF;
 INSERT INTO sw_crime.classification_decision(
  decision_ref,source_type,source_ref,incident_id,category_code,classification_kind,
  status,actor_ref,reason,effective_tick,supersedes_decision_id
 ) VALUES(
  p_decision_ref,p_source_type,p_source_ref,p_incident_id,p_category_code,v_kind,
  p_status,p_actor_ref,p_reason,p_effective_tick,v_prior.decision_id
 ) RETURNING * INTO v_result;
 RETURN v_result;
END
$bp13$;

CREATE VIEW sw_crime.classification_history AS
 SELECT d.*,c.label AS category_label,c.offence_concept_code
 FROM sw_crime.classification_decision d
 LEFT JOIN sw_crime.classification_category c USING(category_code);
CREATE VIEW sw_crime.current_classification AS
 SELECT h.* FROM sw_crime.classification_history h
 WHERE NOT EXISTS(SELECT 1 FROM sw_crime.classification_decision n WHERE n.supersedes_decision_id=h.decision_id);

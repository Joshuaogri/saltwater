-- BP13 family-level decisions and database-enforced hidden-truth firewall.
ALTER TABLE sw_crime.classification_decision ADD COLUMN family_code text;
ALTER TABLE sw_crime.classification_decision
 ADD CONSTRAINT classification_decision_family_category_fk
 FOREIGN KEY(category_code,family_code)
 REFERENCES sw_crime.crime_family(category_code,family_code);
ALTER TABLE sw_crime.classification_decision
 ADD CONSTRAINT classification_decision_family_crime_only_ck
 CHECK(family_code IS NULL OR classification_kind='crime');
ALTER TABLE sw_crime.classification_decision
 ADD CONSTRAINT classification_decision_hidden_truth_source_ck
 CHECK(
  lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT IN
   ('hidden_truth','hidden-truth')
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'hidden_truth:%'
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'hidden_truth/%'
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'hidden-truth:%'
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'hidden-truth/%'
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'bp14:hidden_truth%'
  AND lower(regexp_replace(btrim(source_ref),'^source:','','i')) NOT LIKE 'bp14:hidden-truth%'
 );

DROP FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,bigint,text);
CREATE FUNCTION sw_crime.record_classification(
 p_decision_ref text,p_source_type text,p_source_ref text,p_incident_id integer,
 p_category_code text,p_family_code text,p_status text,p_actor_ref text,p_reason text,
 p_effective_tick bigint,p_supersedes_decision_ref text DEFAULT NULL
) RETURNS sw_crime.classification_decision
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_crime,sw_incident
AS $bp13$
DECLARE
 v_kind text;
 v_prior sw_crime.classification_decision%ROWTYPE;
 v_result sw_crime.classification_decision%ROWTYPE;
 v_incident_ref text;
 v_source_key text;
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
 v_source_key:=lower(regexp_replace(btrim(p_source_ref),'^source:','','i'));
 IF v_source_key IN('hidden_truth','hidden-truth')
    OR v_source_key LIKE 'hidden_truth:%' OR v_source_key LIKE 'hidden_truth/%'
    OR v_source_key LIKE 'hidden-truth:%' OR v_source_key LIKE 'hidden-truth/%'
    OR v_source_key LIKE 'bp14:hidden_truth%' OR v_source_key LIKE 'bp14:hidden-truth%' THEN
  RAISE EXCEPTION 'BP14 hidden occurrence truth is not a BP13 classification source';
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
 IF p_family_code IS NOT NULL AND (v_kind<>'crime' OR NOT EXISTS(
    SELECT 1 FROM sw_crime.crime_family
    WHERE family_code=p_family_code AND category_code=p_category_code
 )) THEN
  RAISE EXCEPTION 'BP13 family must belong to the selected crime category';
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
  decision_ref,source_type,source_ref,incident_id,category_code,family_code,
  classification_kind,status,actor_ref,reason,effective_tick,supersedes_decision_id
 ) VALUES(
  p_decision_ref,p_source_type,p_source_ref,p_incident_id,p_category_code,p_family_code,
  v_kind,p_status,p_actor_ref,p_reason,p_effective_tick,v_prior.decision_id
 ) RETURNING * INTO v_result;
 RETURN v_result;
END
$bp13$;

CREATE OR REPLACE VIEW sw_crime.classification_history AS
 SELECT d.decision_id,d.decision_ref,d.source_type,d.source_ref,d.incident_id,
        d.category_code,d.classification_kind,d.status,d.actor_ref,d.reason,
        d.effective_tick,d.supersedes_decision_id,d.created_at,
        c.label AS category_label,c.offence_concept_code,d.family_code,f.label AS family_label
 FROM sw_crime.classification_decision d
 LEFT JOIN sw_crime.classification_category c USING(category_code)
 LEFT JOIN sw_crime.crime_family f USING(family_code);
CREATE OR REPLACE VIEW sw_crime.current_classification AS
 SELECT h.* FROM sw_crime.classification_history h
 WHERE NOT EXISTS(SELECT 1 FROM sw_crime.classification_decision n WHERE n.supersedes_decision_id=h.decision_id);

ALTER FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text) OWNER TO sw_crime_owner;
ALTER FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text)
 SECURITY DEFINER SET search_path=pg_catalog,sw_crime,sw_incident;
REVOKE EXECUTE ON FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_crime.record_classification(text,text,text,integer,text,text,text,text,text,bigint,text) TO sw_game_command;

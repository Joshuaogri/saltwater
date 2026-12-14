-- BP09 atomic persistence writer: canonical BP12 incident + location + parties + concealed occurrence.
-- This is applied only in the disposable PostgreSQL acceptance workflow until separately approved.
BEGIN;

CREATE OR REPLACE FUNCTION sw_crime.create_occurrence(p_payload jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_crime,sw_incident,sw_core,sw_runtime,sw_geo,sw_people
AS $bp09$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_occurrence_id text;
  v_scenario_type_id text;
  v_offence_concept_code text;
  v_offence_family_code text;
  v_scenario_title text;
  v_location_ref text;
  v_spatial_id integer;
  v_occurred_tick bigint;
  v_solution_fixed_tick bigint;
  v_source_ref text;
  v_victim_id integer;
  v_witness_id integer;
  v_perpetrator_id integer;
  v_motive text;
  v_method_pattern_code text;
  v_chronology jsonb;
  v_incident_id integer;
  v_prior sw_crime.occurrence%ROWTYPE;
  v_fact jsonb;
  v_known jsonb;
  v_person_id integer;
  v_event_type_id smallint;
  v_event_id bigint;
  v_party_role text;
  v_party_person_id integer;
  v_party_source_ref text;
  v_fact_count integer:=0;
  v_existing_count integer;
  v_witness_knowledge_count integer:=0;
  v_observed_witness_id integer;
BEGIN
  IF p_payload IS NULL OR jsonb_typeof(p_payload)<>'object'
     OR jsonb_typeof(p_payload->'facts')<>'array'
     OR jsonb_array_length(p_payload->'facts')<1
     OR jsonb_typeof(p_payload->'hidden_truth')<>'object'
     OR jsonb_typeof(p_payload->'hidden_truth'->'chronology')<>'array' THEN
    RAISE EXCEPTION 'invalid BP09 occurrence payload';
  END IF;

  v_occurrence_id:=p_payload->>'occurrence_id';
  v_scenario_type_id:=p_payload->>'scenario_type_id';
  v_offence_concept_code:=p_payload->>'offence_concept_code';
  v_offence_family_code:=p_payload->>'offence_family_code';
  v_scenario_title:=p_payload->>'scenario_title';
  v_location_ref:=p_payload->>'location_ref';
  v_spatial_id:=(p_payload->>'spatial_id')::integer;
  v_occurred_tick:=(p_payload->>'occurred_tick')::bigint;
  v_solution_fixed_tick:=(p_payload->>'solution_fixed_tick')::bigint;
  v_source_ref:=p_payload->>'source_ref';
  v_victim_id:=(p_payload->>'victim_person_id')::integer;
  v_witness_id:=NULLIF(p_payload->>'witness_person_id','')::integer;
  v_perpetrator_id:=(p_payload->'hidden_truth'->>'perpetrator_person_id')::integer;
  v_motive:=p_payload->'hidden_truth'->>'motive';
  v_method_pattern_code:=p_payload->'hidden_truth'->>'method_pattern_code';
  v_chronology:=p_payload->'hidden_truth'->'chronology';

  IF v_occurrence_id IS NULL OR length(btrim(v_occurrence_id)) NOT BETWEEN 1 AND 120
     OR v_scenario_type_id IS NULL OR btrim(v_scenario_type_id)=''
     OR v_offence_concept_code IS NULL OR btrim(v_offence_concept_code)=''
     OR v_offence_family_code IS NULL OR btrim(v_offence_family_code)=''
     OR v_scenario_title IS NULL OR btrim(v_scenario_title)=''
     OR v_location_ref IS NULL OR btrim(v_location_ref)=''
     OR v_spatial_id IS NULL OR v_spatial_id<1
     OR v_occurred_tick IS NULL OR v_occurred_tick<0
     OR v_solution_fixed_tick IS NULL OR v_solution_fixed_tick<v_occurred_tick
     OR v_source_ref IS NULL OR v_source_ref<>'bp09:occurrence:'||v_occurrence_id
     OR v_victim_id IS NULL OR v_victim_id<1
     OR v_perpetrator_id IS NULL OR v_perpetrator_id<1
     OR v_perpetrator_id=v_victim_id
     OR v_motive IS NULL OR btrim(v_motive)=''
     OR v_method_pattern_code IS NULL OR btrim(v_method_pattern_code)=''
     OR v_chronology IS NULL OR jsonb_typeof(v_chronology)<>'array' THEN
    RAISE EXCEPTION 'BP09 occurrence payload has invalid identity or concealed truth fields';
  END IF;
  IF v_witness_id IS NOT NULL AND (v_witness_id=v_victim_id OR v_witness_id=v_perpetrator_id) THEN
    RAISE EXCEPTION 'BP09 witness must be distinct from victim and perpetrator';
  END IF;

  -- The witness party must be the sole person whose knowledge is explicitly
  -- grounded in a witness-observation fact. Some scenarios have no witness.
  SELECT count(DISTINCT known.person_id),
         min(known.person_id)::integer
  INTO v_witness_knowledge_count,v_observed_witness_id
  FROM jsonb_array_elements(p_payload->'facts') AS fact(value)
  CROSS JOIN LATERAL jsonb_array_elements_text(
    CASE WHEN jsonb_typeof(fact.value->'known_to_person_ids')='array'
      THEN fact.value->'known_to_person_ids' ELSE '[]'::jsonb END
  ) AS known(person_id)
  WHERE fact.value->>'channel'='witness_observation';

  IF v_witness_knowledge_count>1
     OR (v_witness_knowledge_count=0 AND v_witness_id IS NOT NULL)
     OR (v_witness_knowledge_count=1 AND v_witness_id IS DISTINCT FROM v_observed_witness_id) THEN
    RAISE EXCEPTION 'BP09 witness identity must match the sole witness-observation knowledge identity';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_occurrence_id, 9009));
  SELECT * INTO v_prior FROM sw_crime.occurrence WHERE occurrence_id=v_occurrence_id;
  IF FOUND THEN
    IF v_prior.source_ref<>v_source_ref
       OR v_prior.scenario_type_id<>v_scenario_type_id
       OR v_prior.offence_concept_code<>v_offence_concept_code
       OR v_prior.offence_family_code<>v_offence_family_code
       OR v_prior.scenario_title<>v_scenario_title
       OR v_prior.location_ref<>v_location_ref
       OR v_prior.spatial_id<>v_spatial_id
       OR v_prior.occurred_tick<>v_occurred_tick
       OR v_prior.solution_fixed_tick<>v_solution_fixed_tick
       OR NOT EXISTS (
         SELECT 1 FROM sw_crime.hidden_truth h
         WHERE h.occurrence_id=v_occurrence_id
           AND h.perpetrator_person_id=v_perpetrator_id
           AND h.victim_person_id=v_victim_id
           AND h.motive=v_motive
           AND h.method_pattern_code=v_method_pattern_code
           AND h.chronology=v_chronology
           AND h.solution_fixed_tick=v_solution_fixed_tick
       ) THEN
      RAISE EXCEPTION 'BP09 occurrence idempotency key conflicts with prior truth';
    END IF;
    SELECT count(*) INTO v_existing_count FROM sw_crime.occurrence_fact
    WHERE occurrence_id=v_occurrence_id;
    IF v_existing_count<>jsonb_array_length(p_payload->'facts')
       OR EXISTS (
         SELECT 1
         FROM jsonb_array_elements(p_payload->'facts') AS incoming(value)
         WHERE NOT EXISTS (
           SELECT 1 FROM sw_crime.occurrence_fact f
           WHERE f.occurrence_id=v_occurrence_id
             AND f.fact_id=incoming.value->>'fact_id'
             AND f.channel=incoming.value->>'channel'
             AND f.description=incoming.value->>'description'
             AND f.source_ref=incoming.value->>'source_ref'
             AND f.occurred_tick=(incoming.value->>'occurred_tick')::bigint
             AND f.discovered_tick=(incoming.value->>'discovered_tick')::bigint
             AND f.is_exculpatory=(incoming.value->>'is_exculpatory')::boolean
             AND (SELECT count(*) FROM sw_crime.fact_knowledge k
                  WHERE k.fact_id=f.fact_id)=
                 jsonb_array_length(incoming.value->'known_to_person_ids')
             AND NOT EXISTS (
               SELECT 1
               FROM jsonb_array_elements_text(incoming.value->'known_to_person_ids') AS known(person_id)
               WHERE NOT EXISTS (
                 SELECT 1 FROM sw_crime.fact_knowledge k
                 WHERE k.fact_id=f.fact_id AND k.person_id=known.person_id::integer
               )
             )
         )
       )
       OR NOT EXISTS (
         SELECT 1 FROM sw_incident.incident_location l
         WHERE l.incident_id=v_prior.incident_id
           AND l.location_type='canonical_spatial'
           AND l.location_ref=v_location_ref AND l.spatial_id=v_spatial_id
       )
       OR NOT EXISTS (
         SELECT 1 FROM sw_incident.incident_party p
         WHERE p.incident_id=v_prior.incident_id
           AND p.person_id=v_victim_id AND p.role_code='victim'
       )
       OR (v_witness_id IS NOT NULL AND NOT EXISTS (
         SELECT 1 FROM sw_incident.incident_party p
         WHERE p.incident_id=v_prior.incident_id
           AND p.person_id=v_witness_id AND p.role_code='witness'
       ))
       OR (SELECT count(*) FROM sw_incident.incident_party p
           WHERE p.incident_id=v_prior.incident_id
             AND p.role_code IN ('victim','witness'))<>
          (1+CASE WHEN v_witness_id IS NULL THEN 0 ELSE 1 END) THEN
      RAISE EXCEPTION 'BP09 occurrence idempotency replay conflicts with its persisted facts, knowledge or incident links';
    END IF;
    RETURN v_prior.incident_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'BP09 occurrence persistence requires running player-present simulation';
  END IF;
  IF v_occurred_tick>v_runtime.world_tick OR v_solution_fixed_tick>v_runtime.world_tick THEN
    RAISE EXCEPTION 'BP09 occurrence and solution must be fixed no later than current simulation time';
  END IF;
  IF sw_runtime.resolve_bp02_location(v_location_ref)<>v_spatial_id
     OR NOT EXISTS (SELECT 1 FROM sw_geo.entity WHERE spatial_id=v_spatial_id)
     OR NOT EXISTS (SELECT 1 FROM sw_geo.version
                    WHERE spatial_id=v_spatial_id AND active
                      AND name IS NOT NULL)
     OR NOT EXISTS (SELECT 1 FROM sw_people.person WHERE person_id=v_victim_id)
     OR NOT EXISTS (SELECT 1 FROM sw_people.person WHERE person_id=v_perpetrator_id)
     OR (v_witness_id IS NOT NULL AND NOT EXISTS
         (SELECT 1 FROM sw_people.person WHERE person_id=v_witness_id)) THEN
    RAISE EXCEPTION 'BP09 occurrence references a missing canonical person or active spatial entity';
  END IF;

  -- Validate every fact and every NPC knowledge identity before creating the incident.
  FOR v_fact IN SELECT value FROM jsonb_array_elements(p_payload->'facts')
  LOOP
    IF jsonb_typeof(v_fact)<>'object'
       OR coalesce(v_fact->>'fact_id','')=''
       OR length(v_fact->>'fact_id')>160
       OR coalesce(v_fact->>'channel','') NOT IN
          ('physical_trace','witness_observation','access_record','movement_record',
           'timeline','financial_record','document_record','digital_record',
           'communications_record','organisational_record','alternative_hypothesis')
       OR coalesce(v_fact->>'description','')=''
       OR coalesce(v_fact->>'source_ref','')=''
       OR (v_fact->>'occurred_tick') IS NULL
       OR (v_fact->>'discovered_tick') IS NULL
       OR (v_fact->>'occurred_tick')::bigint<0
       OR (v_fact->>'discovered_tick')::bigint<(v_fact->>'occurred_tick')::bigint
       OR (v_fact->>'is_exculpatory') IS NULL
       OR jsonb_typeof(v_fact->'known_to_person_ids') IS DISTINCT FROM 'array'
       OR ((v_fact->>'channel')='alternative_hypothesis') IS DISTINCT FROM
          ((v_fact->>'is_exculpatory')::boolean) THEN
      RAISE EXCEPTION 'BP09 occurrence contains an invalid fact';
    END IF;
    FOR v_known IN SELECT value FROM jsonb_array_elements(v_fact->'known_to_person_ids')
    LOOP
      v_person_id:=(v_known #>> '{}')::integer;
      IF v_person_id<1 OR NOT EXISTS
         (SELECT 1 FROM sw_people.person WHERE person_id=v_person_id) THEN
        RAISE EXCEPTION 'BP09 fact knowledge references a missing canonical person';
      END IF;
    END LOOP;
    v_fact_count:=v_fact_count+1;
  END LOOP;

  -- No perpetrator identity or solution detail is placed in the BP12 report text.
  v_incident_id:=sw_incident.create_incident(
    'system',v_source_ref,
    'Reported criminal occurrence: '||v_scenario_title||'. Location: '||v_location_ref||'.',
    'system:bp09-occurrence-writer',
    'bp09-occurrence:'||md5(v_occurrence_id),
    NULL,'not_applicable',v_offence_concept_code,NULL,'unassessed',
    NULL,NULL,'raw','unknown',v_occurred_tick
  );

  PERFORM sw_incident.add_incident_location(
    v_incident_id,'primary','canonical_spatial',v_location_ref,v_spatial_id,
    'Canonical occurrence location: '||v_location_ref,'high',
    'system:bp09-occurrence-writer','BP09:occurrence-persistence',
    v_source_ref||':location',v_source_ref||':location-address',
    'bp09-location:'||md5(v_occurrence_id)
  );

  INSERT INTO sw_crime.occurrence(
    occurrence_id,incident_id,scenario_type_id,offence_concept_code,
    offence_family_code,scenario_title,location_ref,spatial_id,
    occurred_tick,solution_fixed_tick,source_ref
  ) VALUES (
    v_occurrence_id,v_incident_id,v_scenario_type_id,v_offence_concept_code,
    v_offence_family_code,v_scenario_title,v_location_ref,v_spatial_id,
    v_occurred_tick,v_solution_fixed_tick,v_source_ref
  );

  -- Link only victim and designated witness to the ordinary incident party projection.
  -- The perpetrator remains exclusively in sw_crime.hidden_truth.
  SELECT event_type_id INTO v_event_type_id
  FROM sw_core.event_type WHERE event_code='INCIDENT_PARTY_LINKED';
  FOR v_party_role,v_party_person_id IN
    SELECT 'victim'::text,v_victim_id
    UNION ALL
    SELECT 'witness'::text,v_witness_id WHERE v_witness_id IS NOT NULL
  LOOP
    v_party_source_ref:=v_source_ref||':party:'||v_party_role;
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES (
      v_event_type_id,now(),v_runtime.world_tick,'incident',v_incident_id,
      v_party_source_ref,
      jsonb_build_object('role_code',v_party_role,'person_id',v_party_person_id,
                         'source_ref',v_party_source_ref),
      'bp09-party:'||md5(v_occurrence_id)||':'||v_party_role
    ) RETURNING event_id INTO v_event_id;
    INSERT INTO sw_incident.incident_party(
      incident_id,person_id,role_code,identity_state,effective_tick,source_event_id,source_ref
    ) VALUES (
      v_incident_id,v_party_person_id,v_party_role,'verified',
      v_runtime.world_tick,v_event_id,v_party_source_ref
    );
    INSERT INTO sw_incident.incident_event(
      incident_id,source_event_id,event_kind,effective_tick,actor_ref,
      source_ref,reason
    ) VALUES (
      v_incident_id,v_event_id,'party_linked',v_runtime.world_tick,
      'system:bp09-occurrence-writer',v_party_source_ref,
      'Canonical occurrence victim or designated witness linked'
    );
    UPDATE sw_runtime.state SET last_event_id=v_event_id,updated_at=now()
    WHERE singleton=1;
  END LOOP;

  INSERT INTO sw_crime.hidden_truth(
    occurrence_id,perpetrator_person_id,victim_person_id,motive,
    method_pattern_code,chronology,solution_fixed_tick
  ) VALUES (
    v_occurrence_id,v_perpetrator_id,v_victim_id,v_motive,
    v_method_pattern_code,v_chronology,v_solution_fixed_tick
  );

  FOR v_fact IN SELECT value FROM jsonb_array_elements(p_payload->'facts')
  LOOP
    INSERT INTO sw_crime.occurrence_fact(
      fact_id,occurrence_id,channel,description,source_ref,
      occurred_tick,discovered_tick,is_exculpatory
    ) VALUES (
      v_fact->>'fact_id',v_occurrence_id,v_fact->>'channel',
      v_fact->>'description',v_fact->>'source_ref',
      (v_fact->>'occurred_tick')::bigint,(v_fact->>'discovered_tick')::bigint,
      (v_fact->>'is_exculpatory')::boolean
    );
    FOR v_known IN SELECT value FROM jsonb_array_elements(v_fact->'known_to_person_ids')
    LOOP
      v_person_id:=(v_known #>> '{}')::integer;
      INSERT INTO sw_crime.fact_knowledge(fact_id,person_id,source_ref)
      VALUES (v_fact->>'fact_id',v_person_id,
              (v_fact->>'source_ref')||':known-to:'||v_person_id::text);
    END LOOP;
  END LOOP;

  RETURN v_incident_id;
END
$bp09$;

REVOKE ALL ON FUNCTION sw_crime.create_occurrence(jsonb) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_crime.create_occurrence(jsonb) TO sw_game_command;

COMMIT;

-- BP09 atomic writer positive path, replay, rollback and public/hidden separation.
-- Run after BP12 incident acceptance has activated the disposable simulation.
BEGIN;
DO $bp09_writer$
DECLARE
  v_world_tick bigint;
  v_state smallint;
  v_present boolean;
  v_bootstrap_open boolean;
  v_people integer[];
  v_victim integer;
  v_witness integer;
  v_perpetrator integer;
  v_other integer;
  v_location_ref text;
  v_spatial_id integer;
  v_payload jsonb;
  v_incident_id integer;
  v_replay_id integer;
  v_before_incidents bigint;
  v_after_incidents bigint;
  v_failed boolean:=false;
  v_count integer;
BEGIN
  -- BP12 acceptance runs in its own rollback transaction; activate this fixture again here.
  SELECT state,player_present,bootstrap_open
  INTO v_state,v_present,v_bootstrap_open
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state=0 THEN
    UPDATE sw_runtime.state SET state=1 WHERE singleton=1;
    v_state:=1;
  END IF;
  IF v_state=1 THEN
    IF v_bootstrap_open THEN
      UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
    END IF;
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
    v_state:=2;
    v_present:=true;
  ELSIF NOT (v_state=2 AND v_present) THEN
    RAISE EXCEPTION 'BP09 writer acceptance cannot activate runtime from state %, player_present %',v_state,v_present;
  END IF;

  SELECT world_tick INTO v_world_tick
  FROM sw_runtime.state WHERE singleton=1;

  -- Create isolated canonical BP03 identities through the normal SW-UNS/person writer.
  v_victim:=sw_people.create_person(
    'BP09Victim','Acceptance001','bp09:writer-acceptance:person:victim',
    'system:bp09-test','Disposable BP09 occurrence-writer acceptance fixture'
  );
  v_witness:=sw_people.create_person(
    'BP09Witness','Acceptance001','bp09:writer-acceptance:person:witness',
    'system:bp09-test','Disposable BP09 occurrence-writer acceptance fixture'
  );
  v_perpetrator:=sw_people.create_person(
    'BP09Suspect','Acceptance001','bp09:writer-acceptance:person:suspect',
    'system:bp09-test','Disposable BP09 occurrence-writer acceptance fixture'
  );
  v_other:=sw_people.create_person(
    'BP09Other','Acceptance001','bp09:writer-acceptance:person:other',
    'system:bp09-test','Disposable BP09 occurrence-writer acceptance fixture'
  );
  IF v_victim=v_witness OR v_victim=v_perpetrator OR v_witness=v_perpetrator
     OR v_other IN (v_victim,v_witness,v_perpetrator) THEN
    RAISE EXCEPTION 'BP09 fixture identities were not distinct canonical BP03 people';
  END IF;

  SELECT 'bp02:'||m.bp02_table||':'||m.bp02_source_id,m.spatial_id
  INTO v_location_ref,v_spatial_id
  FROM sw_runtime.bp02_identity_map m
  JOIN sw_geo.version g ON g.spatial_id=m.spatial_id AND g.active
  ORDER BY CASE m.bp02_table
    WHEN 'bp02_access_point' THEN 1
    WHEN 'bp02_address' THEN 2
    WHEN 'bp02_parcel' THEN 3
    WHEN 'bp02_neighbourhood' THEN 4
    ELSE 5 END,
    m.bp02_table,m.bp02_source_id
  LIMIT 1;
  IF v_spatial_id IS NULL THEN
    RAISE EXCEPTION 'BP09 writer acceptance requires one active canonical BP02 location';
  END IF;

  v_payload:=jsonb_build_object(
    'occurrence_id','BP09-WRITER-ACCEPTANCE-001',
    'scenario_type_id','fixture:burglary:access:commercial',
    'offence_concept_code','fixture_offence',
    'offence_family_code','property_offence',
    'scenario_title','Commercial premises burglary',
    'location_ref',v_location_ref,
    'spatial_id',v_spatial_id,
    'occurred_tick',v_world_tick,
    'solution_fixed_tick',v_world_tick,
    'source_ref','bp09:occurrence:BP09-WRITER-ACCEPTANCE-001',
    'victim_person_id',v_victim,
    'witness_person_id',v_witness,
    'hidden_truth',jsonb_build_object(
      'perpetrator_person_id',v_perpetrator,
      'victim_person_id',v_victim,
      'motive','A concealed commercial dispute',
      'method_pattern_code','controlled_access',
      'chronology',jsonb_build_array(
        jsonb_build_object('event','preparation','tick',v_world_tick),
        jsonb_build_object('event','offence','tick',v_world_tick),
        jsonb_build_object('event','departure','tick',v_world_tick+1)
      ),
      'solution_fixed_tick',v_world_tick
    ),
    'facts',jsonb_build_array(
      jsonb_build_object(
        'fact_id','BP09-WRITER-ACCEPTANCE-001-F01',
        'channel','physical_trace',
        'description','A preserved physical trace was recovered from the scene.',
        'source_ref','bp09:writer-acceptance:physical',
        'occurred_tick',v_world_tick,
        'discovered_tick',v_world_tick,
        'is_exculpatory',false,
        'known_to_person_ids',jsonb_build_array(v_victim)
      ),
      jsonb_build_object(
        'fact_id','BP09-WRITER-ACCEPTANCE-001-F02',
        'channel','witness_observation',
        'description','A witness observed a person near the premises during the relevant period.',
        'source_ref','bp09:writer-acceptance:witness',
        'occurred_tick',v_world_tick+1,
        'discovered_tick',v_world_tick+2,
        'is_exculpatory',false,
        'known_to_person_ids',jsonb_build_array(v_witness)
      ),
      jsonb_build_object(
        'fact_id','BP09-WRITER-ACCEPTANCE-001-F03',
        'channel','alternative_hypothesis',
        'description','A separate access circumstance offers a competing explanation.',
        'source_ref','bp09:writer-acceptance:alternative',
        'occurred_tick',v_world_tick+1,
        'discovered_tick',v_world_tick+5,
        'is_exculpatory',true,
        'known_to_person_ids','[]'::jsonb
      )
    )
  );

  SELECT count(*) INTO v_before_incidents FROM sw_incident.incident;
  v_incident_id:=sw_crime.create_occurrence(v_payload);
  IF v_incident_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM sw_crime.occurrence
    WHERE occurrence_id=v_payload->>'occurrence_id'
      AND incident_id=v_incident_id
      AND spatial_id=v_spatial_id
  ) THEN
    RAISE EXCEPTION 'BP09 writer did not persist the canonical occurrence';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_incident.incident_location
    WHERE incident_id=v_incident_id AND spatial_id=v_spatial_id
      AND location_ref=v_location_ref AND location_type='canonical_spatial'
  ) THEN
    RAISE EXCEPTION 'BP09 writer did not create the event-backed BP12 canonical location';
  END IF;
  IF (SELECT count(*) FROM sw_incident.incident_party
      WHERE incident_id=v_incident_id AND role_code IN ('victim','witness'))<>2
     OR EXISTS (SELECT 1 FROM sw_incident.incident_party
                WHERE incident_id=v_incident_id AND person_id=v_perpetrator) THEN
    RAISE EXCEPTION 'BP09 party links leaked or omitted a case identity';
  END IF;
  IF (SELECT count(*) FROM sw_incident.incident_event
      WHERE incident_id=v_incident_id AND event_kind='party_linked')<>2 THEN
    RAISE EXCEPTION 'BP09 party links lack their immutable BP12 event history';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_crime.hidden_truth
    WHERE occurrence_id=v_payload->>'occurrence_id'
      AND perpetrator_person_id=v_perpetrator
      AND victim_person_id=v_victim
  ) THEN
    RAISE EXCEPTION 'BP09 concealed truth was not persisted';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_crime.fact_knowledge
    WHERE fact_id='BP09-WRITER-ACCEPTANCE-001-F02' AND person_id=v_witness
  ) OR EXISTS (
    SELECT 1 FROM sw_crime.fact_knowledge
    WHERE fact_id='BP09-WRITER-ACCEPTANCE-001-F02' AND person_id<>v_witness
  ) THEN
    RAISE EXCEPTION 'BP09 witness knowledge is not source-bounded';
  END IF;
  SELECT count(*) INTO v_count
  FROM sw_crime.player_facts(v_payload->>'occurrence_id',v_world_tick);
  IF v_count<>1 THEN
    RAISE EXCEPTION 'BP09 player fact reader exposed undiscovered facts or hid a discovered fact';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='sw_crime' AND table_name='player_occurrence'
      AND column_name IN ('perpetrator_person_id','motive','method_pattern_code','chronology')
  ) THEN
    RAISE EXCEPTION 'BP09 player occurrence projection contains concealed solution columns';
  END IF;
  IF (SELECT original_report_text FROM sw_incident.incident WHERE incident_id=v_incident_id)
       <>'Reported criminal occurrence: '||(v_payload->>'scenario_title')||
         '. Location: '||(v_payload->>'location_ref')||'.' THEN
    RAISE EXCEPTION 'BP09 incident report contains content outside the approved non-solution projection';
  END IF;

  -- A different canonical person cannot be substituted as the witness
  -- when the witness-observation fact is known only to v_witness.
  v_failed:=false;
  BEGIN
    PERFORM sw_crime.create_occurrence(
      jsonb_set(
        jsonb_set(
          jsonb_set(v_payload,'{occurrence_id}','"BP09-WRITER-WITNESS-MISMATCH-002"',false),
          '{source_ref}','"bp09:occurrence:BP09-WRITER-WITNESS-MISMATCH-002"',false
        ),
        '{witness_person_id}',to_jsonb(v_other),false
      )
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed:=true;
  END;
  IF NOT v_failed
     OR EXISTS (SELECT 1 FROM sw_crime.occurrence
                WHERE occurrence_id='BP09-WRITER-WITNESS-MISMATCH-002') THEN
    RAISE EXCEPTION 'BP09 accepted a witness identity inconsistent with witness-observation knowledge';
  END IF;
  SELECT count(*) INTO v_after_incidents FROM sw_incident.incident;
  IF v_after_incidents<>v_before_incidents+1 THEN
    RAISE EXCEPTION 'BP09 rejected witness mismatch but left a partial incident';
  END IF;

  v_replay_id:=sw_crime.create_occurrence(v_payload);
  IF v_replay_id<>v_incident_id THEN
    RAISE EXCEPTION 'BP09 exact replay did not return the original BP12 incident';
  END IF;
  SELECT count(*) INTO v_after_incidents FROM sw_incident.incident;
  IF v_after_incidents<>v_before_incidents+1 THEN
    RAISE EXCEPTION 'BP09 exact replay created a duplicate incident';
  END IF;

  -- A conflicting payload must fail before adding a second incident/occurrence.
  v_failed:=false;
  BEGIN
    PERFORM sw_crime.create_occurrence(
      jsonb_set(v_payload,'{scenario_title}','"Conflicting scenario"',false)
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed:=true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'BP09 conflicting occurrence replay was accepted';
  END IF;

  -- Missing canonical person must roll back before any incident or occurrence is committed.
  v_failed:=false;
  BEGIN
    PERFORM sw_crime.create_occurrence(
      jsonb_set(
        jsonb_set(
          jsonb_set(v_payload,'{occurrence_id}','"BP09-WRITER-ROLLBACK-002"',false),
          '{source_ref}','"bp09:occurrence:BP09-WRITER-ROLLBACK-002"',false
        ),
        '{hidden_truth,perpetrator_person_id}','999999999',false
      )
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed:=true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'BP09 invalid canonical identity was accepted';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_crime.occurrence
             WHERE occurrence_id='BP09-WRITER-ROLLBACK-002') THEN
    RAISE EXCEPTION 'BP09 failed write left a partial occurrence';
  END IF;

  IF NOT has_function_privilege('sw_game_command','sw_crime.create_occurrence(jsonb)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_crime.create_occurrence(jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'BP09 occurrence writer execution grant is not command-role only';
  END IF;
  RAISE NOTICE 'BP09 atomic occurrence writer positive path, replay, rollback and concealment checks passed';
END
$bp09_writer$;
ROLLBACK;

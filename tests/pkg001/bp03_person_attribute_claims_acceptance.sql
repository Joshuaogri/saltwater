\\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0;
UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false
WHERE singleton=1 AND state=1 AND bootstrap_open=true AND world_tick=0;
DO $$
DECLARE
  v_person integer;
  v_source integer;
  v_source_event bigint;
  v_claim bigint;
  v_replay bigint;
  v_second bigint;
BEGIN
  v_person:=sw_people.create_person(
    'Jordan','Candidate','BP03-CLAIM-ACCEPTANCE:PERSON',
    'test:bp03','Disposable BP03 attribute claim target');
  v_source:=sw_people.create_person(
    'Casey','Source','BP03-CLAIM-ACCEPTANCE:SOURCE',
    'test:bp03','Disposable BP03 attribute source');
  SELECT last_event_id INTO STRICT v_source_event
    FROM sw_people.person WHERE person_id=v_source;

  v_claim:=sw_people.record_person_attribute_claim(
    v_person,'occupation_ref',
    '{"occupation_id":"OCC-LOG-001","employer_ref":"BP04:BUSINESS:001"}'::jsonb,
    'confirmed',0.950,0,v_source_event,NULL,
    'BP03-CLAIM:OCCUPATION-001','test:bp03','Sourced fictional occupation claim');
  v_replay:=sw_people.record_person_attribute_claim(
    v_person,'occupation_ref',
    '{"occupation_id":"OCC-LOG-001","employer_ref":"BP04:BUSINESS:001"}'::jsonb,
    'confirmed',0.950,0,v_source_event,NULL,
    'BP03-CLAIM:OCCUPATION-001','test:bp03','Idempotent replay');
  IF v_claim<>v_replay THEN
    RAISE EXCEPTION 'attribute claim replay created a duplicate';
  END IF;

  v_second:=sw_people.record_person_attribute_claim(
    v_person,'occupation_ref',
    '{"occupation_id":"OCC-HEA-001","employer_ref":"BP04:BUSINESS:002"}'::jsonb,
    'reported',0.700,0,v_source_event,NULL,
    'BP03-CLAIM:OCCUPATION-002','test:bp03','Independent conflicting occupation claim');
  IF v_claim=v_second OR
     (SELECT count(*) FROM sw_people.person_attribute_claim
      WHERE person_id=v_person AND attribute_code='occupation_ref')<>2 THEN
    RAISE EXCEPTION 'independent occupation claims were not preserved';
  END IF;

  PERFORM sw_people.record_person_attribute_claim(
    v_person,'skill_ref','{"skill_id":"communication"}'::jsonb,
    'confirmed',0.900,0,v_source_event,NULL,
    'BP03-CLAIM:SKILL-001','test:bp03','Sourced skill claim');

  IF NOT EXISTS(
    SELECT 1 FROM sw_people.person_attribute_claim_current
    WHERE person_id=v_person AND attribute_code='skill_ref'
      AND attribute_value->>'skill_id'='communication'
  ) THEN
    RAISE EXCEPTION 'effective skill claim missing from current projection';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_people.person_attribute_claim_summary
    WHERE person_id=v_person AND attribute_code='occupation_ref'
      AND claim_count=2
  ) THEN
    RAISE EXCEPTION 'occupation claim summary failed to reconcile';
  END IF;

  BEGIN
    UPDATE sw_people.person_attribute_claim SET confidence=0.990
    WHERE claim_id=v_claim;
    RAISE EXCEPTION 'append-only claim mutation unexpectedly succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='append-only claim mutation unexpectedly succeeded' THEN RAISE; END IF;
  END;
END $$;
ROLLBACK;

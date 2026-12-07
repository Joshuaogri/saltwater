\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0;
UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false
WHERE singleton=1 AND state=1 AND bootstrap_open=true AND world_tick=0;
DO $$
DECLARE v_person integer; v_source integer; v_source_event bigint; v_claim1 bigint; v_claim2 bigint; v_retry bigint;
BEGIN
 v_person:=sw_people.create_person('Jordan','Claims','BP03-CLAIM-ACCEPTANCE:PERSON',
  'test:bp03','Disposable BP03 attribute claim target');
 v_source:=sw_people.create_person('Casey','Source','BP03-CLAIM-ACCEPTANCE:SOURCE',
  'test:bp03','Disposable BP03 attribute source');
 SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_source;
 v_claim1:=sw_people.record_person_attribute_claim(v_person,'age_range',
  '{"minimum":28,"maximum":34}'::jsonb,'estimated',0.650,0,v_source_event,NULL,
  'BP03-CLAIM:AGE-ESTIMATE','test:bp03','An estimated age range from a fictional source');
 v_retry:=sw_people.record_person_attribute_claim(v_person,'age_range',
  '{"minimum":28,"maximum":34}'::jsonb,'estimated',0.650,0,v_source_event,NULL,
  'BP03-CLAIM:AGE-ESTIMATE','test:bp03','Idempotent replay');

 IF v_claim1<>v_retry THEN RAISE EXCEPTION 'attribute claim replay created a duplicate'; END IF;
 -- source_ref is globally unique even when a different person retries it.
 BEGIN
  PERFORM sw_people.record_person_attribute_claim(v_source,'age_range',
   '{"minimum":28,"maximum":34}'::jsonb,'estimated',0.650,0,v_source_event,NULL,
   'BP03-CLAIM:AGE-ESTIMATE','test:bp03','Cross-person source_ref collision must fail');
  RAISE EXCEPTION 'cross-person source_ref collision unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='cross-person source_ref collision unexpectedly accepted' THEN RAISE; END IF;
 END;
 v_claim2:=sw_people.record_person_attribute_claim(v_person,'age_range',
  '{"minimum":31,"maximum":37}'::jsonb,'disputed',0.400,0,v_source_event,NULL,
  'BP03-CLAIM:AGE-DISPUTED','test:bp03','A conflicting sourced claim');
 IF v_claim1=v_claim2 THEN RAISE EXCEPTION 'conflicting claims collapsed to one identity'; END IF;
 IF (SELECT count(*) FROM sw_people.person_attribute_claim
  WHERE person_id=v_person AND attribute_code='age_range')<>2 THEN
  RAISE EXCEPTION 'conflicting age claims were not preserved independently';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_attribute_claim_summary
  WHERE person_id=v_person AND attribute_code='age_range'
   AND claim_count=2 AND disputed_claim_count=1) THEN
  RAISE EXCEPTION 'attribute claim summary did not reconcile';
 END IF;
 BEGIN
  UPDATE sw_people.person_attribute_claim SET confidence=0.99 WHERE claim_id=v_claim1;
  RAISE EXCEPTION 'attribute claim mutation unexpectedly accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='attribute claim mutation unexpectedly accepted' THEN RAISE; END IF;
 END;
 -- Education remains a compact person-linked reference, not a duplicate education system.
 PERFORM sw_people.record_person_attribute_claim(v_person,'education_ref',
  '{"provider_ref":"BP04:PROVIDER:COLLEGE-01","programme_ref":"EDU:PROGRAMME:GENERAL-01","enrolment_status":"unknown","attendance_status":"unknown","completion_status":"unknown","issuer_ref":null,"award_date":null,"bp37_schedule_ref":"BP37:SCHEDULE:01","bp33_staff_ref":"BP33:STAFF:01","bp32_credential_ref":"BP32:CREDENTIAL:01"}'::jsonb,
  'reported',0.500,0,v_source_event,NULL,'BP03-CLAIM:EDUCATION-REF','test:bp03',
  'Reference-only education history; unknowns intentionally preserved');
 -- Health/care data are references only; clinical detail remains with the owning evidence/health domain.
 PERFORM sw_people.record_person_attribute_claim(v_person,'health_event_ref',
  '{"event_ref":"BP24:REPORT:INJURY-01","fact_kind":"clinical_finding","record_owner_ref":"BP24","bp42_resource_ref":"person/health/fixture-01"}'::jsonb,
  'reported',0.700,0,v_source_event,NULL,'BP03-CLAIM:HEALTH-REF','test:bp03',
  'Protected external clinical finding reference only');
 PERFORM sw_people.record_person_attribute_claim(v_person,'health_event_ref',
  '{"event_ref":"BP23:EXHIBIT:INJURY-01","fact_kind":"observation","record_owner_ref":"BP23","bp42_resource_ref":"person/health/evidence-01"}'::jsonb,
  'reported',0.700,0,v_source_event,NULL,'BP03-CLAIM:HEALTH-EVIDENCE-REF','test:bp03',
  'BP23 exhibit continuity reference only');
 PERFORM sw_people.record_person_attribute_claim(v_person,'care_access_ref',
  '{"event_ref":"BP04:SERVICE:CARE-01","service_ref":"BP04:HEALTH-SERVICE:01","record_owner_ref":"BP04","bp42_resource_ref":"person/care/fixture-01"}'::jsonb,
  'reported',0.700,0,v_source_event,NULL,'BP03-CLAIM:CARE-REF','test:bp03',
  'Protected external care-access reference only');
 IF (SELECT count(*) FROM sw_people.person_attribute_claim
  WHERE person_id=v_person AND attribute_code IN ('education_ref','health_event_ref','care_access_ref'))<>4 THEN
  RAISE EXCEPTION 'person-linked education/health/care reference claims did not persist';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_attribute_claim
  WHERE person_id=v_person AND attribute_code='education_ref'
   AND attribute_value->>'attendance_status'='unknown'
   AND attribute_value->'award_date'='null'::jsonb
   AND attribute_value->>'bp37_schedule_ref'='BP37:SCHEDULE:01'
   AND attribute_value->>'bp33_staff_ref'='BP33:STAFF:01'
   AND attribute_value->>'bp32_credential_ref'='BP32:CREDENTIAL:01') THEN
  RAISE EXCEPTION 'unknown education attendance or award date was not preserved';
 END IF;
 BEGIN
  PERFORM sw_people.record_person_attribute_claim(v_person,'health_event_ref',
   '{"event_ref":"BP24:REPORT:BAD","fact_kind":"injury","record_owner_ref":"BP24","bp42_resource_ref":"person/health/bad","diagnosis":"invented clinical detail"}'::jsonb,
   'reported',0.500,0,v_source_event,NULL,'BP03-CLAIM:HEALTH-DETAIL-BLOCK','test:bp03',
   'Must reject duplicated clinical details');
  RAISE EXCEPTION 'BP03 accepted duplicated clinical details';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='BP03 accepted duplicated clinical details' THEN RAISE; END IF;
 END;
END $$;
ROLLBACK;

\set ON_ERROR_STOP on
BEGIN;
UPDATE sw_runtime.state SET state=1,player_present=false
WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0;
UPDATE sw_runtime.state SET state=2,player_present=true,bootstrap_open=false
WHERE singleton=1 AND state=1 AND bootstrap_open=true AND world_tick=0;
DO $$
DECLARE v_person integer; v_source integer; v_source_event bigint; v_social_event bigint; v_registration_event bigint; v_claim1 bigint; v_claim2 bigint; v_retry bigint;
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
 -- Employer and role changes are append-only BP33 references on the same canonical person.
 PERFORM sw_people.record_person_attribute_claim(v_person,'occupation_ref',
  '{"employer_ref":"BP33:EMPLOYER:01","role_ref":"BP33:ROLE:ANALYST","record_owner_ref":"BP33"}'::jsonb,
  'reported',0.800,0,v_source_event,NULL,'BP03-CLAIM:OCCUPATION-01','test:bp03',
  'Initial external employer and role reference');
 PERFORM sw_people.record_person_attribute_claim(v_person,'occupation_ref',
  '{"employer_ref":"BP33:EMPLOYER:02","role_ref":"BP33:ROLE:SUPERVISOR","record_owner_ref":"BP33"}'::jsonb,
  'reported',0.800,0,v_source_event,NULL,'BP03-CLAIM:OCCUPATION-02','test:bp03',
  'Changed external employer and role reference');
 IF (SELECT count(*) FROM sw_people.person_attribute_claim
  WHERE person_id=v_person AND attribute_code='occupation_ref')<>2
  OR (SELECT count(DISTINCT person_id) FROM sw_people.person_attribute_claim
   WHERE person_id=v_person AND attribute_code='occupation_ref')<>1 THEN
  RAISE EXCEPTION 'employer or role change created a second canonical person identity';
 END IF;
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
 -- Only a BP30-authorised civil registrar can create an authoritative registration reference.
 INSERT INTO sw_governance.authority_grant(
  authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
  scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
 ) VALUES(
  'BP30:CIVIL-REG-GRANT-01','BP30:ROOT-AUTHORITY','NPC:REGISTRAR-01','CIVIL_REGISTRAR',
  'civil_registration','person',v_person,0,'BP30:ROOT-DECISION','BP30:CIVIL-REG:GRANT'
 );
 INSERT INTO sw_governance.governance_decision(
  decision_id,decision_class,decision_status,proposer_ref,approver_ref,authority_grant_id,
  scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
 ) VALUES(
  'BP30:CIVIL-REG-DECISION-01','civil_registration','approved','NPC:REGISTRY-CLERK',
  'NPC:REGISTRAR-01','BP30:CIVIL-REG-GRANT-01','person',v_person::text,0,
  'Authorise one fictional civil registration reference','BP30:CIVIL-REG:DECISION',
  'bp30-civil-reg-accept-01'
 );
 v_registration_event:=sw_governance.record_civil_registration(
  'BP30:CIVIL:PERSON-01',v_person,'birth','BP30:CIVIL-REG-DECISION-01',
  'NPC:REGISTRAR-01',0,'BP30:CIVIL:SOURCE-01','bp30-civil-reg-idem-01');
 PERFORM sw_people.record_person_attribute_claim(v_person,'civil_registration_ref',
  jsonb_build_object('registration_ref','BP30:CIVIL:PERSON-01','registration_kind','birth',
   'registrar_authority_ref','BP30:CIVIL-REG-GRANT-01','registry_owner_ref','BP30',
   'effective_tick',0,'recorded_tick',0),
  'confirmed',1.000,0,v_registration_event,NULL,'BP03-CLAIM:CIVIL-REG-01',
  'BP30:CIVIL-REGISTRY','BP30 authorised civil registration reference');
 IF NOT EXISTS(SELECT 1 FROM sw_people.person_attribute_claim
  WHERE person_id=v_person AND attribute_code='civil_registration_ref'
   AND source_event_id=v_registration_event AND claim_status='confirmed') THEN
  RAISE EXCEPTION 'BP03 did not retain the BP30 authoritative civil registration link';
 END IF;
 -- A reported/social event cannot be promoted into a civil registration by a generic claim.
 INSERT INTO sw_core.event_type(event_code,description)
 VALUES('SOCIAL_EVENT_REPORTED','A reported social event; not civil registration authority')
 ON CONFLICT(event_code) DO NOTHING;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),0,'person',v_person,
  'BP03-CLAIM:SOCIAL-ONLY-SOURCE','{"reported":true}','BP03:TEST:SOCIAL-ONLY-SOURCE'
 FROM sw_core.event_type WHERE event_code='SOCIAL_EVENT_REPORTED'
 RETURNING event_id INTO v_social_event;
 BEGIN
  PERFORM sw_people.record_person_attribute_claim(v_person,'civil_registration_ref',
   jsonb_build_object('registration_ref','SOCIAL:REPORTED:ONLY','registration_kind','birth',
    'registrar_authority_ref','NPC:REPORTER','registry_owner_ref','BP30',
    'effective_tick',0,'recorded_tick',0),
   'confirmed',1.000,0,v_social_event,NULL,'BP03-CLAIM:CIVIL-SOCIAL-BYPASS',
   'NPC:REPORTER','Must not create civil registration from a reported social event');
  RAISE EXCEPTION 'reported social event created an authoritative civil registration claim';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='reported social event created an authoritative civil registration claim' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM sw_governance.record_civil_registration(
   'BP30:CIVIL:UNAUTHORISED',v_person,'birth','BP30:NO-APPROVED-DECISION',
   'NPC:REPORTER',0,'BP30:CIVIL:UNAUTHORISED-SOURCE','bp30-civil-reg-unauth-01');
  RAISE EXCEPTION 'unapproved reporter created a civil registration record';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='unapproved reporter created a civil registration record' THEN RAISE; END IF;
 END;
 IF (SELECT count(*) FROM sw_governance.civil_registration_record WHERE person_id=v_person)<>1 THEN
  RAISE EXCEPTION 'unauthorised civil registration attempts created extra records';
 END IF;
END $$;
ROLLBACK;

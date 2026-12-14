\set ON_ERROR_STOP on
BEGIN;

DO $bp08_civilian_classification_runtime$
DECLARE
  v_person_one uuid;
  v_person_two uuid;
  v_sworn_person uuid;
  v_call_handler_post text;
  v_safeguard_post text;
  v_investigator_post text;
  v_dispatcher_post text;
  v_appointment uuid;
  v_memberships integer;
  v_appointments integer;
  v_source_event bigint;
BEGIN
  SELECT personnel_id INTO STRICT v_person_one
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500'
    AND personnel_category='civilian_employee'
  ORDER BY person_id
  LIMIT 1;

  SELECT personnel_id INTO STRICT v_person_two
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500'
    AND personnel_category='civilian_employee'
    AND personnel_id<>v_person_one
  ORDER BY person_id
  LIMIT 1;

  SELECT post_id INTO STRICT v_call_handler_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-CALLHANDLER'
    AND component_id='SWPS-UNIT-CALLTAKE'
  ORDER BY slot_no LIMIT 1;

  SELECT post_id INTO STRICT v_dispatcher_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-DISPATCHER'
    AND component_id='SWPS-UNIT-DISPATCH'
  ORDER BY slot_no LIMIT 1;

  SELECT personnel_id INTO STRICT v_sworn_person
  FROM sw_police.opening_personnel_cohort_member
  WHERE cohort_code='OPENING-POLICE-500'
    AND personnel_category='sworn_officer'
  ORDER BY person_id
  LIMIT 1;

  SELECT post_id INTO STRICT v_safeguard_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-SAFEGUARD'
    AND component_id='SWPS-UNIT-SAFE'
  ORDER BY slot_no LIMIT 1;

  SELECT post_id INTO STRICT v_investigator_post
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-INVESTIGATOR'
  ORDER BY slot_no LIMIT 1;

  PERFORM sw_police.record_npc_civilian_classification(
    v_person_one,'CALL_HANDLER',0,
    'test:bp08-civilian-classification',
    'BP06:DISPOSABLE-OPENING-CLASSIFICATION-TEST',
    'Disposable positive-path classification guard acceptance',
    'BP08:TEST:CIVCLASS:'||v_person_one::text,
    'BP08:TEST:CIVCLASS:'||v_person_one::text
  );

  PERFORM sw_police.record_npc_civilian_classification(
    v_person_two,'CALL_HANDLER',0,
    'test:bp08-civilian-classification',
    'BP06:DISPOSABLE-OPENING-CLASSIFICATION-TEST',
    'Disposable negative-path classification guard acceptance',
    'BP08:TEST:CIVCLASS:'||v_person_two::text,
    'BP08:TEST:CIVCLASS:'||v_person_two::text
  );

  SELECT source_event_id INTO STRICT v_source_event
  FROM sw_police.personnel_civilian_classification
  WHERE personnel_id=v_person_one;
  IF NOT EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE event_id=v_source_event) THEN
    RAISE EXCEPTION 'civilian classification source event is not retained';
  END IF;

  v_appointment:=sw_police.appoint_npc_to_authorised_post(
    v_person_one,v_call_handler_post,'substantive',0,
    'test:bp08-civilian-classification',
    'BP06:DISPOSABLE-OPENING-CLASSIFICATION-TEST',
    'Disposable positive-path matching civilian post appointment',
    'BP08:TEST:CIVPOST:'||v_person_one::text,
    'BP08:TEST:CIVPOST:'||v_person_one::text
  );

  SELECT count(*) INTO v_memberships
  FROM sw_police.unit_membership
  WHERE personnel_id=v_person_one
    AND unit_id='SWPS-UNIT-CALLTAKE'
    AND membership_type='primary'
    AND effective_from_tick=0;
  IF v_memberships<>1 THEN
    RAISE EXCEPTION 'matching civilian classification did not create exactly one effective BP08 primary membership';
  END IF;

  SELECT count(*) INTO v_appointments
  FROM sw_police.career_post_appointment
  WHERE position_appointment_id=v_appointment
    AND personnel_id=v_person_one
    AND post_id=v_call_handler_post;
  IF v_appointments<>1 THEN
    RAISE EXCEPTION 'matching civilian classification did not create the expected call-handler appointment';
  END IF;

  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_person_two,v_dispatcher_post,'substantive',0,
      'test:bp08-civilian-classification',
      'BP06:DISPOSABLE-OPENING-CLASSIFICATION-TEST',
      'Expected rejection: call-handler classification is not dispatcher classification',
      'BP08:TEST:CIVPOST-MISMATCH:'||v_person_two::text,
      'BP08:TEST:CIVPOST-MISMATCH:'||v_person_two::text
    );
    RAISE EXCEPTION 'mismatched civilian classification was incorrectly accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%lacks the matching effective classification%' THEN
      RAISE;
    END IF;
  END;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE personnel_id=v_person_two AND post_id=v_dispatcher_post
  ) THEN
    RAISE EXCEPTION 'mismatched civilian appointment left a persistent post record';
  END IF;
  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_sworn_person,v_safeguard_post,'substantive',0,
      'test:bp08-qualification-policy',
      'BP06:DISPOSABLE-OPENING-QUALIFICATION-TEST',
      'Expected rejection: no explicit qualification policy exists for safeguarding post',
      'BP08:TEST:QUALPOLICY-NOTCONFIGURED:'||v_sworn_person::text,
      'BP08:TEST:QUALPOLICY-NOTCONFIGURED:'||v_sworn_person::text
    );
    RAISE EXCEPTION 'safeguarding appointment was accepted without an explicit qualification policy';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%qualification policy is not configured for position%' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    PERFORM sw_police.appoint_npc_to_authorised_post(
      v_sworn_person,v_investigator_post,'substantive',0,
      'test:bp08-qualification-policy',
      'BP06:DISPOSABLE-OPENING-QUALIFICATION-TEST',
      'Expected rejection: no verified investigative-practice qualification exists',
      'BP08:TEST:QUALPOLICY-INVESTIGATOR-GAP:'||v_sworn_person::text,
      'BP08:TEST:QUALPOLICY-INVESTIGATOR-GAP:'||v_sworn_person::text
    );
    RAISE EXCEPTION 'investigator appointment was accepted without verified qualification';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%personnel lacks a current verified qualification SWPS-QUAL-INVESTIGATIVE-PRACTICE%' THEN
      RAISE;
    END IF;
  END;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment
    WHERE personnel_id=v_sworn_person
  ) OR EXISTS(
    SELECT 1 FROM sw_police.unit_membership
    WHERE personnel_id=v_sworn_person
  ) THEN
    RAISE EXCEPTION 'rejected sworn qualification attempts left a persistent appointment or membership';
  END IF;
END
$bp08_civilian_classification_runtime$;

ROLLBACK;

SELECT 'BP08 civilian classification positive/mismatch runtime acceptance passed' AS result;

\set ON_ERROR_STOP on
BEGIN;

DO $bp32_runtime$
DECLARE v_state smallint; v_present boolean; v_bootstrap boolean;
BEGIN
  SELECT state,player_present,bootstrap_open
    INTO v_state,v_present,v_bootstrap
    FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_state IN (0,4,5) THEN
    UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;
    v_state:=1;
  END IF;
  IF v_bootstrap THEN
    UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1;
  END IF;
  IF v_state IN (1,3) THEN
    UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  ELSIF v_state=2 AND v_present THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'BP32 age acceptance requires ready, paused or running disposable runtime';
  END IF;
END
$bp32_runtime$;

DO $bp32$
DECLARE
  v_tick bigint;
  v_event_type smallint;
  v_date jsonb;
  v_before_transition jsonb;
  v_after_transition jsonb;
  v_person_35 integer;
  v_person_36 integer;
  v_person_unknown integer;
  v_person_invalid integer;
  v_source_event bigint;
  v_status text;
  v_birth35 jsonb;
  v_birth36 jsonb;
  v_birth_invalid jsonb;
  v_rejected boolean;
BEGIN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;

  v_date:=sw_runtime.world_date_at_tick(v_tick);
  IF (v_date->>'calendar_id')<>'saltwater-gregorian'
     OR (v_date->>'calendar_version')<>'1'
     OR (v_date->>'year')<>'2026'
     OR (v_date->>'month')<>'1'
     OR (v_date->>'day')<>'1' THEN
    RAISE EXCEPTION 'BP37 tick-to-date reader returned incorrect Gregorian epoch date: %',v_date;
  END IF;

  -- Gregorian leap-day and century rules: 2028 is leap; 2100 is not.
  v_before_transition:=sw_runtime.world_date_at_tick(v_tick+789*1440);
  IF (v_before_transition->>'year')<>'2028'
     OR (v_before_transition->>'month')<>'2'
     OR (v_before_transition->>'day')<>'29' THEN
    RAISE EXCEPTION 'BP37 Gregorian 2028 leap day was not resolved correctly: %',v_before_transition;
  END IF;
  v_after_transition:=sw_runtime.world_date_at_tick(v_tick+27087*1440);
  IF (v_after_transition->>'year')<>'2100'
     OR (v_after_transition->>'month')<>'3'
     OR (v_after_transition->>'day')<>'1' THEN
    RAISE EXCEPTION 'BP37 Gregorian century rule incorrectly treated 2100 as a leap year: %',v_after_transition;
  END IF;

  v_birth35:=jsonb_build_object(
    'calendar_id',v_date->>'calendar_id',
    'calendar_version',(v_date->>'calendar_version')::integer,
    'year',(v_date->>'year')::integer-35,
    'month',(v_date->>'month')::integer,
    'day',(v_date->>'day')::integer
  );
  v_birth36:=jsonb_build_object(
    'calendar_id',v_date->>'calendar_id',
    'calendar_version',(v_date->>'calendar_version')::integer,
    'year',(v_date->>'year')::integer-36,
    'month',(v_date->>'month')::integer,
    'day',(v_date->>'day')::integer
  );
  v_birth_invalid:=jsonb_build_object(
    'calendar_id',v_date->>'calendar_id',
    'calendar_version',(v_date->>'calendar_version')::integer,
    'year',(v_date->>'year')::integer-10,
    'month',(v_date->>'month')::integer,
    'day',99
  );

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSON_CREATED';

  v_person_35:=nextval(pg_get_serial_sequence('sw_people.person','person_id'));
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_35,'BP32:PERSON:AGE35',
    '{"fixture":true}','BP32:PERSON:AGE35') RETURNING event_id INTO v_source_event;
  INSERT INTO sw_people.person(person_id,given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES(v_person_35,'NPC','Academy Age Thirty Five',v_tick,'BP32:PERSON:AGE35',v_source_event);
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_35,1,1,v_tick,v_source_event,true,false,false);

  v_person_36:=nextval(pg_get_serial_sequence('sw_people.person','person_id'));
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_36,'BP32:PERSON:AGE36',
    '{"fixture":true}','BP32:PERSON:AGE36') RETURNING event_id INTO v_source_event;
  INSERT INTO sw_people.person(person_id,given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES(v_person_36,'NPC','Academy Age Thirty Six',v_tick,'BP32:PERSON:AGE36',v_source_event);
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_36,1,1,v_tick,v_source_event,true,false,false);

  v_person_unknown:=nextval(pg_get_serial_sequence('sw_people.person','person_id'));
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_unknown,'BP32:PERSON:UNKNOWN',
    '{"fixture":true}','BP32:PERSON:UNKNOWN') RETURNING event_id INTO v_source_event;
  INSERT INTO sw_people.person(person_id,given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES(v_person_unknown,'NPC','Academy Unknown Birth',v_tick,'BP32:PERSON:UNKNOWN',v_source_event);
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_unknown,1,1,v_tick,v_source_event,true,false,false);

  v_person_invalid:=nextval(pg_get_serial_sequence('sw_people.person','person_id'));
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  ) VALUES(v_event_type,clock_timestamp(),v_tick,'person',v_person_invalid,'BP32:PERSON:INVALID',
    '{"fixture":true}','BP32:PERSON:INVALID') RETURNING event_id INTO v_source_event;
  INSERT INTO sw_people.person(person_id,given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES(v_person_invalid,'NPC','Academy Invalid Birth',v_tick,'BP32:PERSON:INVALID',v_source_event);
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_invalid,1,1,v_tick,v_source_event,true,false,false);

  SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_person_35;
  PERFORM sw_people.record_person_attribute_claim(
    v_person_35,'birth_date',v_birth35,'confirmed',1.0,v_tick,v_source_event,NULL,
    'BP32:BIRTH:AGE35','npc:bp32-fixture','Confirmed exact canonical birth date for age-35 boundary.'
  );
  SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_person_36;
  PERFORM sw_people.record_person_attribute_claim(
    v_person_36,'birth_date',v_birth36,'confirmed',1.0,v_tick,v_source_event,NULL,
    'BP32:BIRTH:AGE36','npc:bp32-fixture','Confirmed exact canonical birth date for age-36 boundary.'
  );
  SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_person_unknown;
  PERFORM sw_people.record_person_attribute_claim(
    v_person_unknown,'birth_date',v_birth35,'estimated',0.7,v_tick,v_source_event,NULL,
    'BP32:BIRTH:UNKNOWN','npc:bp32-fixture','Estimated birth date must not be treated as exact age evidence.'
  );
  SELECT last_event_id INTO STRICT v_source_event FROM sw_people.person WHERE person_id=v_person_invalid;
  PERFORM sw_people.record_person_attribute_claim(
    v_person_invalid,'birth_date',v_birth_invalid,'confirmed',1.0,v_tick,v_source_event,NULL,
    'BP32:BIRTH:INVALID','npc:bp32-fixture','Malformed confirmed date must fail closed.'
  );

  v_status:=sw_training.record_academy_admission_decision(
    'BP32-ACADEMY-AGE35',v_person_35,v_tick,'BP32:ADMISSION:AGE35',
    'npc:academy-admissions','NPC candidate assessed at the maximum permitted academy-entry age.',
    'BP32:ADMISSION:IDEMPOTENCY:AGE35'
  );
  IF v_status<>'admitted' THEN RAISE EXCEPTION 'age 35 must be admitted, got %',v_status; END IF;

  IF sw_training.record_academy_admission_decision(
    'BP32-ACADEMY-AGE35',v_person_35,v_tick,'BP32:ADMISSION:AGE35',
    'npc:academy-admissions','NPC candidate assessed at the maximum permitted academy-entry age.',
    'BP32:ADMISSION:IDEMPOTENCY:AGE35'
  )<>'admitted' THEN
    RAISE EXCEPTION 'BP32 exact admission assessment replay failed';
  END IF;

  v_status:=sw_training.record_academy_admission_decision(
    'BP32-ACADEMY-AGE36',v_person_36,v_tick,'BP32:ADMISSION:AGE36',
    'npc:academy-admissions','NPC candidate is one year above the maximum permitted academy-entry age.',
    'BP32:ADMISSION:IDEMPOTENCY:AGE36'
  );
  IF v_status<>'rejected_age_limit' THEN RAISE EXCEPTION 'age 36 must be rejected, got %',v_status; END IF;

  v_status:=sw_training.record_academy_admission_decision(
    'BP32-ACADEMY-UNKNOWN',v_person_unknown,v_tick,'BP32:ADMISSION:UNKNOWN',
    'npc:academy-admissions','NPC candidate has only estimated birth-date evidence.',
    'BP32:ADMISSION:IDEMPOTENCY:UNKNOWN'
  );
  IF v_status<>'deferred_birth_date_unverified' THEN
    RAISE EXCEPTION 'unverified birth date must defer admission, got %',v_status;
  END IF;

  v_status:=sw_training.record_academy_admission_decision(
    'BP32-ACADEMY-INVALID',v_person_invalid,v_tick,'BP32:ADMISSION:INVALID',
    'npc:academy-admissions','NPC candidate has malformed confirmed birth-date evidence.',
    'BP32:ADMISSION:IDEMPOTENCY:INVALID'
  );
  IF v_status<>'deferred_birth_date_invalid' THEN
    RAISE EXCEPTION 'invalid birth date must defer admission, got %',v_status;
  END IF;

  IF (SELECT age_years FROM sw_training.academy_admission_assessment
      WHERE assessment_ref='BP32-ACADEMY-AGE35')<>35
     OR (SELECT decision_status FROM sw_training.academy_admission_assessment
      WHERE assessment_ref='BP32-ACADEMY-AGE36')<>'rejected_age_limit'
     OR (SELECT age_years FROM sw_training.academy_admission_assessment
      WHERE assessment_ref='BP32-ACADEMY-AGE36')<>36
     OR (SELECT age_years FROM sw_training.academy_admission_assessment
      WHERE assessment_ref='BP32-ACADEMY-UNKNOWN') IS NOT NULL
     OR (SELECT age_years FROM sw_training.academy_admission_assessment
      WHERE assessment_ref='BP32-ACADEMY-INVALID') IS NOT NULL THEN
    RAISE EXCEPTION 'BP32 academy admission age evidence was not persisted correctly';
  END IF;

  IF sw_training.require_admitted_academy_candidate('BP32-ACADEMY-AGE35',v_person_35,v_tick)<>v_person_35 THEN
    RAISE EXCEPTION 'BP32 admission gate did not permit the eligible age-35 candidate';
  END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_training.require_admitted_academy_candidate('BP32-ACADEMY-AGE36',v_person_36,v_tick);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP32 admission gate allowed an age-36 candidate'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_training.require_admitted_academy_candidate('BP32-ACADEMY-UNKNOWN',v_person_unknown,v_tick);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP32 admission gate allowed a candidate with unverified age'; END IF;

  -- An old age-35 assessment cannot be reused at a later admission tick.
  UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
  v_rejected:=false;
  BEGIN
    PERFORM sw_training.require_admitted_academy_candidate(
      'BP32-ACADEMY-AGE35',v_person_35,v_tick
    );
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP32 admission gate reused a stale age assessment at a later tick'; END IF;

  v_rejected:=false;
  BEGIN
    PERFORM sw_runtime.world_date_at_tick(-1);
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP37 world-date reader accepted a negative tick'; END IF;

  v_rejected:=false;
  BEGIN
    UPDATE sw_training.academy_admission_assessment
    SET decision_status='admitted'
    WHERE assessment_ref='BP32-ACADEMY-AGE36';
  EXCEPTION WHEN OTHERS THEN v_rejected:=true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'BP32 academy admission history was mutable'; END IF;

  IF NOT has_function_privilege('sw_game_command',
       'sw_training.record_academy_admission_decision(text,integer,bigint,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_training.require_admitted_academy_candidate(text,integer,bigint)','EXECUTE')
     OR has_table_privilege('sw_game_command','sw_training.academy_admission_assessment','INSERT')
     OR NOT has_table_privilege('sw_game_readonly','sw_training.academy_admission_assessment_read','SELECT') THEN
    RAISE EXCEPTION 'BP32 academy admission age-gate privilege boundary is incorrect';
  END IF;
END
$bp32$;

ROLLBACK;
SELECT 'BP32 academy admission age 35/36, canonical birth claim, historical calendar and fail-closed acceptance passed' AS result;

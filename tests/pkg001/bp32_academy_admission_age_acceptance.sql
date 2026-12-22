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
  v_config jsonb;
  v_month_cycle jsonb;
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
  SELECT jsonb_agg(months ORDER BY y)
    INTO v_month_cycle
  FROM generate_series(2026,2425) AS years(y)
  CROSS JOIN LATERAL (
    SELECT jsonb_agg(
      CASE
        WHEN m=2 THEN CASE WHEN (y%4=0 AND (y%100<>0 OR y%400=0)) THEN 29 ELSE 28 END
        WHEN m IN (4,6,9,11) THEN 30
        ELSE 31
      END ORDER BY m
    ) AS months
    FROM generate_series(1,12) AS months(m)
  ) month_shapes;
  v_config:=jsonb_build_object(
    'format','saltwater.temporal-configuration',
    'format_version',1,
    'configuration_id','bp32-gregorian-age-fixture',
    'configuration_version',1,
    'epoch_tick',0,
    'ticks_per_day',1440,
    'calendar',jsonb_build_object(
      'calendar_id','saltwater-gregorian','version',1,'epoch_year',2026,
      'month_cycle',v_month_cycle,
      'weekday_names',jsonb_build_array('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'),
      'weekday_epoch_index',3
    ),
    'timezone',jsonb_build_object(
      'timezone_id','UTC','version',1,'initial_offset_ticks',0,'transitions','[]'::jsonb
    )
  );
  PERFORM sw_runtime.register_temporal_configuration(
    'bp32-gregorian-age-fixture',1,v_config,'npc:bp32-fixture',
    'game:calendar-approval-2026-12-04','fixture:bp32-gregorian-age-calendar'
  );
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
    WHERE singleton=1 AND state=2 AND player_present;
  PERFORM sw_runtime.activate_temporal_configuration(
    'bp32-gregorian-age-fixture',1,v_tick,'bp32-gregorian-age-fixture-activation',
    'npc:bp32-fixture','game:calendar-approval-2026-12-04'
  );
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

  v_person_35:=sw_people.create_person('NPC','Academy Age Thirty Five',
    'BP32:PERSON:AGE35','npc:bp32-fixture','Disposable academy age boundary fixture',NULL::text);
  PERFORM sw_people.set_population_qualifications(v_person_35,true,false,false,
    'BP32:POPULATION:AGE35','npc:bp32-fixture','Include academy candidate in canonical population');

  v_person_36:=sw_people.create_person('NPC','Academy Age Thirty Six',
    'BP32:PERSON:AGE36','npc:bp32-fixture','Disposable academy age boundary fixture',NULL::text);
  PERFORM sw_people.set_population_qualifications(v_person_36,true,false,false,
    'BP32:POPULATION:AGE36','npc:bp32-fixture','Include academy candidate in canonical population');

  v_person_unknown:=sw_people.create_person('NPC','Academy Unknown Birth',
    'BP32:PERSON:UNKNOWN','npc:bp32-fixture','Disposable unresolved birth-date fixture',NULL::text);
  PERFORM sw_people.set_population_qualifications(v_person_unknown,true,false,false,
    'BP32:POPULATION:UNKNOWN','npc:bp32-fixture','Include academy candidate in canonical population');

  v_person_invalid:=sw_people.create_person('NPC','Academy Invalid Birth',
    'BP32:PERSON:INVALID','npc:bp32-fixture','Disposable malformed birth-date fixture',NULL::text);
  PERFORM sw_people.set_population_qualifications(v_person_invalid,true,false,false,
    'BP32:POPULATION:INVALID','npc:bp32-fixture','Include academy candidate in canonical population');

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

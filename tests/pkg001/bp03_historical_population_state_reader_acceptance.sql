\set ON_ERROR_STOP on
BEGIN;
DO $test$
DECLARE
  v_person_id integer; v_person_event bigint; v_deceased_event bigint;
  v_event_type smallint; v_state record; v_count integer; v_tick integer;
BEGIN
  UPDATE sw_runtime.state SET state=1 WHERE singleton=1 AND state=0;
  UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND bootstrap_open;
  UPDATE sw_runtime.state SET player_present=true WHERE singleton=1 AND NOT player_present;
  UPDATE sw_runtime.state SET state=2 WHERE singleton=1 AND state=1;

  IF to_regprocedure('sw_people.population_state_at_tick(integer,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP03 historical population-state reader is missing';
  END IF;
  IF NOT has_function_privilege('sw_game_command','sw_people.population_state_at_tick(integer,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_people.population_state_at_tick(integer,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'historical population-state reader has incorrect role grants';
  END IF;
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type WHERE event_code='PERSON_CREATED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
  VALUES(v_event_type,clock_timestamp(),0,'person','BP03:HISTORICAL-LIFE-SCOPE:PERSON',
    jsonb_build_object('fixture',true),'BP03:HISTORICAL-LIFE-SCOPE:PERSON')
  RETURNING event_id INTO v_person_event;
  INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id)
  VALUES('Historical','Eligibility Fixture',0,'BP03:HISTORICAL-LIFE-SCOPE:PERSON',v_person_event)
  RETURNING person_id INTO v_person_id;
  INSERT INTO sw_people.population_state(
    person_id,life_status,scope_status,effective_tick,last_event_id,
    usual_resident,physically_present,active_police_service
  ) VALUES(v_person_id,1,1,0,v_person_event,false,false,true);

  FOR v_tick IN 1..5 LOOP
    UPDATE sw_runtime.state SET world_tick=v_tick WHERE singleton=1;
  END LOOP;
  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED';
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key)
  VALUES(v_event_type,clock_timestamp(),5,'person',v_person_id,'BP03:HISTORICAL-LIFE-SCOPE:DECEASED',
    jsonb_build_object('life_status',2,'scope_status',2),'BP03:HISTORICAL-LIFE-SCOPE:DECEASED')
  RETURNING event_id INTO v_deceased_event;
  UPDATE sw_people.population_state
  SET life_status=2,scope_status=2,effective_tick=5,last_event_id=v_deceased_event,
      usual_resident=false,physically_present=false,active_police_service=false
  WHERE person_id=v_person_id;

  SELECT * INTO STRICT v_state FROM sw_people.population_state_at_tick(v_person_id,4);
  IF v_state.life_status<>1 OR v_state.scope_status<>1 OR v_state.effective_tick<>0 THEN
    RAISE EXCEPTION 'historical reader did not preserve the pre-death included state';
  END IF;
  SELECT * INTO STRICT v_state FROM sw_people.population_state_at_tick(v_person_id,5);
  IF v_state.life_status<>2 OR v_state.scope_status<>2 OR v_state.effective_tick<>5 THEN
    RAISE EXCEPTION 'historical reader did not resolve the exact deceased/excluded transition';
  END IF;
  SELECT * INTO STRICT v_state FROM sw_people.population_state_at_tick(v_person_id,6);
  IF v_state.life_status<>2 OR v_state.scope_status<>2 OR v_state.effective_tick<>5 THEN
    RAISE EXCEPTION 'historical reader did not carry the latest known state forward';
  END IF;
  SELECT count(*) INTO v_count FROM sw_people.population_state_at_tick(2147483000,6);
  IF v_count<>0 THEN RAISE EXCEPTION 'historical reader fabricated state for a person with no history'; END IF;
  BEGIN
    PERFORM * FROM sw_people.population_state_at_tick(v_person_id,-1);
    RAISE EXCEPTION 'negative historical tick unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%non-negative world tick%' THEN RAISE; END IF;
  END;
END
$test$;
ROLLBACK;

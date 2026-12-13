-- BP33 civilian employment writer security and fail-closed acceptance.
-- Runs only in the disposable PostgreSQL workflow.
DO $bp33_writer_acceptance$
DECLARE
  v_oid oid;
  v_definer boolean;
  v_config text[];
  v_command_can_execute boolean;
  v_public_can_execute boolean;
  v_readonly_can_execute boolean;
  v_failed_closed boolean := false;
BEGIN
  v_oid := to_regprocedure('sw_hr.start_civilian_employment(text,integer,text,text,text,text,text,bigint,bigint,text,text,text,text,text,text,text,text[],text[],text,numeric)');
  IF v_oid IS NULL THEN RAISE EXCEPTION 'BP33 civilian employment writer is missing'; END IF;

  SELECT p.prosecdef,p.proconfig INTO v_definer,v_config
  FROM pg_proc p WHERE p.oid=v_oid;
  IF NOT v_definer OR NOT EXISTS (
    SELECT 1 FROM unnest(coalesce(v_config,'{}'::text[])) c
    WHERE c LIKE 'search_path=pg_catalog, sw_hr, sw_property, sw_people%'
  ) THEN
    RAISE EXCEPTION 'BP33 writer must be SECURITY DEFINER with a fixed search_path';
  END IF;

  SELECT has_function_privilege('sw_game_command',v_oid,'EXECUTE'),
         has_function_privilege(0::oid,v_oid,'EXECUTE'),
         has_function_privilege('sw_game_readonly',v_oid,'EXECUTE')
  INTO v_command_can_execute,v_public_can_execute,v_readonly_can_execute;
  IF NOT v_command_can_execute OR v_public_can_execute OR v_readonly_can_execute THEN
    RAISE EXCEPTION 'BP33 writer execution grants do not match least-privilege policy';
  END IF;

  BEGIN
    PERFORM * FROM sw_hr.start_civilian_employment(
      'SW-EMP-TEST-INVALID',999999999,'MISSING-BUSINESS',NULL,NULL,'Test role','active',
      1,1,'test-source','test-actor','generated_fictional_canon','test-invalid-person',
      'OCC-GOV-001','general','entry',ARRAY[]::text[],ARRAY[]::text[],
      'standard_day',40
    );
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%canonical BP03 person register%' THEN
      v_failed_closed := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_failed_closed THEN
    RAISE EXCEPTION 'BP33 writer did not reject a person absent from the BP03 canonical register';
  END IF;
END
$bp33_writer_acceptance$;

SELECT 'PASS: BP33 civilian employment writer is least-privilege, fixed-search-path, and fails closed for unknown BP03 people' AS result;


-- Positive path: use one canonical BP03 person and one BP04 business fixture.
-- Both fixtures exist only in this disposable database.
DO $bp33_writer_positive$
DECLARE
  v_person_id integer;
  v_employment_id text;
  v_status text;
  v_replayed boolean;
  v_event_count integer;
  v_row_count integer;
BEGIN
  -- Enter the migration-defined ready/bootstrap state so BP03 may create a fixture person.
  -- This is a disposable database only; no running world or tick advancement is simulated.
  UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1;

  v_person_id := sw_people.create_person(
    'BP33','Fixture','bp33:writer:person:positive','test:bp33','disposable writer acceptance fixture'
  );

  INSERT INTO sw_property.business(
    business_id,display_name,sector,status,source_dataset
  ) VALUES (
    'BP33-FIXTURE-BUSINESS','BP33 Disposable Fixture Employer','professional_services',
    'active','bp33-disposable-acceptance'
  );

  SELECT x.employment_id,x.employment_status,x.replayed
  INTO v_employment_id,v_status,v_replayed
  FROM sw_hr.start_civilian_employment(
    'BP33-FIXTURE-EMPLOYMENT',v_person_id,'BP33-FIXTURE-BUSINESS',NULL,NULL,
    'Administrative Officer','active',10,10,'bp33-fixture-source','test:bp33',
    'generated_fictional_canon','bp33-fixture-employment-start',
    'OCC-GOV-001','general','entry',ARRAY['communication','numeracy'],
    ARRAY[]::text[],'standard_day',40
  ) x;

  IF v_employment_id<>'BP33-FIXTURE-EMPLOYMENT' OR v_status<>'active' OR v_replayed THEN
    RAISE EXCEPTION 'BP33 first employment creation did not return the expected new record';
  END IF;

  SELECT x.employment_id,x.employment_status,x.replayed
  INTO v_employment_id,v_status,v_replayed
  FROM sw_hr.start_civilian_employment(
    'BP33-FIXTURE-EMPLOYMENT',v_person_id,'BP33-FIXTURE-BUSINESS',NULL,NULL,
    'Administrative Officer','active',10,10,'bp33-fixture-source','test:bp33',
    'generated_fictional_canon','bp33-fixture-employment-start',
    'OCC-GOV-001','general','entry',ARRAY['communication','numeracy'],
    ARRAY[]::text[],'standard_day',40
  ) x;

  IF NOT v_replayed THEN RAISE EXCEPTION 'BP33 identical idempotent replay was not identified'; END IF;

  SELECT count(*) INTO v_row_count FROM sw_hr.employment
  WHERE employment_id='BP33-FIXTURE-EMPLOYMENT';
  SELECT count(*) INTO v_event_count FROM sw_hr.employment_event
  WHERE employment_id='BP33-FIXTURE-EMPLOYMENT' AND event_type='employment_started';

  IF v_row_count<>1 OR v_event_count<>1 THEN
    RAISE EXCEPTION 'BP33 idempotent replay duplicated employment or event history';
  END IF;
END
$bp33_writer_positive$;

SELECT 'PASS: BP33 writer creates one employment against existing BP03/BP04 fixtures and replays idempotently' AS result;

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
         has_function_privilege('public',v_oid,'EXECUTE'),
         has_function_privilege('sw_game_readonly',v_oid,'EXECUTE')
  INTO v_command_can_execute,v_public_can_execute,v_readonly_can_execute;
  IF NOT v_command_can_execute OR v_public_can_execute OR v_readonly_can_execute THEN
    RAISE EXCEPTION 'BP33 writer execution grants do not match least-privilege policy';
  END IF;

  BEGIN
    PERFORM * FROM sw_hr.start_civilian_employment(
      'SW-EMP-TEST-INVALID',-999999,'MISSING-BUSINESS',NULL,NULL,'Test role','active',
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

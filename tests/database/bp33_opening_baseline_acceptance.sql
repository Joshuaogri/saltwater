\set ON_ERROR_STOP on
DO $bp33_opening_contracts$
DECLARE employment_def text; work_rest_def text;
BEGIN
  IF to_regprocedure('sw_hr.materialise_opening_police_employment(uuid,text,text,text)') IS NULL
     OR to_regprocedure('sw_hr.materialise_opening_police_work_rest_policy(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'BP33 opening police employment/work-rest materialiser is missing';
  END IF;
  SELECT pg_get_functiondef('sw_hr.materialise_opening_police_employment(uuid,text,text,text)'::regprocedure) INTO employment_def;
  SELECT pg_get_functiondef('sw_hr.materialise_opening_police_work_rest_policy(uuid,text)'::regprocedure) INTO work_rest_def;
  IF position('sw_auth.is_player_person_bound' IN employment_def)=0
     OR position('SWPS-EMP-OPENING-' IN employment_def)=0
     OR position('v_count<>500' IN employment_def)=0
     OR position('sw_auth.is_player_person_bound' IN work_rest_def)=0
     OR position('SWPS-POLICE-OPENING-8H' IN work_rest_def)=0 THEN
    RAISE EXCEPTION 'BP33 opening materialisers lost required identity, cohort, or policy controls';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid='sw_hr.materialise_opening_police_employment(uuid,text,text,text)'::regprocedure)
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid='sw_hr.materialise_opening_police_work_rest_policy(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION 'BP33 opening materialisers must remain SECURITY DEFINER';
  END IF;
  IF NOT has_function_privilege('sw_game_command','sw_hr.materialise_opening_police_employment(uuid,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command','sw_hr.materialise_opening_police_work_rest_policy(uuid,text)','EXECUTE')
     OR has_function_privilege('sw_game_readonly','sw_hr.materialise_opening_police_employment(uuid,text,text,text)','EXECUTE')
     OR has_function_privilege('public','sw_hr.materialise_opening_police_work_rest_policy(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP33 opening materialiser ACL is too broad or unavailable';
  END IF;
  IF NOT has_function_privilege('sw_hr_owner','sw_auth.is_player_person_bound(integer)','EXECUTE')
     OR has_table_privilege('sw_hr_owner','sw_auth.principal','SELECT')
     OR has_table_privilege('sw_hr_owner','sw_auth.session','SELECT') THEN
    RAISE EXCEPTION 'BP33 must use BP42 boolean reader without direct identity/session access';
  END IF;
END
$bp33_opening_contracts$;
SELECT 'BP33 opening police materialiser contract acceptance passed' AS result;

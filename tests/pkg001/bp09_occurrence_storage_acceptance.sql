\set ON_ERROR_STOP on
BEGIN;
DO $bp09$
DECLARE
  v_count integer;
  v_world_tick bigint;
BEGIN
  IF to_regclass('sw_crime.occurrence') IS NULL
     OR to_regclass('sw_crime.occurrence_fact') IS NULL
     OR to_regclass('sw_crime.fact_knowledge') IS NULL
     OR to_regclass('sw_crime.hidden_truth') IS NULL
     OR to_regclass('sw_crime.player_occurrence') IS NULL
     OR to_regprocedure('sw_crime.player_facts(text,bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP09 persistent occurrence schema is incomplete';
  END IF;
  IF has_table_privilege('sw_game_readonly','sw_crime.hidden_truth','SELECT')
     OR has_table_privilege('sw_game_command','sw_crime.hidden_truth','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_crime.fact_knowledge','SELECT')
     OR has_table_privilege('sw_game_command','sw_crime.fact_knowledge','SELECT') THEN
    RAISE EXCEPTION 'BP09 concealed truth or NPC knowledge is directly readable';
  END IF;
  IF NOT has_table_privilege('sw_game_readonly','sw_crime.player_occurrence','SELECT')
     OR NOT has_function_privilege('sw_game_readonly','sw_crime.player_facts(text,bigint)','EXECUTE')
     OR has_function_privilege('sw_game_command','sw_crime.player_facts(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP09 player read permissions are not correctly scoped';
  END IF;
  IF has_table_privilege('sw_game_readonly','sw_crime.occurrence','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_crime.occurrence_fact','SELECT') THEN
    RAISE EXCEPTION 'BP09 player role can bypass the public projections';
  END IF;
  SELECT world_tick INTO v_world_tick FROM sw_runtime.state WHERE singleton=1;
  IF v_world_tick IS NULL THEN RAISE EXCEPTION 'simulation clock is unavailable'; END IF;
  BEGIN
    PERFORM * FROM sw_crime.player_facts('BP09-NONEXISTENT',v_world_tick+1);
    RAISE EXCEPTION 'BP09 future-tick fact read was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'fact read cannot exceed current simulation time' THEN RAISE; END IF;
  END;
END
$bp09$;
ROLLBACK;

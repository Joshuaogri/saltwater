-- Disposable-only representative storage fixture; leaves 1,000 synthetic people in CI DB.
-- The GitHub Actions PostgreSQL service is destroyed after the workflow.
DO $$
DECLARE
  i integer;
  ev bigint;
  pid integer;
  benchmark_tick bigint;
BEGIN
  -- Resume through the canonical allowed transition; direct reset to READY is invalid
  -- after the lifecycle acceptance suite has left the disposable runtime paused.
  UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1;
  SELECT world_tick INTO benchmark_tick FROM sw_runtime.state WHERE singleton=1;
  FOR i IN 1..1000 LOOP
    INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick)
      SELECT event_type_id,now(),benchmark_tick FROM sw_core.event_type WHERE event_code='PERSON_CREATED'
      RETURNING event_id INTO ev;
    INSERT INTO sw_people.person(given_name,family_name,created_tick,last_event_id)
      VALUES ('Synthetic','Fixture-'||substr(md5(i::text),1,12),benchmark_tick,ev) RETURNING person_id INTO pid;
    INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick)
      SELECT event_type_id,now(),benchmark_tick FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'
      RETURNING event_id INTO ev;
    INSERT INTO sw_people.population_state(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident)
      VALUES (pid,1,1,benchmark_tick,ev,true);
  END LOOP;
  -- Stop through PAUSED, then STOPPED, preserving the runtime transition guard.
  UPDATE sw_runtime.state SET state=3,player_present=false WHERE singleton=1;
  UPDATE sw_runtime.state SET state=0,player_present=false WHERE singleton=1;
END
$$;

SELECT 'people='||count(*) FROM sw_people.person;
SELECT 'population_count='||living_included FROM sw_people.population_counter WHERE singleton=1;
SELECT 'database_bytes='||pg_database_size(current_database());
SELECT schemaname,relname,
       pg_total_relation_size(format('%I.%I',schemaname,relname)) AS total_bytes
FROM pg_stat_user_tables
WHERE schemaname IN ('sw_people','sw_core')
ORDER BY total_bytes DESC;

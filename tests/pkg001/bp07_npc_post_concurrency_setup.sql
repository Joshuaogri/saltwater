\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_test;
CREATE TABLE sw_test.bp07_npc_post_concurrency_fixture (
  fixture_id text PRIMARY KEY,
  retry_personnel_id uuid NOT NULL,
  retry_post_id text NOT NULL,
  compete_personnel_a uuid NOT NULL,
  compete_personnel_b uuid NOT NULL,
  compete_post_id text NOT NULL
);

DO $setup$
DECLARE
  v_people uuid[];
  v_posts text[];
  v_personnel_id uuid;
BEGIN
  UPDATE sw_runtime.state
  SET state=1,world_tick=0,player_present=false,bootstrap_open=true
  WHERE singleton=1;

  SELECT array_agg(personnel_id ORDER BY service_number)
  INTO v_people
  FROM (
    SELECT DISTINCT p.personnel_id,p.service_number
    FROM sw_police.personnel p
    JOIN sw_police.personnel_service_engagement e
      ON e.personnel_id=p.personnel_id
    JOIN sw_people.population_state ps
      ON ps.person_id=p.person_id
    WHERE p.service_status='active'
      AND p.service_standing='established'
      AND p.personnel_category='civilian_employee'
      AND e.personnel_category='civilian_employee'
      AND e.is_primary AND e.service_state='active'
      AND e.effective_from_tick<=0
      AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=0)
      AND ps.life_status=1 AND ps.scope_status=1
      AND NOT EXISTS (
        SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=p.person_id
      )
    ORDER BY p.service_number
    LIMIT 3
  ) eligible;
  IF coalesce(cardinality(v_people),0)<>3 THEN
    RAISE EXCEPTION 'NPC concurrency fixture requires three active established civilian NPCs; found %',
      coalesce(cardinality(v_people),0);
  END IF;

  FOREACH v_personnel_id IN ARRAY v_people LOOP
    PERFORM sw_police.open_npc_career_episode(
      v_personnel_id,'BP07:NPC-POST-CONCURRENCY:CAREER:'||v_personnel_id::text
    );
  END LOOP;

  SELECT array_agg(post_id ORDER BY post_id)
  INTO v_posts
  FROM (
    SELECT ap.post_id
    FROM sw_police.authorised_post ap
    JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
    WHERE pd.position_type='civilian'
      AND ap.post_status='vacant'
      AND ap.authorised_tick<=0
      AND sw_police.authorised_post_occupancy_at_tick(ap.post_id,0,NULL)='vacant'
    ORDER BY ap.post_id
    LIMIT 2
  ) vacant;
  IF coalesce(cardinality(v_posts),0)<>2 THEN
    RAISE EXCEPTION 'NPC concurrency fixture requires two vacant civilian authorised posts; found %',
      coalesce(cardinality(v_posts),0);
  END IF;

  INSERT INTO sw_test.bp07_npc_post_concurrency_fixture(
    fixture_id,retry_personnel_id,retry_post_id,
    compete_personnel_a,compete_personnel_b,compete_post_id
  ) VALUES (
    'BP07-NPC-POST-CONCURRENCY',v_people[1],v_posts[1],
    v_people[2],v_people[3],v_posts[2]
  )
  ON CONFLICT (fixture_id) DO UPDATE SET
    retry_personnel_id=EXCLUDED.retry_personnel_id,
    retry_post_id=EXCLUDED.retry_post_id,
    compete_personnel_a=EXCLUDED.compete_personnel_a,
    compete_personnel_b=EXCLUDED.compete_personnel_b,
    compete_post_id=EXCLUDED.compete_post_id;
END
$setup$;

COMMIT;

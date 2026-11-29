-- BP08 must consume BP05 effective-dated post ownership, not the opening component_id.
DO $bp08$
DECLARE
  v_tick bigint;
  v_post_id text;
  v_old_owner text;
  v_new_owner text;
  v_expected bigint;
  v_actual bigint;
  v_establishment_definition text;
  v_readiness_definition text;
  v_membership_trigger_definition text;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1;

  SELECT post_id,from_component_id,to_component_id
    INTO v_post_id,v_old_owner,v_new_owner
  FROM sw_police.authorised_post_component_transfer
  WHERE to_component_id='SWPS-UNIT-PERF'
  ORDER BY effective_tick DESC,transfer_id DESC
  LIMIT 1;

  IF v_post_id IS NULL OR v_new_owner IS DISTINCT FROM 'SWPS-UNIT-PERF' THEN
    RAISE EXCEPTION 'BP05 reorganisation fixture did not transfer an authorised post into the performance unit';
  END IF;

  IF sw_police.authorised_post_component_owner_at(v_post_id,v_tick) IS DISTINCT FROM v_new_owner THEN
    RAISE EXCEPTION 'current BP05 post owner does not resolve to the transferred unit';
  END IF;

  SELECT count(*) INTO v_expected
  FROM sw_police.authorised_post p
  WHERE sw_police.authorised_post_component_owner_at(p.post_id,v_tick)='SWPS-UNIT-PERF';

  SELECT authorised_posts INTO v_actual
  FROM sw_police.unit_establishment
  WHERE unit_id='SWPS-UNIT-PERF';

  IF v_actual IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'BP08 unit establishment did not follow BP05 effective-dated post ownership';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_establishment e
    WHERE e.unit_id=v_old_owner
      AND e.authorised_posts <> (
        SELECT count(*) FROM sw_police.authorised_post p
        WHERE sw_police.authorised_post_component_owner_at(p.post_id,v_tick)=v_old_owner
      )
  ) THEN
    RAISE EXCEPTION 'the previous unit still counts a post transferred away from it';
  END IF;

  SELECT pg_get_viewdef('sw_police.unit_establishment'::regclass,true)
    INTO v_establishment_definition;
  SELECT pg_get_viewdef('sw_police.unit_readiness'::regclass,true)
    INTO v_readiness_definition;
  SELECT pg_get_functiondef('sw_police.create_unit_membership_from_post()'::regprocedure)
    INTO v_membership_trigger_definition;

  IF position('authorised_post_component_owner_at' IN v_establishment_definition)=0
     OR position('authorised_post_component_owner_at' IN v_readiness_definition)=0
     OR position('authorised_post_component_owner_at' IN v_membership_trigger_definition)=0 THEN
    RAISE EXCEPTION 'one or more BP08 readers/writers still bypass the BP05 temporal post-owner resolver';
  END IF;

  IF (SELECT count(*) FROM sw_police.unit_establishment)<>31
     OR (SELECT sum(authorised_posts) FROM sw_police.unit_establishment)<>480 THEN
    RAISE EXCEPTION 'temporal ownership resolution changed the 31-unit/480-post establishment totals';
  END IF;
END
$bp08$;

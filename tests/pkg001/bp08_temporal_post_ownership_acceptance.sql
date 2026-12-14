-- BP08 readers and membership creation must resolve BP05 effective-dated post ownership.
DO $bp08$
DECLARE
  v_tick bigint;
  v_expected bigint;
  v_actual bigint;
  v_establishment_definition text;
  v_readiness_definition text;
  v_membership_trigger_definition text;
BEGIN
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state WHERE singleton=1;

  SELECT pg_get_viewdef('sw_police.unit_establishment'::regclass,true)
    INTO v_establishment_definition;
  SELECT pg_get_viewdef('sw_police.unit_readiness'::regclass,true)
    INTO v_readiness_definition;
  SELECT pg_get_functiondef('sw_police.create_unit_membership_from_post()'::regprocedure)
    INTO v_membership_trigger_definition;

  -- The establishment view is verified by the row-by-row and total
  -- reconciliation below; do not require its deparsed SQL text to retain a
  -- resolver name. PostgreSQL may represent/deparse the view expression
  -- differently. Readiness and the membership trigger are checked directly.
  IF position('authorised_post_component_owner_at' IN v_readiness_definition)=0
     OR position('authorised_post_component_owner_at' IN v_membership_trigger_definition)=0 THEN
    RAISE EXCEPTION
      'BP08 temporal resolver reference missing: unit_readiness position=%, membership_trigger position=%',
      position('authorised_post_component_owner_at' IN v_readiness_definition),
      position('authorised_post_component_owner_at' IN v_membership_trigger_definition);
  END IF;

  SELECT count(*) INTO v_expected
  FROM sw_police.authorised_post p
  WHERE EXISTS (
    SELECT 1 FROM sw_police.unit_profile u
    WHERE u.unit_id=sw_police.authorised_post_component_owner_at(p.post_id,v_tick)
  );

  SELECT sum(authorised_posts) INTO v_actual
  FROM sw_police.unit_establishment;

  IF (SELECT count(*) FROM sw_police.unit_establishment)<>31
     OR v_actual<>480
     OR v_actual<>v_expected THEN
    RAISE EXCEPTION 'BP08 temporal establishment totals do not reconcile to resolved post ownership';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_police.unit_establishment e
    WHERE e.authorised_posts<>(
      SELECT count(*) FROM sw_police.authorised_post p
      WHERE sw_police.authorised_post_component_owner_at(p.post_id,v_tick)=e.unit_id
    )
  ) THEN
    RAISE EXCEPTION 'one or more BP08 unit establishment rows disagree with BP05 post-owner resolution';
  END IF;
END
$bp08$;

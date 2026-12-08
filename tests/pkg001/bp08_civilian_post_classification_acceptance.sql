\set ON_ERROR_STOP on
DO $bp08_civilian_classification$
DECLARE
  v_civilian_posts integer;
  v_sworn_mixed_posts integer;
  v_constable_rank_fit_posts integer;
  v_qualification_blocked_posts integer;
  v_rank_fit_with_explicit_not_required_policy integer;
  v_mapped_posts integer;
  v_definitions integer;
  v_policy_count integer;
  v_civilian_not_required_posts integer;
  v_investigator_required_posts integer;
  v_sworn_not_required_posts integer;
  v_unconfigured_rank_fit_posts integer;
  v_writer_definition text;
  v_qualification_guard_definition text;
BEGIN
  IF to_regclass('sw_police.civilian_classification_definition') IS NULL
     OR to_regclass('sw_police.position_civilian_classification_requirement') IS NULL
     OR to_regclass('sw_police.personnel_civilian_classification') IS NULL
     OR to_regclass('sw_police.position_qualification_policy') IS NULL
     OR to_regclass('sw_police.opening_personnel_allocation') IS NULL
     OR to_regprocedure('sw_police.record_npc_civilian_classification(uuid,text,bigint,text,text,text,text,text)') IS NULL
     OR to_regprocedure('sw_police.enforce_civilian_classification_for_post()') IS NULL THEN
    RAISE EXCEPTION 'BP08 civilian classification gate is incomplete';
  END IF;

  SELECT pg_get_functiondef(
    'sw_police.record_npc_civilian_classification(uuid,text,bigint,text,text,text,text,text)'::regprocedure
  ) INTO v_writer_definition;
  IF position('BP06:%' IN v_writer_definition)=0
     OR position('BP33:%' IN v_writer_definition)=0
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='sw_police'
         AND table_name='personnel_civilian_classification'
         AND column_name='source_event_id'
     ) THEN
    RAISE EXCEPTION 'civilian classification writer must enforce BP06/BP33 authority provenance and retain source event linkage';
  END IF;

  SELECT count(*) INTO v_definitions
  FROM sw_police.civilian_classification_definition;
  IF v_definitions<>6 THEN
    RAISE EXCEPTION 'expected six canonical civilian classification families, found %',v_definitions;
  END IF;
  SELECT count(*) INTO v_policy_count
  FROM sw_police.position_qualification_policy;
  IF v_policy_count<>12 THEN
    RAISE EXCEPTION 'expected six civilian, four sworn-entry not-required, one investigator required and one BP05 Chief policy, found %',v_policy_count;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy policy
    WHERE policy.position_id='SWPS-POS-CHIEF'
      AND policy.policy_status='not_required'
      AND policy.effective_from_tick=0
      AND policy.effective_to_tick IS NULL
      AND policy.authority_ref='BP05:CHIEF-SERVICE-YEAR-SELECTION'
      AND policy.source_ref='BP05:QUAL-POLICY:CHIEF:OPENING'
  ) OR EXISTS (
    SELECT 1 FROM sw_police.position_qualification_requirement requirement
    WHERE requirement.position_id='SWPS-POS-CHIEF'
      AND requirement.effective_from_tick<=0
      AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=0)
  ) THEN
    RAISE EXCEPTION 'Chief must use the explicit BP05 selection policy, not an unconfigured or fabricated BP32 requirement';
  END IF;

  SELECT count(*) INTO v_civilian_not_required_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  JOIN sw_police.position_qualification_policy policy
    ON policy.position_id=position.position_id
   AND policy.policy_status='not_required'
   AND policy.effective_from_tick<=0
   AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=0)
  WHERE position.position_type='civilian';
  IF v_civilian_not_required_posts<>82 THEN
    RAISE EXCEPTION 'all 82 civilian entry posts must have an explicit not-required BP32 policy plus classification gate; found %',v_civilian_not_required_posts;
  END IF;

  SELECT count(*) INTO v_investigator_required_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.position_qualification_policy policy
    ON policy.position_id=post.position_id
   AND policy.policy_status='required'
   AND policy.effective_from_tick<=0
   AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=0)
  WHERE post.position_id='SWPS-POS-INVESTIGATOR';
  IF v_investigator_required_posts<>48 THEN
    RAISE EXCEPTION 'all 48 investigator posts must retain an explicit required qualification policy; found %',v_investigator_required_posts;
  END IF;

  SELECT count(*) INTO v_sworn_not_required_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  JOIN sw_police.position_qualification_policy policy
    ON policy.position_id=position.position_id
   AND policy.policy_status='not_required'
   AND policy.effective_from_tick<=0
   AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=0)
  WHERE position.position_type='sworn'
    AND position.minimum_rank_order<=1 AND position.maximum_rank_order>=1;
  IF v_sworn_not_required_posts<>200 THEN
    RAISE EXCEPTION 'expected 200 sworn Constable-entry posts with explicit no-additional-qualification policy, found %',v_sworn_not_required_posts;
  END IF;

  SELECT count(*) INTO v_unconfigured_rank_fit_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type IN ('sworn','mixed')
    AND position.minimum_rank_order<=1 AND position.maximum_rank_order>=1
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.position_qualification_policy policy
      WHERE policy.position_id=position.position_id
        AND policy.effective_from_tick<=0
        AND (policy.effective_to_tick IS NULL OR policy.effective_to_tick>=0)
    );
  IF v_unconfigured_rank_fit_posts<>40 THEN
    RAISE EXCEPTION 'the 40 mixed Constable-rank-fit posts must remain fail-closed pending specialist policy; found %',v_unconfigured_rank_fit_posts;
  END IF;

  SELECT pg_get_functiondef('sw_police.enforce_personnel_qualification_for_post()'::regprocedure)
  INTO v_qualification_guard_definition;
  IF position('qualification policy is not configured for position' IN v_qualification_guard_definition)=0
     OR position('required qualification policy has no effective requirements' IN v_qualification_guard_definition)=0 THEN
    RAISE EXCEPTION 'BP07 appointment qualification guard does not fail closed on missing or empty policy';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='position_qualification_policy_immutable'
      AND tgrelid='sw_police.position_qualification_policy'::regclass
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'position qualification policy must be immutable';
  END IF;


  SELECT count(*) INTO v_civilian_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type='civilian';
  IF v_civilian_posts<>82 THEN
    RAISE EXCEPTION 'expected 82 civilian posts, found %',v_civilian_posts;
  END IF;

  SELECT count(*) INTO v_mapped_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_civilian_classification_requirement requirement
    ON requirement.position_id=post.position_id
   AND requirement.effective_from_tick<=0
   AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=0);
  IF v_mapped_posts<>82 THEN
    RAISE EXCEPTION 'all 82 civilian posts must have an effective classification mapping; found %',v_mapped_posts;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM (VALUES
      ('SWPS-POS-CALLHANDLER',20),
      ('SWPS-POS-DISPATCHER',20),
      ('SWPS-POS-ANALYST',25),
      ('SWPS-POS-RECRUIT',5),
      ('SWPS-POS-RESOURCE',7),
      ('SWPS-POS-RECORDS',5)
    ) expected(position_id,expected_count)
    LEFT JOIN (
      SELECT post.position_id,count(*)::integer AS actual_count
      FROM sw_police.authorised_post post
      JOIN sw_police.organisation_component component
        ON component.component_id=post.component_id AND component.component_type='unit'
      JOIN sw_police.position_civilian_classification_requirement requirement
        ON requirement.position_id=post.position_id
       AND requirement.effective_from_tick<=0
       AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=0)
      GROUP BY post.position_id
    ) actual USING(position_id)
    WHERE coalesce(actual.actual_count,0)<>expected.expected_count
  ) THEN
    RAISE EXCEPTION 'civilian position classification mapping does not reconcile to BP05 post counts';
  END IF;

  SELECT count(*) INTO v_sworn_mixed_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type IN ('sworn','mixed');
  RAISE NOTICE 'BP08 unit-scope sworn/mixed post count: %',v_sworn_mixed_posts;
  IF v_sworn_mixed_posts<>398 THEN
    RAISE EXCEPTION 'expected 398 sworn/mixed posts, found %',v_sworn_mixed_posts;
  END IF;

  SELECT count(*) INTO v_constable_rank_fit_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type IN ('sworn','mixed')
    AND position.minimum_rank_order<=1
    AND position.maximum_rank_order>=1;
  RAISE NOTICE 'BP08 unit-scope Constable-rank-fit post count: %',v_constable_rank_fit_posts;
  IF v_constable_rank_fit_posts<>288 THEN
    RAISE EXCEPTION 'expected 288 sworn/mixed posts whose rank range includes Constable, found %',v_constable_rank_fit_posts;
  END IF;

  SELECT count(DISTINCT post.post_id) INTO v_qualification_blocked_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  JOIN sw_police.position_qualification_requirement requirement
    ON requirement.position_id=position.position_id
   AND requirement.effective_from_tick<=0
   AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=0)
  WHERE position.position_type IN ('sworn','mixed')
    AND position.minimum_rank_order<=1
    AND position.maximum_rank_order>=1;
  RAISE NOTICE 'BP08 unit-scope Constable-rank-fit posts with qualification requirements: %',v_qualification_blocked_posts;
  IF v_qualification_blocked_posts<>48 THEN
    RAISE EXCEPTION 'expected 48 Constable-rank-fit posts blocked by verified qualification requirements, found %',v_qualification_blocked_posts;
  END IF;

  v_rank_fit_with_explicit_not_required_policy:=v_sworn_not_required_posts;
  IF v_rank_fit_with_explicit_not_required_policy<>200
     OR v_unconfigured_rank_fit_posts<>40
     OR v_qualification_blocked_posts<>48
     OR v_sworn_mixed_posts-v_constable_rank_fit_posts<>110
     OR v_sworn_mixed_posts-(v_rank_fit_with_explicit_not_required_policy
          +v_unconfigured_rank_fit_posts+v_qualification_blocked_posts)<>110 THEN
    RAISE EXCEPTION 'opening Constable rank/qualification boundary is inconsistent: approved no-extra-qualification %, unconfigured mixed %, investigator qualification %, higher-rank %',
      v_rank_fit_with_explicit_not_required_policy,
      v_unconfigured_rank_fit_posts,
      v_qualification_blocked_posts,
      v_sworn_mixed_posts-v_constable_rank_fit_posts;
  END IF;

  IF EXISTS(SELECT 1 FROM sw_police.personnel_civilian_classification) THEN
    RAISE EXCEPTION 'empty opening fixture must not invent individual civilian job classifications';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.opening_personnel_allocation) THEN
    RAISE EXCEPTION 'foundation-only acceptance fixture must not pre-populate opening staffing allocation rows';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment appointment
            JOIN sw_police.position_definition position USING(position_id)
            WHERE position.position_type='civilian') THEN
    RAISE EXCEPTION 'empty opening fixture must not fabricate civilian post appointments';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='career_post_civilian_classification_guard'
      AND tgrelid='sw_police.career_post_appointment'::regclass
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'civilian post classification guard is not installed';
  END IF;
END
$bp08_civilian_classification$;

SELECT
  'BP08 civilian classification gate passed' AS result,
  82 AS civilian_posts_classified_by_position,
  200 AS sworn_constable_entry_posts_with_no_additional_qualification,
  40 AS mixed_constable_rank_fit_posts_pending_specialist_policy,
  48 AS investigator_posts_requiring_verified_qualification,
  110 AS higher_rank_posts_not_constable_compatible,
  198 AS sworn_posts_not_assignable_at_opening;

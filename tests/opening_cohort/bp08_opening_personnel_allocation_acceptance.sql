\set ON_ERROR_STOP on
DO $bp08_opening_personnel_allocation$
DECLARE
  v_allocated integer;
  v_sworn_posts integer;
  v_civilian_posts integer;
  v_reserve integer;
  v_progression integer;
  v_appointments integer;
  v_memberships integer;
  v_vacant integer;
  v_constables integer;
  v_sergeants integer;
  v_assistant_chiefs integer;
  v_deputy_chiefs integer;
  v_rank_progression_events integer;
  v_civilian_classifications integer;
  v_mixed_vacant integer;
  v_investigator_vacant integer;
  v_higher_rank_vacant integer;
  v_academy_vacant integer;
BEGIN
  SELECT count(*) INTO v_allocated
  FROM sw_police.opening_personnel_allocation
  WHERE cohort_code='OPENING-POLICE-500';
  IF v_allocated<>500 THEN
    RAISE EXCEPTION 'opening allocation ledger must account for all 500 personnel; found %',v_allocated;
  END IF;

  SELECT count(*) INTO v_sworn_posts
  FROM sw_police.opening_personnel_allocation
  WHERE allocation_role='unit_post' AND personnel_category='sworn_officer';
  SELECT count(*) INTO v_civilian_posts
  FROM sw_police.opening_personnel_allocation
  WHERE allocation_role='unit_post' AND personnel_category='civilian_employee';
  SELECT count(*) INTO v_reserve
  FROM sw_police.opening_personnel_allocation
  WHERE allocation_role='reserve' AND personnel_category='sworn_officer';
  SELECT count(*) INTO v_progression
  FROM sw_police.opening_personnel_allocation
  WHERE allocation_role='progression_pool' AND personnel_category='sworn_officer';
  IF (v_sworn_posts,v_civilian_posts,v_reserve,v_progression)<>(288,82,20,110) THEN
    RAISE EXCEPTION 'opening category allocation mismatch: sworn posts %, civilian posts %, reserve %, progression %',
      v_sworn_posts,v_civilian_posts,v_reserve,v_progression;
  END IF;

  SELECT count(*) INTO v_appointments
  FROM sw_police.career_post_appointment appointment
  JOIN sw_police.opening_personnel_allocation allocation
    ON allocation.personnel_id=appointment.personnel_id
   AND allocation.post_id=appointment.post_id
  WHERE allocation.allocation_role='unit_post';
  SELECT count(DISTINCT membership.personnel_id) INTO v_memberships
  FROM sw_police.unit_membership membership
  JOIN sw_police.opening_personnel_allocation allocation
    ON allocation.personnel_id=membership.personnel_id
  WHERE allocation.allocation_role='unit_post'
    AND membership.membership_type='primary'
    AND membership.effective_from_tick=0;
  IF (v_appointments,v_memberships)<>(370,370) THEN
    RAISE EXCEPTION 'opening appointments/memberships mismatch: appointments %, primary memberships %',
      v_appointments,v_memberships;
  END IF;

  SELECT count(*) INTO v_vacant
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  WHERE sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  IF v_vacant<>134 THEN
    RAISE EXCEPTION 'expected 134 total opening unit-post vacancies (110 rank-gated plus 24 separate Academy posts), found %',v_vacant;
  END IF;

  SELECT count(*) INTO v_constables
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.career_rank_assignment rank USING(personnel_id)
  WHERE allocation.personnel_category IN ('sworn_officer','reserve')
    AND rank.rank_code='CONSTABLE'
    AND rank.assignment_type='substantive'
    AND rank.effective_from_tick=0
    AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0);
  SELECT count(*) INTO v_sergeants
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.career_rank_assignment rank USING(personnel_id)
  WHERE allocation.allocation_role='progression_pool'
    AND rank.rank_code='SERGEANT'
    AND rank.effective_from_tick=0
    AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0);
  SELECT count(*) INTO v_assistant_chiefs
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.career_rank_assignment rank USING(personnel_id)
  WHERE allocation.allocation_role='progression_pool'
    AND rank.rank_code='ASSISTANT_CHIEF'
    AND rank.effective_from_tick=0
    AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0);
  SELECT count(*) INTO v_deputy_chiefs
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.career_rank_assignment rank USING(personnel_id)
  WHERE allocation.allocation_role='progression_pool'
    AND rank.rank_code='DEPUTY_CHIEF'
    AND rank.effective_from_tick=0
    AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0);
  SELECT count(*) INTO v_rank_progression_events
  FROM sw_police.career_rank_progression_event event
  JOIN sw_police.opening_personnel_allocation allocation USING(personnel_id)
  WHERE allocation.cohort_code='OPENING-POLICE-500';
  IF (v_constables,v_sergeants,v_assistant_chiefs,v_deputy_chiefs,v_rank_progression_events)
     <> (400,14,2,2,40) THEN
    RAISE EXCEPTION 'opening controlled rank progression mismatch: Constables %, Sergeants %, Assistant Chiefs %, Deputy Chiefs %, progression events %',
      v_constables,v_sergeants,v_assistant_chiefs,v_deputy_chiefs,v_rank_progression_events;
  END IF;

  SELECT count(DISTINCT allocation.personnel_id) INTO v_allocated
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.personnel_qualification_reference qualification
    ON qualification.personnel_id=allocation.personnel_id
   AND qualification.verification_status='verified'
   AND qualification.effective_from_tick<=0
   AND (qualification.valid_to_tick IS NULL OR qualification.valid_to_tick>=0)
  WHERE allocation.personnel_category='sworn_officer'
    AND allocation.allocation_role='unit_post'
    AND qualification.qualification_ref IN (
      'SWPS-QUAL-PATROL-OPERATIONS','SWPS-QUAL-TRAFFIC-OPERATIONS',
      'SWPS-QUAL-PORT-OPERATIONS','SWPS-QUAL-PUBLIC-ORDER',
      'SWPS-QUAL-INVESTIGATIVE-PRACTICE','SWPS-QUAL-SAFEGUARDING-PRACTICE',
      'SWPS-QUAL-TRAINING-DELIVERY','SWPS-QUAL-CUSTODY-PRACTICE'
    );
  IF v_allocated<>288 THEN
    RAISE EXCEPTION 'all 288 opening sworn post-holders require one verified opening foundation credential; found %',v_allocated;
  END IF;

  IF (SELECT count(*) FROM sw_training.qualification_definition
      WHERE (
        qualification_ref IN (
          'SWPS-QUAL-PATROL-OPERATIONS','SWPS-QUAL-TRAFFIC-OPERATIONS',
          'SWPS-QUAL-PORT-OPERATIONS','SWPS-QUAL-PUBLIC-ORDER',
          'SWPS-QUAL-SAFEGUARDING-PRACTICE','SWPS-QUAL-TRAINING-DELIVERY',
          'SWPS-QUAL-CUSTODY-PRACTICE'
        ) AND qualification_version='1.0'
      ) OR (
        qualification_ref='SWPS-QUAL-INVESTIGATIVE-PRACTICE'
        AND qualification_version='1'
      ))<>8 THEN
    RAISE EXCEPTION 'all eight opening foundation qualification definitions must use their canonical versions (investigator v1; other foundations v1.0)';
  END IF;

  IF NOT sw_governance.decision_authorises(
       'BP30:OPENING-WORLD-BASELINE:BP08:2026-12-08',
       'domain:opening-establishment','opening_world_baseline','blueprint','BP08',0
     ) THEN
    RAISE EXCEPTION 'the parent player-approved BP30 opening-world decision must remain effective at tick zero';
  END IF;

  IF (SELECT count(*) FROM sw_training.qualification_award_authority
      WHERE award_ref LIKE 'BP32:OPENING-BASELINE:%'
        AND effective_from_tick=0)<>288 THEN
    RAISE EXCEPTION 'opening baseline must retain 288 immutable BP32 qualification awards';
  END IF;

  IF (SELECT count(*) FROM sw_training.opening_baseline_qualification_evidence evidence
      JOIN sw_training.qualification_award_authority award USING(evidence_ref)
      WHERE award.award_ref LIKE 'BP32:OPENING-BASELINE:%'
        AND evidence.provenance='opening_baseline'
        AND evidence.effective_tick=0)<>288 THEN
    RAISE EXCEPTION 'all 288 opening awards must reference explicit tick-zero opening-baseline evidence';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority award
    JOIN sw_training.qualification_assessment_outcome assessment
      ON assessment.assessment_ref=award.evidence_ref
    WHERE award.award_ref LIKE 'BP32:OPENING-BASELINE:%'
  ) THEN
    RAISE EXCEPTION 'opening-baseline credentials must not be misrepresented as gameplay assessment passes';
  END IF;

  IF (SELECT count(*) FROM sw_police.unit_capability_qualification_requirement
      WHERE unit_id IN ('SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC','SWPS-UNIT-PORT','SWPS-UNIT-PUBLICORDER','SWPS-UNIT-SAFE')
        AND effective_from_tick=0)<>14 THEN
    RAISE EXCEPTION 'five staffed dispatchable units must each have their complete capability qualification matrix';
  END IF;

  SELECT count(*) INTO v_civilian_classifications
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.personnel_civilian_classification classification USING(personnel_id)
  JOIN sw_police.position_civilian_classification_requirement requirement
    ON requirement.position_id=allocation.position_id
   AND requirement.classification_code=classification.classification_code
   AND requirement.effective_from_tick<=0
   AND (requirement.effective_to_tick IS NULL OR requirement.effective_to_tick>=0)
  WHERE allocation.personnel_category='civilian_employee'
    AND allocation.allocation_role='unit_post'
    AND classification.effective_from_tick=0;
  IF v_civilian_classifications<>82 THEN
    RAISE EXCEPTION 'all 82 civilian employees must hold the classification matching their appointed position; found %',v_civilian_classifications;
  END IF;

  SELECT count(*) INTO v_mixed_vacant
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type='mixed'
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  SELECT count(*) INTO v_investigator_vacant
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  WHERE post.position_id='SWPS-POS-INVESTIGATOR'
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  SELECT count(*) INTO v_higher_rank_vacant
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type IN ('sworn','mixed')
    AND position.minimum_rank_order>1
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  SELECT count(*) INTO v_academy_vacant
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  WHERE post.position_id LIKE 'SWPS-POS-ACADEMY-%'
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  IF (v_mixed_vacant,v_investigator_vacant,v_higher_rank_vacant,v_academy_vacant)<>(6,0,110,24) THEN
    RAISE EXCEPTION 'opening vacancies must reconcile to 110 rank-gated posts and 24 separate Academy vacancies (including six mixed instructor posts), with no investigator gap; found %, %, %, %',
      v_mixed_vacant,v_investigator_vacant,v_higher_rank_vacant,v_academy_vacant;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM sw_police.opening_personnel_allocation allocation
    WHERE allocation.allocation_role IN ('reserve','progression_pool')
      AND (
        EXISTS(SELECT 1 FROM sw_police.career_post_appointment appointment
               WHERE appointment.personnel_id=allocation.personnel_id)
        OR EXISTS(SELECT 1 FROM sw_police.unit_membership membership
                  WHERE membership.personnel_id=allocation.personnel_id
                    AND membership.membership_type='primary')
      )
  ) THEN
    RAISE EXCEPTION 'reserve and progression-pool personnel must remain unposted and without primary unit membership';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.opening_personnel_allocation
    WHERE allocation_role='unit_post'
    GROUP BY post_id HAVING count(*)<>1
  ) THEN
    RAISE EXCEPTION 'an authorised unit post has duplicate opening personnel allocations';
  END IF;
END
$bp08_opening_personnel_allocation$;

SELECT
  'BP08 opening personnel allocation passed' AS result,
  500 AS personnel_accounted_for,
  370 AS unit_post_appointments,
  20 AS reserve_unposted,
  110 AS progression_pool_unposted,
  134 AS total_unit_posts_vacant,
  110 AS rank_gated_vacant_posts,
  24 AS separate_academy_vacant_posts;

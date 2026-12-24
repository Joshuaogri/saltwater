\set ON_ERROR_STOP on
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $bp08_integrated_opening_acceptance$
DECLARE
  v_people integer;
  v_careers integer;
  v_ranks integer;
  v_rank_events integer;
  v_post_appointments integer;
  v_base_appointments integer;
  v_command_appointments integer;
  v_unit_supervisors integer;
  v_supervised_units integer;
  v_chief_oversight_units integer;
  v_memberships integer;
  v_reserves_unposted integer;
  v_progression_unposted integer;
  v_chief_terms integer;
  v_chief_rank_order integer;
  v_deployments integer;
  v_deployed_members integer;
  v_resource_attestations integer;
  v_employment integer;
  v_work_rest integer;
  v_rosters integer;
  v_shifts integer;
  v_slots integer;
  v_required integer;
  v_assignments integer;
  v_unique_assignees integer;
  v_vacant_unit_posts integer;
  v_rank_gated_vacancies integer;
  v_academy_vacancies integer;
  v_player_bindings integer;
BEGIN
  SELECT count(*) INTO v_people FROM sw_police.personnel;
  SELECT count(*) INTO v_careers FROM sw_police.career_episode;
  SELECT count(*) INTO v_ranks
  FROM sw_police.career_rank_assignment
  WHERE assignment_type='substantive'
    AND effective_from_tick<=0
    AND (effective_to_tick IS NULL OR effective_to_tick>=0);
  SELECT count(*) INTO v_rank_events
  FROM sw_police.career_rank_progression_event event
  JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
  WHERE member.cohort_code='OPENING-POLICE-500';

  IF (v_people,v_careers,v_ranks,v_rank_events)<>(500,500,418,40) THEN
    RAISE EXCEPTION 'BP08 personnel/rank baseline mismatch: people %, careers %, current ranks %, progression events %',
      v_people,v_careers,v_ranks,v_rank_events;
  END IF;

  IF (SELECT count(*) FROM sw_police.personnel
      WHERE personnel_category='sworn_officer')<>398
     OR (SELECT count(*) FROM sw_police.personnel
      WHERE personnel_category='reserve')<>20
     OR (SELECT count(*) FROM sw_police.personnel
      WHERE personnel_category='civilian_employee')<>82 THEN
    RAISE EXCEPTION 'BP08 opening personnel category totals must remain 398 sworn, 20 reserve and 82 civilian';
  END IF;

  IF (SELECT count(*) FROM sw_police.career_rank_assignment rank
      JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
      WHERE member.cohort_code='OPENING-POLICE-500'
        AND rank.assignment_type='substantive'
        AND rank.effective_from_tick<=0
        AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
        AND rank.rank_code='CONSTABLE')<>400
     OR (SELECT count(*) FROM sw_police.career_rank_assignment rank
      JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
      WHERE member.cohort_code='OPENING-POLICE-500'
        AND rank.assignment_type='substantive'
        AND rank.effective_from_tick<=0
        AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
        AND rank.rank_code='SERGEANT')<>14
     OR (SELECT count(*) FROM sw_police.career_rank_assignment rank
      JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
      WHERE member.cohort_code='OPENING-POLICE-500'
        AND rank.assignment_type='substantive'
        AND rank.effective_from_tick<=0
        AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
        AND rank.rank_code='ASSISTANT_CHIEF')<>2
     OR (SELECT count(*) FROM sw_police.career_rank_assignment rank
      JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
      WHERE member.cohort_code='OPENING-POLICE-500'
        AND rank.assignment_type='substantive'
        AND rank.effective_from_tick<=0
        AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
        AND rank.rank_code='DEPUTY_CHIEF')<>2 THEN
    RAISE EXCEPTION 'BP08 rank distribution must be 400 Constable, 14 Sergeant, 2 Assistant Chief and 2 Deputy Chief';
  END IF;

  SELECT count(*) INTO v_base_appointments
  FROM sw_police.opening_personnel_allocation allocation
  JOIN sw_police.career_post_appointment appointment
    ON appointment.personnel_id=allocation.personnel_id
   AND appointment.post_id=allocation.post_id
  WHERE allocation.cohort_code='OPENING-POLICE-500'
    AND allocation.allocation_role='unit_post'
    AND appointment.appointment_type='substantive'
    AND appointment.effective_from_tick=0;
  SELECT count(*) INTO v_command_appointments
  FROM sw_police.career_post_appointment
  WHERE source_ref LIKE 'BP07:OPENING:EXECUTIVE-APPOINTMENT:%'
     OR source_ref LIKE 'BP07:OPENING:UNIT-SUPERVISOR:%';
  SELECT count(*) INTO v_post_appointments
  FROM sw_police.career_post_appointment
  WHERE appointment_type='substantive'
    AND effective_from_tick=0
    AND (effective_to_tick IS NULL OR effective_to_tick>=0);
  IF (v_base_appointments,v_command_appointments,v_post_appointments)<>(370,18,388) THEN
    RAISE EXCEPTION 'BP08 appointments mismatch: opening allocation %, command %, total current %',
      v_base_appointments,v_command_appointments,v_post_appointments;
  END IF;

  SELECT count(DISTINCT membership.personnel_id) INTO v_memberships
  FROM sw_police.unit_membership membership
  WHERE membership.membership_type='primary'
    AND membership.effective_from_tick<=0
    AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=0)
    AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>0);
  IF v_memberships<>384 THEN
    RAISE EXCEPTION 'BP08 must have 384 unique primary unit memberships; found %',v_memberships;
  END IF;

  SELECT count(*),count(DISTINCT unit_id)
  INTO v_unit_supervisors,v_supervised_units
  FROM sw_police.unit_command_roles_at_tick(0)
  WHERE command_role_code='UNIT_SUPERVISOR'
    AND substantive_holder_personnel_id IS NOT NULL
    AND unit_id IN (
      SELECT DISTINCT unit_id FROM sw_police.opening_personnel_allocation
      WHERE cohort_code='OPENING-POLICE-500' AND allocation_role='unit_post'
    );
  SELECT count(DISTINCT allocation.unit_id) INTO v_chief_oversight_units
  FROM sw_police.opening_personnel_allocation allocation
  WHERE allocation.cohort_code='OPENING-POLICE-500'
    AND allocation.allocation_role='unit_post'
    AND NOT EXISTS(
      SELECT 1 FROM sw_police.unit_command_roles_at_tick(0) role
      WHERE role.unit_id=allocation.unit_id
        AND role.command_role_code='UNIT_SUPERVISOR'
        AND role.substantive_holder_personnel_id IS NOT NULL
    );
  IF (v_unit_supervisors,v_supervised_units,v_chief_oversight_units)<>(14,11,3) THEN
    RAISE EXCEPTION 'BP08 command hierarchy mismatch: supervisor appointments %, supervised units %, Chief-overseen support units %',
      v_unit_supervisors,v_supervised_units,v_chief_oversight_units;
  END IF;

  SELECT count(*) INTO v_reserves_unposted
  FROM sw_police.opening_personnel_allocation allocation
  WHERE allocation.cohort_code='OPENING-POLICE-500'
    AND allocation.allocation_role='reserve'
    AND NOT EXISTS(SELECT 1 FROM sw_police.career_post_appointment appointment
                   WHERE appointment.personnel_id=allocation.personnel_id)
    AND NOT EXISTS(SELECT 1 FROM sw_police.unit_membership membership
                   WHERE membership.personnel_id=allocation.personnel_id
                     AND membership.membership_type='primary');
  SELECT count(*) INTO v_progression_unposted
  FROM sw_police.opening_personnel_allocation allocation
  WHERE allocation.cohort_code='OPENING-POLICE-500'
    AND allocation.allocation_role='progression_pool'
    AND NOT EXISTS(SELECT 1 FROM sw_police.career_post_appointment appointment
                   WHERE appointment.personnel_id=allocation.personnel_id);
  IF (v_reserves_unposted,v_progression_unposted)<>(20,92) THEN
    RAISE EXCEPTION 'BP08 reserve/progression reconciliation mismatch: reserve unposted %, progression pool unposted %',
      v_reserves_unposted,v_progression_unposted;
  END IF;

  SELECT count(*) INTO v_chief_terms
  FROM sw_police.chief_term term
  JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
  WHERE member.cohort_code='OPENING-POLICE-500'
    AND member.candidate_ref='SWPSEED-000001'
    AND term.term_number=1
    AND term.starts_at_tick=0
    AND term.ends_at_tick_exclusive=sw_runtime.anniversary_tick(0::bigint,5)
    AND term.renewal_of_term_id IS NULL;
  SELECT rank.rank_order INTO v_chief_rank_order
  FROM sw_police.chief_term term
  JOIN sw_police.career_rank_assignment assignment
    ON assignment.personnel_id=term.personnel_id
   AND assignment.assignment_type='substantive'
   AND assignment.effective_from_tick<=0
   AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>=0)
  JOIN sw_police.rank_definition rank ON rank.rank_code=assignment.rank_code
  JOIN sw_police.opening_personnel_cohort_member member
    ON member.personnel_id=term.personnel_id
  WHERE member.candidate_ref='SWPSEED-000001';
  IF v_chief_terms<>1 OR v_chief_rank_order NOT BETWEEN 6 AND 8 THEN
    RAISE EXCEPTION 'BP08 initial Chief term must belong to the approved rank-6-to-8 NPC Chief candidate; terms %, rank %',
      v_chief_terms,v_chief_rank_order;
  END IF;

  SELECT count(*) INTO v_employment
  FROM sw_hr.employment
  WHERE employer_organisation_id='SWPS-DEP-001'
    AND employment_status='active'
    AND effective_from_tick=0
    AND evidence_class='generated_fictional_canon';
  SELECT count(*) INTO v_work_rest
  FROM sw_hr.work_rest_policy_version
  WHERE policy_ref='SWPS-POLICE-OPENING-8H'
    AND policy_version=1
    AND lifecycle_state='approved'
    AND effective_from_tick=0
    AND effective_to_tick IS NULL
    AND maximum_consecutive_work_ticks=480
    AND minimum_rest_between_shifts_ticks=660
    AND rolling_window_ticks=20160
    AND maximum_work_in_rolling_window_ticks=5760;
  IF (v_employment,v_work_rest)<>(500,1) THEN
    RAISE EXCEPTION 'BP08/BP33 HR baseline mismatch: active NPC employment %, approved work/rest policies %',
      v_employment,v_work_rest;
  END IF;

  SELECT count(*) INTO v_rosters
  FROM sw_police.duty_roster_plan
  WHERE source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
    AND lifecycle_state='published'
    AND effective_from_tick=0
    AND effective_to_tick=480
    AND work_rest_policy_ref='SWPS-POLICE-OPENING-8H'
    AND work_rest_policy_version=1;
  SELECT count(*) INTO v_shifts
  FROM sw_police.duty_shift_instance shift
  JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
  WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
    AND shift.start_tick=0 AND shift.end_tick=480 AND shift.shift_state='planned';
  SELECT count(*),COALESCE(sum(required_count),0)
  INTO v_slots,v_required
  FROM sw_police.duty_roster_coverage_slot slot
  JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
  JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
  WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
    AND plan.lifecycle_state='published';
  SELECT count(*),count(DISTINCT personnel_id)
  INTO v_assignments,v_unique_assignees
  FROM sw_police.duty_roster_assignment assignment
  JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
  WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
    AND assignment.assignment_state='assigned'
    AND assignment.effective_from_tick=0
    AND assignment.effective_to_tick=480;
  IF (v_rosters,v_shifts,v_slots,v_required,v_assignments,v_unique_assignees)<>(14,14,v_slots,384,384,384)
     OR v_slots=0 THEN
    RAISE EXCEPTION 'BP08 opening roster/coverage mismatch: plans %, shifts %, slots %, required %, assignments %, unique NPCs %',
      v_rosters,v_shifts,v_slots,v_required,v_assignments,v_unique_assignees;
  END IF;
  IF EXISTS(
    SELECT 1
    FROM sw_police.duty_roster_coverage_slot slot
    JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
    JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
    WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
      AND (SELECT count(*) FROM sw_police.duty_roster_assignment assignment
           WHERE assignment.coverage_slot_id=slot.coverage_slot_id
             AND assignment.assignment_state='assigned'
             AND assignment.effective_from_tick<=shift.start_tick
             AND assignment.effective_to_tick>=shift.end_tick)<>slot.required_count
  ) THEN
    RAISE EXCEPTION 'BP08 published roster contains an unfilled or overfilled coverage slot';
  END IF;

  SELECT count(*) INTO v_resource_attestations
  FROM sw_police.unit_resource_readiness
  WHERE resource_package_ref='SWPS-UNIT-BASELINE-OPERATIONAL-V1'
    AND source_ref LIKE 'BP08:OPENING:RESOURCE-READINESS:%'
    AND effective_from_tick=0
    AND readiness_state='verified_ready';
  SELECT count(*) INTO v_deployments
  FROM sw_police.unit_deployment
  WHERE source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
    AND status='active'
    AND start_tick=0;
  SELECT count(*) INTO v_deployed_members
  FROM sw_police.unit_deployment_member member
  JOIN sw_police.unit_deployment deployment USING(deployment_id)
  WHERE deployment.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
    AND member.released_tick IS NULL;
  IF (v_resource_attestations,v_deployments,v_deployed_members)<>(5,14,384) THEN
    RAISE EXCEPTION 'BP08 opening deployments mismatch: resource attestations %, active deployments %, deployed NPC memberships %',
      v_resource_attestations,v_deployments,v_deployed_members;
  END IF;

  SELECT count(*) INTO v_vacant_unit_posts
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  WHERE sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  SELECT count(*) INTO v_rank_gated_vacancies
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  JOIN sw_police.position_definition position USING(position_id)
  WHERE position.position_type IN ('sworn','mixed')
    AND position.minimum_rank_order>1
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  SELECT count(*) INTO v_academy_vacancies
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit'
  WHERE post.position_id LIKE 'SWPS-POS-ACADEMY-%'
    AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant';
  IF (v_vacant_unit_posts,v_rank_gated_vacancies,v_academy_vacancies)<>(120,96,24) THEN
    RAISE EXCEPTION 'BP08 504-post opening establishment mismatch: unit vacancies %, rank-gated vacancies %, Academy vacancies %',
      v_vacant_unit_posts,v_rank_gated_vacancies,v_academy_vacancies;
  END IF;

  SELECT count(*) INTO v_player_bindings
  FROM sw_police.personnel person
  WHERE sw_auth.is_player_person_bound(person.person_id);
  IF v_player_bindings<>0 THEN
    RAISE EXCEPTION 'BP08 opening NPC materialisation must not bind the player to a police personnel record';
  END IF;
END
$bp08_integrated_opening_acceptance$;

SELECT
  'BP08 integrated opening NPC acceptance passed' AS result,
  500 AS personnel,
  388 AS substantive_post_appointments,
  384 AS primary_unit_memberships,
  18 AS command_appointments,
  1 AS five_year_chief_term,
  500 AS HR_employment_records,
  1 AS approved_work_rest_policy,
  14 AS published_unit_rosters,
  384 AS roster_assignments,
  14 AS active_unit_deployments,
  384 AS deployed_NPC_members,
  120 AS remaining_unit_post_vacancies;
COMMIT;

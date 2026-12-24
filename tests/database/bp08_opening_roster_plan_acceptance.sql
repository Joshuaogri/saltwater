\set ON_ERROR_STOP on

-- The owner fixture contains three staffed Patrol posts, one substantive NPC
-- supervisor, three BP33 employment rows and one approved eight-hour policy.
SET ROLE sw_game_command;
DO $bp08_opening_roster_create$
DECLARE
  v_plan uuid;
  v_replay uuid;
BEGIN
  v_plan:=sw_police.create_bp08_opening_roster_plan(
    'SWPS-UNIT-PATROL',
    '00000000-0000-0000-0000-000000000101',
    '00000000-0000-0000-0000-000000000301',
    'SWPS-BP08-TEST',1,
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL',
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL'
  );
  v_replay:=sw_police.create_bp08_opening_roster_plan(
    'SWPS-UNIT-PATROL',
    '00000000-0000-0000-0000-000000000101',
    '00000000-0000-0000-0000-000000000301',
    'SWPS-BP08-TEST',1,
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL',
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL'
  );
  IF v_plan IS NULL OR v_replay<>v_plan THEN
    RAISE EXCEPTION 'BP08 opening roster plan creation/replay was not idempotent';
  END IF;
END
$bp08_opening_roster_create$;
RESET ROLE;

DO $bp08_opening_roster_verify$
DECLARE
  v_plan uuid;
  v_slots integer;
  v_required integer;
  v_shifts integer;
  v_assignments integer;
  v_posts integer;
  v_employment integer;
BEGIN
  SELECT roster_plan_id INTO STRICT v_plan
  FROM sw_police.duty_roster_plan
  WHERE plan_ref='BP08-OPENING-SWPS-UNIT-PATROL-V1'
    AND source_ref='BP08:OPENING:ROSTER:SWPS-UNIT-PATROL';

  SELECT count(*) INTO v_shifts
  FROM sw_police.duty_shift_instance
  WHERE roster_plan_id=v_plan AND start_tick=0 AND end_tick=480
    AND shift_state='planned';
  SELECT count(*),COALESCE(sum(required_count),0)::integer
    INTO v_slots,v_required
  FROM sw_police.duty_roster_coverage_slot slot
  JOIN sw_police.duty_shift_instance shift
    ON shift.shift_instance_id=slot.shift_instance_id
  WHERE shift.roster_plan_id=v_plan;
  SELECT count(*) INTO v_assignments
  FROM sw_police.duty_roster_assignment assignment
  JOIN sw_police.duty_shift_instance shift
    ON shift.shift_instance_id=assignment.shift_instance_id
  WHERE shift.roster_plan_id=v_plan;

  SELECT count(*) INTO v_posts
  FROM sw_police.career_post_appointment appointment
  JOIN sw_police.unit_membership membership
    ON membership.position_appointment_id=appointment.position_appointment_id
   AND membership.unit_id='SWPS-UNIT-PATROL'
   AND membership.effective_from_tick=0
   AND membership.actual_end_tick IS NULL
  JOIN sw_police.personnel personnel ON personnel.personnel_id=appointment.personnel_id
  JOIN sw_hr.employment employment
    ON employment.person_id=personnel.person_id
   AND employment.employer_organisation_id='SWPS-DEP-001'
   AND employment.employment_status='active'
   AND employment.effective_from_tick<=0
   AND (employment.effective_to_tick IS NULL OR employment.effective_to_tick>0)
  JOIN sw_police.authorised_post post ON post.post_id=appointment.post_id
  WHERE appointment.appointment_type='substantive'
    AND appointment.effective_from_tick=0
    AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=0)
    AND sw_police.authorised_post_component_owner_at(post.post_id,0)='SWPS-UNIT-PATROL';

  SELECT count(*) INTO v_employment
  FROM sw_hr.employment
  WHERE employer_organisation_id='SWPS-DEP-001'
    AND employment_status='active' AND effective_from_tick=0;

  IF v_shifts<>1 OR v_slots<>2 OR v_required<>v_posts OR v_posts<>3
     OR v_assignments<>0 OR v_employment<>3 THEN
    RAISE EXCEPTION 'BP08 opening roster reconciliation mismatch: shifts %, slots %, required %, staffed posts %, assignments %, HR rows %',
      v_shifts,v_slots,v_required,v_posts,v_assignments,v_employment;
  END IF;

  IF (SELECT count(*) FROM sw_police.duty_roster_plan
      WHERE source_ref='BP08:OPENING:ROSTER:SWPS-UNIT-PATROL')<>1 THEN
    RAISE EXCEPTION 'BP08 opening roster idempotency created duplicate plans';
  END IF;
END
$bp08_opening_roster_verify$;

SELECT 'BP08 opening roster plan, staffed-post coverage and HR read-only integration passed' AS result;

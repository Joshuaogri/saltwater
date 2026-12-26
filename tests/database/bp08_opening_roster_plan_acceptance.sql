\set ON_ERROR_STOP on

BEGIN;

SET ROLE sw_hr_owner;
INSERT INTO sw_hr.employment(
  employment_id,person_id,employer_organisation_id,role_title,
  employment_status,effective_from_tick,recorded_tick,source_ref,
  actor_ref,evidence_class,idempotency_key
)
SELECT
  'SWPS-EMP-OPENING-'||personnel.personnel_id::text,
  personnel.person_id,
  'SWPS-DEP-001',
  position.position_title,
  'active',0,0,
  'BP08:TEST:HR:OPENING:'||personnel.personnel_id::text,
  'NPC-DIRECTOR:BP33:OPENING-EMPLOYMENT',
  'generated_fictional_canon',
  'BP08:TEST:HR:OPENING:'||personnel.personnel_id::text
FROM sw_police.personnel personnel
JOIN LATERAL sw_police.personnel_service_at_tick(personnel.personnel_id,0::bigint) service
  ON service.service_state='active'
JOIN sw_police.career_episode career
  ON career.personnel_id=personnel.personnel_id
 AND career.player_id IS NULL
 AND career.career_status='active'
 AND career.started_tick<=0
JOIN sw_police.career_post_appointment appointment
  ON appointment.personnel_id=personnel.personnel_id
 AND appointment.career_id=career.career_id
 AND appointment.appointment_type='substantive'
 AND appointment.effective_from_tick<=0
 AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=0)
JOIN sw_police.authorised_post post ON post.post_id=appointment.post_id
JOIN sw_police.position_definition position ON position.position_id=post.position_id
WHERE post.component_id='SWPS-UNIT-PATROL'
  AND position.position_id='SWPS-POS-PATROL'
  AND personnel.dossier_state='serving'
  AND personnel.identity_link_state='verified'
  AND NOT sw_auth.is_player_person_bound(personnel.person_id)
UNION ALL
SELECT
  'SWPS-EMP-OPENING-'||personnel.personnel_id::text,
  personnel.person_id,
  'SWPS-DEP-001',
  position.position_title,
  'active',0,0,
  'BP08:TEST:HR:OPENING:'||personnel.personnel_id::text,
  'NPC-DIRECTOR:BP33:OPENING-EMPLOYMENT',
  'generated_fictional_canon',
  'BP08:TEST:HR:OPENING:'||personnel.personnel_id::text
FROM sw_police.personnel personnel
JOIN sw_police.authorised_post post
  ON post.post_id='SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-001'
JOIN sw_police.position_definition position ON position.position_id=post.position_id
WHERE personnel.personnel_id=md5('BP08-PERSONNEL:SWPSEED-000035')::uuid
ON CONFLICT (employment_id) DO NOTHING;
RESET ROLE;

  -- The full 500-person allocation has 150 staffed Patrol posts; a temporary
-- Sergeant command appointment exercises the roster writer and is rolled back.
SET ROLE sw_game_command;
DO $bp08_opening_roster_create$
DECLARE
  v_plan uuid;
  v_replay uuid;
  v_actor uuid;
  v_authority text;
  v_supervisors integer;
  v_branchheads integer;
  v_appointment uuid;
BEGIN
  v_actor:=md5('BP08-PERSONNEL:SWPSEED-000035')::uuid;
  SELECT sw_police.appoint_npc_to_authorised_post(
    v_actor,
    'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-001',
    0,NULL,
    'domain:opening-establishment',
    'BP06:OPENING-STAFFING-ALLOCATION-V1',
    'Disposable BP08 roster acceptance only; temporary Sergeant command appointment rolled back after verification.',
    'BP08:TEST:ROSTER-COMMAND:SWPS-UNIT-PATROL',
    'BP08:TEST:ROSTER-COMMAND:SWPS-UNIT-PATROL'
  ) INTO v_appointment;
  v_authority:=v_appointment::text;
  SELECT count(*) FILTER (WHERE command_role_code='UNIT_SUPERVISOR' AND substantive_holder_personnel_id IS NOT NULL),
         count(*) FILTER (WHERE command_role_code='BRANCH_HEAD' AND substantive_holder_personnel_id IS NOT NULL)
  INTO v_supervisors,v_branchheads
  FROM sw_police.unit_command_roles_at_tick(0);
  IF (v_supervisors,v_branchheads)<>(1,0) THEN
    RAISE EXCEPTION 'BP08 disposable command authority mismatch: supervisors %, branch heads %',v_supervisors,v_branchheads;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_command_roles_at_tick(0)
    WHERE unit_id='SWPS-UNIT-PATROL'
      AND command_role_code='UNIT_SUPERVISOR'
      AND substantive_holder_personnel_id=v_actor
      AND substantive_position_appointment_id::text=v_authority
  ) THEN
    RAISE EXCEPTION 'BP08 command reader did not expose the temporary substantive Patrol supervisor';
  END IF;
  -- The controlled BP07 appointment writer has already enforced the supervisor post's rank band.
  PERFORM sw_hr.record_work_rest_policy_version(
    'SWPS-BP08-TEST',1,'approved',0,NULL,
    480,660,20160,5760,10035,
    'BP05:CHIEF:TEST:WORKREST','BP05:CHIEF:TEST:WORKREST:APPROVED',
    'BP08 disposable full-shift NPC roster acceptance policy',
    'BP33:BP08:TEST:WORKREST:V1','BP33:BP08:TEST:WORKREST:IDEMPOTENCY'
  );

  v_plan:=sw_police.create_bp08_opening_roster_plan(
    'SWPS-UNIT-PATROL',v_actor,v_authority,
    'SWPS-BP08-TEST',1,
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT',
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT'
  );
  v_replay:=sw_police.create_bp08_opening_roster_plan(
    'SWPS-UNIT-PATROL',v_actor,v_authority,
    'SWPS-BP08-TEST',1,
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT',
    'BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT'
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
    AND source_ref='BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT';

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

  SELECT count(DISTINCT employment.person_id) INTO v_employment
  FROM sw_hr.employment employment
  JOIN sw_police.personnel personnel ON personnel.person_id=employment.person_id
  JOIN sw_police.unit_membership membership ON membership.personnel_id=personnel.personnel_id
  JOIN sw_police.career_post_appointment appointment
    ON appointment.position_appointment_id=membership.position_appointment_id
  WHERE membership.unit_id='SWPS-UNIT-PATROL'
    AND membership.effective_from_tick=0 AND membership.actual_end_tick IS NULL
    AND appointment.appointment_type='substantive'
    AND appointment.effective_from_tick=0
    AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=0)
    AND employment.employer_organisation_id='SWPS-DEP-001'
    AND employment.employment_status='active'
    AND employment.effective_from_tick<=0
    AND (employment.effective_to_tick IS NULL OR employment.effective_to_tick>0);

  IF v_shifts<>1 OR v_slots<>2 OR v_required<>v_posts OR v_posts<>151
     OR v_assignments<>0 OR v_employment<>v_posts THEN
    RAISE EXCEPTION 'BP08 opening roster reconciliation mismatch: shifts %, slots %, required %, staffed posts %, assignments %, HR rows %',
      v_shifts,v_slots,v_required,v_posts,v_assignments,v_employment;
  END IF;

  IF (SELECT count(*) FROM sw_police.duty_roster_plan
      WHERE source_ref='BP08:OPENING:ROSTER:SWPS-UNIT-PATROL:FULL-ESTABLISHMENT')<>1 THEN
    RAISE EXCEPTION 'BP08 opening roster idempotency created duplicate plans';
  END IF;
END
$bp08_opening_roster_verify$;

ROLLBACK;

SELECT 'BP08 opening roster plan, staffed-post coverage and HR read-only integration passed' AS result;

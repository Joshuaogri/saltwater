\set ON_ERROR_STOP on
BEGIN;

-- Owner-contract, checksum, command ACL and exact BP32 qualification-version checks.
DO $bp08_contract$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_policy
    WHERE position_id='SWPS-POS-INVESTIGATOR' AND policy_status='required'
      AND effective_from_tick=0
  ) THEN
    RAISE EXCEPTION 'BP08 investigator qualification policy seed is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_requirement
    WHERE position_id='SWPS-POS-INVESTIGATOR'
      AND qualification_ref='SWPS-QUAL-INVESTIGATIVE-PRACTICE'
      AND qualification_version='1'
  ) THEN
    RAISE EXCEPTION 'BP08 versioned BP32 qualification requirement is missing';
  END IF;
  IF has_function_privilege('sw_game_readonly',
       'sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE')
     OR NOT has_function_privilege('sw_game_command',
       'sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'BP08 controlled assignment ACL is not command-only';
  END IF;
  IF has_table_privilege('sw_police_owner','sw_hr.employment','INSERT')
     OR has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','INSERT') THEN
    RAISE EXCEPTION 'BP08 must not write BP33-owned HR records';
  END IF;
  IF has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','UPDATE') THEN
    RAISE EXCEPTION 'BP08 must not mutate BP06 qualification or BP07 career/rank history';
  END IF;
END
$bp08_contract$;

-- Disposable-only canonical persons and BP06 personnel/service histories.
SET ROLE sw_people_owner;
INSERT INTO sw_people.person(person_id) VALUES (9001),(9002),(9003),(9004);
RESET ROLE;

SET ROLE sw_police_personnel_owner;
INSERT INTO sw_police.personnel(personnel_id,person_id,dossier_state,identity_link_state)
VALUES
 ('00000000-0000-0000-0000-000000000101',9001,'serving','verified'),
 ('00000000-0000-0000-0000-000000000102',9002,'serving','verified'),
 ('00000000-0000-0000-0000-000000000103',9003,'serving','verified'),
 ('00000000-0000-0000-0000-000000000104',9004,'serving','verified');

INSERT INTO sw_police.personnel_service_engagement(
  appointment_id,personnel_id,personnel_category,service_state,is_primary,
  effective_from_tick,effective_to_tick
) VALUES
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000101','sworn_officer','active',true,0,NULL),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000102','sworn_officer','active',true,0,NULL),
 ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000103','sworn_officer','active',true,0,NULL);
RESET ROLE;

-- BP05 authorised posts and rank definitions; the three officers occupy one unit.
SET ROLE sw_police_owner;
INSERT INTO sw_police.rank_definition(rank_code,rank_order)
VALUES ('CONSTABLE',1),('SERGEANT',2)
ON CONFLICT(rank_code) DO NOTHING;

INSERT INTO sw_police.position_definition(
  position_id,position_code,position_title,position_type,component_id,
  minimum_rank_order,maximum_rank_order
) VALUES (
  'BP08-POS-UNIT-SUPERVISOR','UNIT_SUPERVISOR','Unit Supervisor','sworn',
  'SWPS-UNIT-PATROL',2,9
);
INSERT INTO sw_police.position_qualification_policy(
  position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason
) VALUES (
  'BP08-POS-UNIT-SUPERVISOR','not_required',0,
  'BP08:TEST:POLICY:AUTHORITY','BP08:TEST:POLICY:UNIT-SUPERVISOR',
  'Disposable command supervisor position requires no additional qualification.'
);

INSERT INTO sw_police.authorised_post(post_id,position_id,component_id,post_status,authorised_tick)
VALUES
 ('BP08-TEST-COMMAND-POST','BP08-POS-UNIT-SUPERVISOR','SWPS-UNIT-PATROL','filled',0),
 ('BP08-TEST-PATROL-POST-A','SWPS-POS-PATROL','SWPS-UNIT-PATROL','filled',0),
 ('BP08-TEST-PATROL-POST-B','SWPS-POS-PATROL','SWPS-UNIT-PATROL','filled',0);
RESET ROLE;

-- BP07 owns career, appointment and rank history. The BP08 trigger creates unit membership.
SET ROLE sw_police_career_owner;
INSERT INTO sw_police.career_episode(
  career_episode_id,personnel_id,episode_status,career_id,player_id,career_status,started_tick
) VALUES
 ('00000000-0000-0000-0000-000000000201','00000000-0000-0000-0000-000000000101','active','00000000-0000-0000-0000-000000000201',NULL,'active',0),
 ('00000000-0000-0000-0000-000000000202','00000000-0000-0000-0000-000000000102','active','00000000-0000-0000-0000-000000000202',NULL,'active',0),
 ('00000000-0000-0000-0000-000000000203','00000000-0000-0000-0000-000000000103','active','00000000-0000-0000-0000-000000000203',NULL,'active',0);

INSERT INTO sw_police.career_post_appointment(
  appointment_id,personnel_id,post_id,effective_from_tick,
  position_appointment_id,career_id,appointment_type,effective_to_tick
) VALUES
 ('00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000101','BP08-TEST-COMMAND-POST',0,'00000000-0000-0000-0000-000000000301','00000000-0000-0000-0000-000000000201','substantive',NULL),
 ('00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000102','BP08-TEST-PATROL-POST-A',0,'00000000-0000-0000-0000-000000000302','00000000-0000-0000-0000-000000000202','substantive',NULL),
 ('00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000103','BP08-TEST-PATROL-POST-B',0,'00000000-0000-0000-0000-000000000303','00000000-0000-0000-0000-000000000203','substantive',NULL);

INSERT INTO sw_police.career_rank_assignment(
  personnel_id,career_id,rank_code,assignment_type,effective_from_tick,effective_to_tick
) VALUES
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000201','SERGEANT','substantive',0,NULL),
 ('00000000-0000-0000-0000-000000000102','00000000-0000-0000-0000-000000000202','CONSTABLE','substantive',0,NULL),
 ('00000000-0000-0000-0000-000000000103','00000000-0000-0000-0000-000000000203','CONSTABLE','substantive',0,NULL);
RESET ROLE;

-- BP33-owned active employment records for the opening-baseline full-shift test.
SET ROLE sw_hr_owner;
INSERT INTO sw_hr.employment(
  employment_id,person_id,employer_organisation_id,role_title,employment_status,
  effective_from_tick,effective_to_tick,recorded_tick,source_ref,actor_ref,
  evidence_class,idempotency_key
) VALUES
 ('SWPS-EMP-OPENING-00000000-0000-0000-0000-000000000101',9001,'SWPS-DEP-001','Unit Supervisor','active',0,NULL,0,'BP08:TEST:EMPLOYMENT:ACTOR','BP08:TEST:HR','generated_fictional_canon','BP08:TEST:EMPLOYMENT:ACTOR'),
 ('SWPS-EMP-OPENING-00000000-0000-0000-0000-000000000102',9002,'SWPS-DEP-001','Patrol Officer','active',0,NULL,0,'BP08:TEST:EMPLOYMENT:A','BP08:TEST:HR','generated_fictional_canon','BP08:TEST:EMPLOYMENT:A'),
 ('SWPS-EMP-OPENING-00000000-0000-0000-0000-000000000103',9003,'SWPS-DEP-001','Patrol Officer','active',0,NULL,0,'BP08:TEST:EMPLOYMENT:B','BP08:TEST:HR','generated_fictional_canon','BP08:TEST:EMPLOYMENT:B');
RESET ROLE;

-- A synthetic player-bound person proves that the roster writer never absorbs a player identity.
SET ROLE sw_auth_owner;
INSERT INTO sw_auth.principal(principal_id,principal_kind,person_id)
VALUES ('00000000-0000-0000-0000-000000000404','player',9004);
RESET ROLE;

-- A real BP33 controlled policy writer creates the exact approved work/rest policy.
SET ROLE sw_game_command;
SELECT sw_hr.record_work_rest_policy_version(
  'SWPS-BP08-TEST',1,'approved',0,NULL,
  480,660,20160,5760,9001,
  'BP05:CHIEF:TEST:WORKREST','BP05:CHIEF:TEST:WORKREST:APPROVED',
  'BP08 disposable full-shift NPC roster acceptance policy',
  'BP33:BP08:TEST:WORKREST:V1','BP33:BP08:TEST:WORKREST:IDEMPOTENCY'
);
RESET ROLE;

-- BP08 creates an authorised plan, a full shift and one required patrol slot.
SET ROLE sw_police_owner;
INSERT INTO sw_police.duty_roster_plan(
  roster_plan_id,plan_ref,unit_id,plan_version,lifecycle_state,
  effective_from_tick,effective_to_tick,policy_ref,approval_ref,source_ref,
  work_rest_policy_ref,work_rest_policy_version
) VALUES (
  '00000000-0000-0000-0000-000000000401','BP08-TEST-ROSTER-PLAN',
  'SWPS-UNIT-PATROL',1,'draft',0,480,'BP08:ROSTER:POLICY:TEST',NULL,
  'BP08:TEST:PLAN','SWPS-BP08-TEST',1
);

INSERT INTO sw_police.duty_shift_instance(
  shift_instance_id,roster_plan_id,shift_ref,unit_id,start_tick,end_tick,
  shift_state,calendar_occurrence_ref,source_ref
) VALUES (
  '00000000-0000-0000-0000-000000000402',
  '00000000-0000-0000-0000-000000000401',
  'BP08-TEST-SHIFT','SWPS-UNIT-PATROL',0,480,'planned',
  'BP08:TEST:CALENDAR:OCCURRENCE','BP08:TEST:SHIFT'
);

INSERT INTO sw_police.duty_roster_coverage_slot(
  coverage_slot_id,shift_instance_id,slot_ref,duty_function_code,
  position_id,required_count,capability_code,source_ref
) VALUES (
  '00000000-0000-0000-0000-000000000403',
  '00000000-0000-0000-0000-000000000402',
  'BP08-TEST-PATROL-SLOT','PATROL','SWPS-POS-PATROL',1,NULL,
  'BP08:TEST:SLOT'
);
RESET ROLE;

-- The privileged fixture assertion is checked before entering the game-command role.
DO $bp08_membership$
BEGIN
  IF (SELECT count(*) FROM sw_police.unit_membership
      WHERE unit_id='SWPS-UNIT-PATROL' AND actual_end_tick IS NULL
        AND personnel_id IN (
          '00000000-0000-0000-0000-000000000101',
          '00000000-0000-0000-0000-000000000102',
          '00000000-0000-0000-0000-000000000103'
        ))<>3 THEN
    RAISE EXCEPTION 'BP08 career-post trigger did not create exactly three effective unit memberships';
  END IF;
END
$bp08_membership$;

-- End-to-end command path: submit, authorise, prove full-shift eligibility, assign,
-- replay idempotently, publish, release, and reassign to a different NPC.
SET ROLE sw_game_command;
DO $bp08_full_shift$
DECLARE
  v_actor uuid := '00000000-0000-0000-0000-000000000101';
  v_actor_authority text := '00000000-0000-0000-0000-000000000301';
  v_person_a uuid := '00000000-0000-0000-0000-000000000102';
  v_person_b uuid := '00000000-0000-0000-0000-000000000103';
  v_player uuid := '00000000-0000-0000-0000-000000000104';
  v_plan uuid := '00000000-0000-0000-0000-000000000401';
  v_shift uuid := '00000000-0000-0000-0000-000000000402';
  v_slot uuid := '00000000-0000-0000-0000-000000000403';
  v_assignment_a uuid;
  v_assignment_replay uuid;
  v_assignment_b uuid;
  v_eligible integer;
  v_message text;
BEGIN
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.unit_command_roles_at_tick(0)
    WHERE unit_id='SWPS-UNIT-PATROL'
      AND substantive_holder_personnel_id=v_actor
      AND substantive_position_appointment_id::text=v_actor_authority
  ) THEN
    RAISE EXCEPTION 'BP08 effective unit command reader did not recognise the NPC supervisor';
  END IF;

  PERFORM sw_police.transition_duty_roster_plan(
    v_plan,'submit',v_actor,v_actor_authority,NULL,
    'Submit the disposable full-shift patrol roster for approval',
    'BP08:TEST:PLAN:SUBMIT','BP08:TEST:PLAN:SUBMIT:IDEMPOTENCY'
  );
  PERFORM sw_police.transition_duty_roster_plan(
    v_plan,'authorise',v_actor,v_actor_authority,'BP08:APPROVAL:ROSTER:TEST',
    'Authorise the disposable full-shift patrol roster',
    'BP08:TEST:PLAN:AUTHORISE','BP08:TEST:PLAN:AUTHORISE:IDEMPOTENCY'
  );

  SELECT count(*) INTO v_eligible
  FROM sw_police.roster_slot_eligibility_at_tick(0) e
  WHERE e.shift_instance_id=v_shift
    AND e.coverage_slot_id=v_slot
    AND e.personnel_id IN (v_person_a,v_person_b)
    AND e.eligibility_state='eligible_for_controlled_assignment_only';
  IF v_eligible<>2 THEN
    RAISE EXCEPTION 'BP08/BP33 did not mark both eligible NPCs fit for the entire shift; found %',v_eligible;
  END IF;

  v_assignment_a:=sw_police.assign_npc_to_roster_slot(
    v_shift,v_slot,v_person_a,v_actor,v_actor_authority,
    'Assign NPC A to the full patrol shift after BP08/BP33 eligibility passed',
    'BP08:TEST:ASSIGN:A','BP08:TEST:ASSIGN:A:IDEMPOTENCY'
  );
  v_assignment_replay:=sw_police.assign_npc_to_roster_slot(
    v_shift,v_slot,v_person_a,v_actor,v_actor_authority,
    'Assign NPC A to the full patrol shift after BP08/BP33 eligibility passed',
    'BP08:TEST:ASSIGN:A','BP08:TEST:ASSIGN:A:IDEMPOTENCY'
  );
  IF v_assignment_a<>v_assignment_replay THEN
    RAISE EXCEPTION 'BP08 roster assignment idempotent replay returned a different assignment';
  END IF;

  PERFORM sw_police.transition_duty_roster_plan(
    v_plan,'publish',v_actor,v_actor_authority,'BP08:APPROVAL:ROSTER:TEST',
    'Publish the fully staffed disposable patrol roster',
    'BP08:TEST:PLAN:PUBLISH','BP08:TEST:PLAN:PUBLISH:IDEMPOTENCY'
  );

  PERFORM sw_police.close_npc_roster_assignment(
    v_assignment_a,'release',v_actor,v_actor_authority,
    'Release NPC A from the patrol slot for an auditable reassignment',
    'BP08:TEST:RELEASE:A','BP08:TEST:RELEASE:A:IDEMPOTENCY'
  );

  v_assignment_b:=sw_police.assign_npc_to_roster_slot(
    v_shift,v_slot,v_person_b,v_actor,v_actor_authority,
    'Reassign the patrol slot to NPC B after releasing NPC A',
    'BP08:TEST:ASSIGN:B','BP08:TEST:ASSIGN:B:IDEMPOTENCY'
  );

  IF v_assignment_a=v_assignment_b THEN
    RAISE EXCEPTION 'BP08 reassignment reused the released assignment identity';
  END IF;
  IF (SELECT count(*) FROM sw_police.duty_roster_assignment
      WHERE coverage_slot_id=v_slot AND assignment_state='assigned')<>1
     OR (SELECT count(*) FROM sw_police.duty_roster_assignment
         WHERE coverage_slot_id=v_slot AND assignment_state='released')<>1
     OR NOT EXISTS(
       SELECT 1 FROM sw_police.duty_roster_assignment
       WHERE roster_assignment_id=v_assignment_b AND personnel_id=v_person_b
         AND assignment_state='assigned'
     ) THEN
    RAISE EXCEPTION 'BP08 assignment/release/reassignment history is not one-active-owner and one-released-owner';
  END IF;

  BEGIN
    PERFORM sw_police.assign_npc_to_roster_slot(
      v_shift,v_slot,v_player,v_actor,v_actor_authority,
      'This player-bound identity must never be rostered as an NPC',
      'BP08:TEST:ASSIGN:PLAYER','BP08:TEST:ASSIGN:PLAYER:IDEMPOTENCY'
    );
    RAISE EXCEPTION 'BP08 accepted a player-bound identity as an NPC';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message=MESSAGE_TEXT;
    IF v_message='BP08 accepted a player-bound identity as an NPC'
       OR v_message NOT LIKE '%active NPC career holders%' THEN
      RAISE;
    END IF;
  END;

  IF EXISTS(
    SELECT 1 FROM sw_police.duty_roster_assignment
    WHERE personnel_id=v_player
  ) THEN
    RAISE EXCEPTION 'player-bound person was written into BP08 roster history';
  END IF;
END
$bp08_full_shift$;
RESET ROLE;

-- Read-only postconditions: one published shift, one active NPC assignment and a retained release record.
DO $bp08_postconditions$
BEGIN
  IF (SELECT lifecycle_state FROM sw_police.duty_roster_plan
      WHERE roster_plan_id='00000000-0000-0000-0000-000000000401')<>'published' THEN
    RAISE EXCEPTION 'BP08 roster plan did not reach published state';
  END IF;
  IF (SELECT count(*) FROM sw_police.duty_roster_plan_event
      WHERE roster_plan_id='00000000-0000-0000-0000-000000000401')<3 THEN
    RAISE EXCEPTION 'BP08 plan transition history is incomplete';
  END IF;
  IF NOT sw_auth.is_player_person_bound(9004) THEN
    RAISE EXCEPTION 'BP42 player-binding predicate did not identify the test player';
  END IF;
END
$bp08_postconditions$;

-- All owner-contract fixtures are transactional and must not leak into the integrated opening establishment.
ROLLBACK;

-- BP33 employment, leave, attendance and work/rest acceptance.
INSERT INTO sw_people.person(person_id) VALUES(1001);
INSERT INTO sw_property.business(business_id) VALUES('BUS-001');
INSERT INTO sw_property.establishment(establishment_id,business_id) VALUES('EST-001','BUS-001');

SET ROLE sw_hr_owner;
INSERT INTO sw_hr.employment(
  employment_id,person_id,employer_business_id,establishment_id,role_title,
  employment_status,effective_from_tick,recorded_tick,source_ref,actor_ref,
  evidence_class,idempotency_key
) VALUES(
  'EMP-001',1001,'BUS-001','EST-001','Operations Coordinator',
  'active',0,0,'BP33:EMPLOYMENT:SOURCE:001','npc:hr',
  'generated_fictional_canon','BP33:EMPLOYMENT:IDEMPOTENCY:001'
);
RESET ROLE;

SET ROLE sw_game_command;
SELECT sw_hr.record_leave_decision(
  'BP33:LEAVE:001','EMP-001','annual','approved',1,5,1001,
  'BP33:AUTH:LEAVE','BP33:POLICY:ANNUAL',
  'Approved annual leave for BP33 disposable acceptance.',
  'BP33:LEAVE:SOURCE:001','BP33:LEAVE:IDEMPOTENCY:001'
);
SELECT sw_hr.cancel_approved_leave(
  'BP33:LEAVE:001',2,1001,'BP33:AUTH:CANCEL',
  'Leave cancelled in the BP33 disposable acceptance.',
  'BP33:LEAVE-CANCEL:SOURCE:001','BP33:LEAVE-CANCEL:IDEMPOTENCY:001'
);
SELECT sw_hr.record_actual_attendance(
  'BP33:ATTENDANCE:001','EMP-001','BP08:SHIFT:TEST',
  'present','verified',0,0,1001,
  'BP33:ATTENDANCE:SOURCE:001',
  'Verified attendance for BP33 disposable acceptance.',
  'BP33:ATTENDANCE:IDEMPOTENCY:001'
);
SELECT sw_hr.record_work_rest_policy_version(
  'BP33:WORK-REST:TEST',1,'approved',0,NULL,
  12,2,24,16,1001,'BP33:AUTH:WORK-REST','BP33:APPROVAL:WORK-REST',
  'Approved test work/rest policy for BP33 disposable acceptance.',
  'BP33:WORK-REST:SOURCE:001','BP33:WORK-REST:IDEMPOTENCY:001'
);
RESET ROLE;

DO $bp33_readers$
BEGIN
  IF (SELECT count(*) FROM sw_hr.approved_leave_at_tick(1))<>1 THEN
    RAISE EXCEPTION 'approved leave was not visible before cancellation';
  END IF;
  IF (SELECT count(*) FROM sw_hr.approved_leave_at_tick(3))<>0 THEN
    RAISE EXCEPTION 'cancelled leave remained effective after its cancellation tick';
  END IF;
  IF (SELECT count(*) FROM sw_hr.actual_attendance_reference WHERE employment_id='EMP-001')<>1 THEN
    RAISE EXCEPTION 'actual attendance reference projection is incomplete';
  END IF;
  IF (SELECT count(*) FROM sw_hr.work_rest_policy_version WHERE policy_ref='BP33:WORK-REST:TEST')<>1 THEN
    RAISE EXCEPTION 'versioned work/rest policy was not recorded';
  END IF;
  IF (SELECT count(*) FROM sw_hr.employment_event WHERE employment_id='EMP-001')<>1 THEN
    RAISE EXCEPTION 'employment start event was not recorded exactly once';
  END IF;
  IF has_table_privilege('sw_game_command','sw_hr.employment','INSERT')
     OR has_table_privilege('sw_game_command','sw_hr.employment','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_hr.employment','INSERT') THEN
    RAISE EXCEPTION 'game roles have direct employment mutation privileges';
  END IF;
  IF NOT has_table_privilege('sw_police_owner','sw_hr.employment','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_hr.leave_decision','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_hr.actual_attendance_reference','SELECT')
     OR NOT has_function_privilege('sw_police_owner','sw_hr.employment_availability_at_tick(bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP08 HR reader contract is incomplete';
  END IF;
  IF has_table_privilege('sw_police_owner','sw_hr.employment','INSERT')
     OR has_table_privilege('sw_police_owner','sw_hr.employment','UPDATE') THEN
    RAISE EXCEPTION 'BP08 received HR write privileges';
  END IF;
END
$bp33_readers$;

SET ROLE sw_hr_owner;
SELECT * FROM sw_hr.end_employment(
  'EMP-001',10,0,'npc:hr','BP33:EMPLOYMENT-END:SOURCE:001','BP33:EMPLOYMENT-END:IDEMPOTENCY:001'
);
DO $bp33_immutability$
DECLARE v_failed boolean:=false;
BEGIN
  BEGIN
    UPDATE sw_hr.employment_event SET actor_ref='tampered' WHERE employment_id='EMP-001';
  EXCEPTION WHEN OTHERS THEN v_failed:=true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'employment event history accepted mutation'; END IF;
  v_failed:=false;
  BEGIN
    EXECUTE 'TRUNCATE sw_hr.employment_event';
  EXCEPTION WHEN OTHERS THEN v_failed:=true;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'employment event history accepted truncation'; END IF;
  IF (SELECT count(*) FROM sw_hr.employment_event WHERE employment_id='EMP-001')<>2 THEN
    RAISE EXCEPTION 'employment start/end history did not preserve exactly two events';
  END IF;
END
$bp33_immutability$;
RESET ROLE;


-- BP33-owned read-only employment/availability interfaces consumed by BP08.
BEGIN;
SET LOCAL ROLE sw_hr_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_owner') IS NULL
     OR to_regclass('sw_hr.employment') IS NULL
     OR to_regclass('sw_hr.leave_decision') IS NULL
     OR to_regclass('sw_hr.leave_cancellation_event') IS NULL
     OR to_regclass('sw_hr.actual_attendance_reference') IS NULL
     OR to_regclass('sw_hr.work_rest_policy_version') IS NULL
     OR to_regclass('sw_hr.work_rest_policy_event') IS NULL
     OR to_regprocedure('sw_hr.employment_availability_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 requires the complete BP33 employment, leave, attendance and work/rest reader contract';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_hr TO sw_police_owner;
GRANT SELECT ON TABLE
  sw_hr.employment,sw_hr.employment_event,sw_hr.leave_decision,
  sw_hr.leave_cancellation_event,sw_hr.actual_attendance_reference,
  sw_hr.work_rest_policy_version,sw_hr.work_rest_policy_event
TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_hr.employment_availability_at_tick(bigint)
  TO sw_police_owner;
GRANT EXECUTE ON FUNCTION sw_hr.approved_leave_at_tick(bigint)
  TO sw_police_owner;
RESET ROLE;
COMMIT;

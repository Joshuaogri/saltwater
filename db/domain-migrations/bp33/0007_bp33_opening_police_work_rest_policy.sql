-- Chief-approved opening work/rest policy for the first police duty shift.
-- Eight-hour shift, eleven-hour minimum inter-shift rest, and 48-hour weekly
-- average expressed as 96 hours in a fourteen-day rolling window.
BEGIN;
SET LOCAL ROLE sw_hr_owner;

CREATE FUNCTION sw_hr.materialise_opening_police_work_rest_policy(
  p_chief_personnel_id uuid,p_reason text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_hr,sw_police,sw_people,sw_runtime,sw_auth
AS $bp33_opening_work_rest$
DECLARE
  v_tick bigint;
  v_person_id integer;
  v_term_id uuid;
  v_policy_id uuid;
BEGIN
  IF p_chief_personnel_id IS NULL
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'opening work/rest policy requires the initial Chief and reason';
  END IF;
  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening work/rest policy is limited to tick zero';
  END IF;

  SELECT p.person_id,t.term_id INTO STRICT v_person_id,v_term_id
  FROM sw_police.chief_term t
  JOIN sw_police.personnel p ON p.personnel_id=t.personnel_id
  JOIN sw_police.career_post_appointment a
    ON a.position_appointment_id=t.position_appointment_id
   AND a.personnel_id=t.personnel_id
   AND a.appointment_type='substantive'
   AND a.effective_from_tick<=0
   AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
  JOIN sw_police.career_episode ce
    ON ce.career_id=a.career_id AND ce.personnel_id=a.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  WHERE t.personnel_id=p_chief_personnel_id
    AND t.term_number=1 AND t.starts_at_tick=0
    AND t.renewal_of_term_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM sw_police.chief_term_event e
      WHERE e.term_id=t.term_id
        AND e.event_kind IN ('term_ended_retirement','term_ended_terminal'))
    AND NOT sw_auth.is_player_person_bound(p.person_id);

  IF NOT EXISTS(
    SELECT 1 FROM sw_hr.employment e
    WHERE e.person_id=v_person_id
      AND e.employer_organisation_id='SWPS-DEP-001'
      AND e.employment_status='active'
      AND e.effective_from_tick=0
  ) THEN
    RAISE EXCEPTION 'Chief must have the active opening police employment record before approving work/rest policy';
  END IF;

  v_policy_id:=sw_hr.record_work_rest_policy_version(
    'SWPS-POLICE-OPENING-8H',
    1,
    'approved',
    0,
    NULL,
    480,
    660,
    20160,
    5760,
    v_person_id,
    'BP05:CHIEF:OPENING:WORK-REST:'||v_term_id::text,
    'BP05:CHIEF:OPENING:WORK-REST:'||v_term_id::text,
    p_reason,
    'BP08:OPENING:WORK-REST:'||v_term_id::text,
    'BP08:OPENING:WORK-REST:V1'
  );

  IF NOT EXISTS(
    SELECT 1 FROM sw_hr.work_rest_policy_version w
    WHERE w.work_rest_policy_id=v_policy_id
      AND w.policy_ref='SWPS-POLICE-OPENING-8H'
      AND w.policy_version=1
      AND w.lifecycle_state='approved'
      AND w.effective_from_tick=0
      AND w.effective_to_tick IS NULL
      AND w.maximum_consecutive_work_ticks=480
      AND w.minimum_rest_between_shifts_ticks=660
      AND w.rolling_window_ticks=20160
      AND w.maximum_work_in_rolling_window_ticks=5760
      AND w.approved_by_person_id=v_person_id
  ) THEN
    RAISE EXCEPTION 'BP33 opening police work/rest policy did not persist with the approved thresholds';
  END IF;
  RETURN 'SWPS-POLICE-OPENING-8H';
END
$bp33_opening_work_rest$;

REVOKE ALL ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_hr.materialise_opening_police_work_rest_policy(uuid,text) IS
 'Chief-approved tick-zero opening police work/rest baseline: maximum eight consecutive hours, eleven hours minimum inter-shift rest, and 96 hours maximum per fourteen-day rolling window. This is a fictional operational standard, not a claim about statutory law.';

COMMIT;

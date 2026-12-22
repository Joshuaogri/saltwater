-- NPC Director creates one opening eight-hour roster plan for each active unit.
-- Slots are derived only from actually staffed substantive posts in that unit.
BEGIN;

CREATE FUNCTION sw_police.create_bp08_opening_roster_plan(
  p_unit_id text,p_actor_personnel_id uuid,p_authority_ref text,
  p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr,sw_runtime,sw_player
AS $bp08_opening_roster$
DECLARE
  v_tick bigint;
  v_plan_id uuid;
  v_existing sw_police.duty_roster_plan%ROWTYPE;
  v_shift_id uuid;
  v_slots integer;
  v_required integer;
BEGIN
  IF length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_actor_personnel_id IS NULL
     OR p_authority_ref<>'BP08-OPENING:'||p_unit_id||':roster_submit'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
     OR p_source_ref<>'BP08:OPENING:ROSTER:'||p_unit_id
     OR p_idempotency_key<>'BP08:OPENING:ROSTER:'||p_unit_id THEN
    RAISE EXCEPTION 'opening roster plan requires exact unit-scoped submit delegation and complete provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening roster plans can only be created at tick zero';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.unit_profile u
    WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active'
  ) THEN
    RAISE EXCEPTION 'opening roster plan requires an active canonical unit';
  END IF;
  IF NOT sw_police.bp08_opening_command_authority_at_tick(
    p_unit_id,p_actor_personnel_id,'roster_submit',0::bigint
  ) THEN
    RAISE EXCEPTION 'NPC Director actor lacks the approved unit-scoped roster-submit delegation';
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_player.identity_binding b
    JOIN sw_police.personnel p ON p.person_id=b.person_id
    WHERE p.personnel_id=p_actor_personnel_id
  ) THEN
    RAISE EXCEPTION 'opening roster delegate must remain an NPC';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_hr.work_rest_policy_version w
    WHERE w.policy_ref='SWPS-POLICE-OPENING-8H'
      AND w.policy_version=1 AND w.lifecycle_state='approved'
      AND w.effective_from_tick=0
      AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=480)
  ) THEN
    RAISE EXCEPTION 'approved BP33 opening eight-hour work/rest policy is required';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.duty_roster_plan
  WHERE plan_ref='BP08-OPENING-'||p_unit_id||'-V1'
     OR source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.plan_ref<>'BP08-OPENING-'||p_unit_id||'-V1'
       OR v_existing.effective_from_tick<>0
       OR v_existing.effective_to_tick<>480
       OR v_existing.work_rest_policy_ref<>'SWPS-POLICE-OPENING-8H'
       OR v_existing.work_rest_policy_version<>1
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'opening roster plan idempotency reference conflicts with an existing plan';
    END IF;
    RETURN v_existing.roster_plan_id;
  END IF;

  INSERT INTO sw_police.duty_roster_plan(
    plan_ref,unit_id,plan_version,lifecycle_state,effective_from_tick,
    effective_to_tick,policy_ref,approval_ref,source_ref,
    work_rest_policy_ref,work_rest_policy_version
  ) VALUES (
    'BP08-OPENING-'||p_unit_id||'-V1',p_unit_id,1,'draft',0,480,
    'BP08:OPENING:STAFFED-POSTS:8H',NULL,p_source_ref,
    'SWPS-POLICE-OPENING-8H',1
  ) RETURNING roster_plan_id INTO v_plan_id;

  INSERT INTO sw_police.duty_shift_instance(
    roster_plan_id,shift_ref,unit_id,start_tick,end_tick,shift_state,
    calendar_occurrence_ref,source_ref
  ) VALUES (
    v_plan_id,'BP08-OPENING-'||p_unit_id||'-SHIFT-001',p_unit_id,0,480,'planned',
    'BP37:OPENING-DAY-001:SHIFT-00-08',p_source_ref||':shift'
  ) RETURNING shift_instance_id INTO v_shift_id;

  INSERT INTO sw_police.duty_roster_coverage_slot(
    shift_instance_id,slot_ref,duty_function_code,position_id,required_count,
    capability_code,source_ref
  )
  SELECT v_shift_id,
         'BP08-OPENING-'||p_unit_id||':'||position.position_id,
         position.position_code,
         position.position_id,
         count(DISTINCT post.post_id)::smallint,
         NULL,
         p_source_ref||':slot:'||position.position_id
  FROM sw_police.authorised_post post
  JOIN sw_police.position_definition position ON position.position_id=post.position_id
  JOIN sw_police.career_post_appointment appointment
    ON appointment.post_id=post.post_id
   AND appointment.appointment_type='substantive'
   AND appointment.effective_from_tick<=0
   AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=0)
  JOIN sw_police.career_episode career
    ON career.career_id=appointment.career_id
   AND career.personnel_id=appointment.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  JOIN sw_police.unit_membership membership
    ON membership.personnel_id=appointment.personnel_id
   AND membership.unit_id=p_unit_id
   AND membership.effective_from_tick<=0
   AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=0)
   AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>0)
  JOIN sw_police.personnel person
    ON person.personnel_id=appointment.personnel_id
   AND person.service_status='active'
  JOIN LATERAL sw_police.personnel_service_at_tick(person.personnel_id,0::bigint) service
    ON service.service_state='active'
  JOIN sw_hr.employment employment
    ON employment.employment_id='SWPS-EMP-OPENING-'||person.personnel_id::text
   AND employment.employment_status='active'
   AND employment.effective_from_tick=0
  WHERE sw_police.authorised_post_component_owner_at(post.post_id,0::bigint)=p_unit_id
  GROUP BY position.position_id,position.position_code
  ORDER BY position.position_code,position.position_id;

  GET DIAGNOSTICS v_slots=ROW_COUNT;
  SELECT COALESCE(sum(required_count),0)::integer INTO v_required
  FROM sw_police.duty_roster_coverage_slot
  WHERE shift_instance_id=v_shift_id;
  IF v_slots=0 OR v_required=0 THEN
    RAISE EXCEPTION 'active unit % has no verified staffed posts from which to create an opening roster',p_unit_id;
  END IF;

  RETURN v_plan_id;
END
$bp08_opening_roster$;

REVOKE ALL ON FUNCTION sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,text,text) IS
 'Idempotent tick-zero NPC Director opening roster planner. Creates one BP37-referenced eight-hour shift per active unit and coverage slots only for actually staffed substantive posts. Requires the unit-scoped roster-submit delegation and approved BP33 work/rest policy; creates no personnel, appointments or qualifications.';

COMMIT;

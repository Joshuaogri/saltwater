-- BP08 opening roster-plan initialiser from actually staffed substantive NPC posts.
-- BP08 reads BP33 employment/work-rest facts and never writes HR-owned records.
BEGIN;

CREATE FUNCTION sw_police.create_bp08_opening_roster_plan(
  p_unit_id text,p_actor_personnel_id uuid,p_authority_ref text,
  p_work_rest_policy_ref text,p_work_rest_policy_version integer,
  p_source_ref text,p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_hr,sw_runtime,sw_auth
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
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_work_rest_policy_ref,''))) NOT BETWEEN 1 AND 120
     OR p_work_rest_policy_version IS NULL OR p_work_rest_policy_version<1
     OR p_source_ref IS DISTINCT FROM 'BP08:OPENING:ROSTER:'||p_unit_id
     OR p_idempotency_key IS DISTINCT FROM 'BP08:OPENING:ROSTER:'||p_unit_id THEN
    RAISE EXCEPTION 'opening roster plan requires a unit-scoped substantive command appointment, approved HR policy and exact idempotency provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND (
    (state=2 AND player_present AND NOT bootstrap_open)
    OR (state=0 AND NOT player_present AND NOT bootstrap_open AND world_tick=0)
  )
  FOR UPDATE;
  IF v_tick<>0 THEN
    RAISE EXCEPTION 'opening roster plans can only be created at tick zero';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_profile u
    WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active'
  ) THEN
    RAISE EXCEPTION 'opening roster plan requires an active canonical unit';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_command_roles_at_tick(0) command_role
    WHERE command_role.unit_id=p_unit_id
      AND command_role.substantive_holder_personnel_id=p_actor_personnel_id
      AND command_role.substantive_position_appointment_id::text=p_authority_ref
  ) THEN
    RAISE EXCEPTION 'opening roster actor must hold the unit substantive command appointment';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.personnel p
    WHERE p.personnel_id=p_actor_personnel_id
      AND sw_auth.is_player_person_bound(p.person_id)
  ) THEN
    RAISE EXCEPTION 'opening roster command actor must remain an NPC';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_hr.work_rest_policy_version w
    WHERE w.policy_ref=p_work_rest_policy_ref
      AND w.policy_version=p_work_rest_policy_version
      AND w.lifecycle_state='approved'
      AND w.effective_from_tick<=0
      AND (w.effective_to_tick IS NULL OR w.effective_to_tick>=480)
  ) THEN
    RAISE EXCEPTION 'approved BP33 work/rest policy must cover the complete opening shift';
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
       OR v_existing.approval_ref<>p_authority_ref
       OR v_existing.work_rest_policy_ref<>p_work_rest_policy_ref
       OR v_existing.work_rest_policy_version<>p_work_rest_policy_version
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'opening roster plan idempotency reference conflicts with a different plan';
    END IF;
    RETURN v_existing.roster_plan_id;
  END IF;

  INSERT INTO sw_police.duty_roster_plan(
    plan_ref,unit_id,plan_version,lifecycle_state,effective_from_tick,
    effective_to_tick,policy_ref,approval_ref,source_ref,
    work_rest_policy_ref,work_rest_policy_version
  ) VALUES (
    'BP08-OPENING-'||p_unit_id||'-V1',p_unit_id,1,'draft',0,480,
    'BP08:OPENING:STAFFED-POSTS:8H',p_authority_ref,p_source_ref,
    p_work_rest_policy_ref,p_work_rest_policy_version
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
  SELECT
    v_shift_id,
    'BP08-OPENING-'||p_unit_id||':'||position.position_id,
    COALESCE(position.position_code,position.position_id),
    position.position_id,
    count(DISTINCT post.post_id)::smallint,
    NULL,
    p_source_ref||':slot:'||position.position_id
  FROM sw_police.authorised_post post
  JOIN sw_police.position_definition position
    ON position.position_id=post.position_id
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
  JOIN sw_police.personnel person
    ON person.personnel_id=appointment.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  JOIN LATERAL sw_police.personnel_service_at_tick(person.personnel_id,0::bigint) service
    ON service.service_state='active'
  JOIN sw_police.unit_membership membership
    ON membership.personnel_id=appointment.personnel_id
   AND membership.unit_id=p_unit_id
   AND membership.membership_type='primary'
   AND membership.effective_from_tick<=0
   AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=0)
   AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>0)
  JOIN sw_hr.employment employment
    ON employment.person_id=person.person_id
   AND employment.employer_organisation_id='SWPS-DEP-001'
   AND employment.employment_status='active'
   AND employment.effective_from_tick<=0
   AND (employment.effective_to_tick IS NULL OR employment.effective_to_tick>=0)
  WHERE sw_police.authorised_post_component_owner_at(post.post_id,0::bigint)=p_unit_id
  GROUP BY position.position_id,position.position_code
  ORDER BY position.position_code,position.position_id;

  GET DIAGNOSTICS v_slots=ROW_COUNT;
  SELECT COALESCE(sum(required_count),0)::integer INTO v_required
  FROM sw_police.duty_roster_coverage_slot
  WHERE shift_instance_id=v_shift_id;

  IF v_slots=0 OR v_required=0 THEN
    RAISE EXCEPTION 'active unit % has no verified staffed substantive posts from which to create an opening roster',p_unit_id;
  END IF;

  RETURN v_plan_id;
END
$bp08_opening_roster$;

REVOKE ALL ON FUNCTION sw_police.create_bp08_opening_roster_plan(
  text,uuid,text,text,integer,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.create_bp08_opening_roster_plan(
  text,uuid,text,text,integer,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.create_bp08_opening_roster_plan(
  text,uuid,text,text,integer,text,text
) IS 'Idempotent tick-zero BP08 roster-plan initialiser. Uses only active substantive NPC command authority, BP06 service, BP07 post appointments, BP08 memberships and BP33 employment/work-rest facts. Creates one eight-hour shift and coverage slots only for actually staffed posts; creates no personnel, appointments, qualifications or HR records.';

COMMIT;

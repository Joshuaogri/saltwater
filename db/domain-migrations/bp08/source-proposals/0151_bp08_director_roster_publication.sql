-- BP08 one-call roster publication for the autonomous Simulation Director.
-- Sequence: submit, authorise, assign eligible NPCs to every slot, then publish.
-- An incomplete roster keeps its authorised state and completed assignments so the
-- same idempotent operation can resume on the next BP37 tick.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.publish_duty_roster_plan_automatically(
 p_roster_plan_id uuid,
 p_actor_personnel_id uuid,
 p_authority_ref text,
 p_source_ref text,
 p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $bp08_director_roster$
DECLARE
 v_result uuid;
 v_tick bigint;
 v_plan sw_police.duty_roster_plan%ROWTYPE;
 v_slot record;
 v_personnel_id uuid;
 v_assigned_count integer;
 v_assignment_id uuid;
BEGIN
 IF p_roster_plan_id IS NULL OR p_actor_personnel_id IS NULL
 OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 120
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 80 THEN
   RAISE EXCEPTION 'BP08 Director roster publication requires plan, active NPC command authority and stable source/idempotency references';
 END IF;

 SELECT world_tick INTO STRICT v_tick
 FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present;

 SELECT * INTO STRICT v_plan
 FROM sw_police.duty_roster_plan
 WHERE roster_plan_id=p_roster_plan_id;

 IF v_plan.lifecycle_state='published' THEN
   RETURN p_roster_plan_id;
 ELSIF v_plan.lifecycle_state='draft' THEN
   PERFORM sw_police.transition_duty_roster_plan(
     p_roster_plan_id,'submit',p_actor_personnel_id,p_authority_ref,NULL,
     'Director-managed NPC roster publication',p_source_ref||':submit',p_idempotency_key||':submit'
   );
   v_plan.lifecycle_state:='awaiting_authorisation';
 END IF;

 IF v_plan.lifecycle_state='awaiting_authorisation' THEN
   PERFORM sw_police.transition_duty_roster_plan(
     p_roster_plan_id,'authorise',p_actor_personnel_id,p_authority_ref,'BP08:DIRECTOR_AUTO',
     'Director automatic authorisation under approved BP33 work/rest policy',
     p_source_ref||':authorise',p_idempotency_key||':authorise'
   );
   v_plan.lifecycle_state:='authorised';
 END IF;

 IF v_plan.lifecycle_state<>'authorised' THEN
   RAISE EXCEPTION 'BP08 Director can only progress draft, submitted or authorised roster plans';
 END IF;

 FOR v_slot IN
   SELECT s.shift_instance_id,s.start_tick,s.end_tick,c.coverage_slot_id,c.required_count
   FROM sw_police.duty_shift_instance s
   JOIN sw_police.duty_roster_coverage_slot c USING(shift_instance_id)
   WHERE s.roster_plan_id=p_roster_plan_id
   ORDER BY s.start_tick,c.coverage_slot_id
 LOOP
   SELECT count(*) INTO v_assigned_count
   FROM sw_police.duty_roster_assignment a
   WHERE a.shift_instance_id=v_slot.shift_instance_id
     AND a.coverage_slot_id=v_slot.coverage_slot_id
     AND a.assignment_state='assigned'
     AND a.effective_from_tick<=v_slot.start_tick
     AND a.effective_to_tick>=v_slot.end_tick;

   IF v_assigned_count>v_slot.required_count THEN
     RAISE EXCEPTION 'BP08 roster slot has more active assignments than its required capacity';
   END IF;

   WHILE v_assigned_count<v_slot.required_count LOOP
     SELECT c.personnel_id INTO v_personnel_id
     FROM sw_police.roster_slot_npc_candidates_at_tick(v_tick) c
     JOIN sw_police.roster_slot_eligibility_at_tick(v_tick) e
       ON e.shift_instance_id=c.shift_instance_id
      AND e.coverage_slot_id=c.coverage_slot_id
      AND e.personnel_id=c.personnel_id
     WHERE c.shift_instance_id=v_slot.shift_instance_id
       AND c.coverage_slot_id=v_slot.coverage_slot_id
       AND e.eligibility_state='eligible_for_controlled_assignment_only'
       AND EXISTS (
         SELECT 1 FROM sw_police.personnel candidate_personnel
         JOIN sw_police.career_episode candidate_career
           ON candidate_career.personnel_id=candidate_personnel.personnel_id
          AND candidate_career.player_id IS NULL
          AND candidate_career.career_status='active'
         WHERE candidate_personnel.personnel_id=c.personnel_id
           AND candidate_personnel.service_status='active'
       )
       AND NOT EXISTS (
         SELECT 1 FROM sw_police.personnel candidate_personnel
         JOIN sw_player.identity_binding player_binding
           ON player_binding.person_id=candidate_personnel.person_id
         WHERE candidate_personnel.personnel_id=c.personnel_id
       )
       AND NOT EXISTS (
         SELECT 1 FROM sw_police.duty_roster_assignment a
         JOIN sw_police.duty_shift_instance other_shift
           ON other_shift.shift_instance_id=a.shift_instance_id
         WHERE a.personnel_id=c.personnel_id
           AND a.assignment_state='assigned'
           AND a.effective_from_tick<v_slot.end_tick
           AND a.effective_to_tick>v_slot.start_tick
       )
     ORDER BY c.rank_order,c.personnel_id
     LIMIT 1;

     IF v_personnel_id IS NULL THEN
       -- Preserve successful work already committed in this transaction. The
       -- recurring Director schedule retries the remaining coverage next tick.
       RETURN NULL;
     END IF;

     v_assignment_id:=sw_police.assign_npc_to_roster_slot(
       v_slot.shift_instance_id,v_slot.coverage_slot_id,v_personnel_id,
       p_actor_personnel_id,p_authority_ref,
       'Director allocation to an eligible BP08 roster coverage slot',
       p_source_ref||':slot:'||v_slot.coverage_slot_id::text||':person:'||v_personnel_id::text,
       p_idempotency_key||':slot:'||v_slot.coverage_slot_id::text||':person:'||v_personnel_id::text
     );
     v_assigned_count:=v_assigned_count+1;
   END LOOP;
 END LOOP;

 IF EXISTS(
   SELECT 1 FROM sw_police.duty_shift_instance s
   WHERE s.roster_plan_id=p_roster_plan_id
     AND NOT EXISTS(
       SELECT 1 FROM sw_police.duty_roster_coverage_slot c
       WHERE c.shift_instance_id=s.shift_instance_id
     )
 ) THEN
   RAISE EXCEPTION 'every published BP08 shift must define at least one coverage slot';
 END IF;

 SELECT sw_police.transition_duty_roster_plan(
   p_roster_plan_id,'publish',p_actor_personnel_id,p_authority_ref,NULL,
   'Director-managed NPC roster publication after complete eligible slot allocation',
   p_source_ref||':publish',p_idempotency_key||':publish'
 ) INTO v_result;
 RETURN v_result;
END
$bp08_director_roster$;

REVOKE ALL ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.publish_duty_roster_plan_automatically(uuid,uuid,text,text,text) IS
 'Resumable BP08 Director workflow: submit and authorise using effective NPC unit command authority and approved BP33 policy; assign full-shift eligible NPCs to every required slot; publish only when every slot is fully staffed and eligibility still passes. Returns NULL when candidates are temporarily insufficient, preserving prior assignments for the next tick. All assignments are NPC-only, audited and idempotent.';

COMMIT;

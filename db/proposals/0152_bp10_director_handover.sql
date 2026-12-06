-- BP10 Director-managed handover: select active NPC crew automatically, then reuse
-- the authoritative two-sided handover writer and its existing integrity checks.
BEGIN;

CREATE FUNCTION sw_police.handover_field_activity_automatically(
 p_field_activity_id uuid,
 p_receiving_deployment_id uuid,
 p_reason text,
 p_source_ref text,
 p_idempotency_key text,
 p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,field_activity_id uuid,status text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10_director_handover$
DECLARE
 v_source_deployment_id uuid;
 v_releasing_actor_ref text;
 v_accepting_actor_ref text;
 v_existing sw_police.field_activity_handover%ROWTYPE;
 v_handover_id uuid;
BEGIN
 IF p_field_activity_id IS NULL OR p_receiving_deployment_id IS NULL
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
   RAISE EXCEPTION 'Director handover requires activity, receiving deployment, reason, source and idempotency references';
 END IF;

 -- Resolve exact replays before selecting current crew. The canonical writer
 -- validates the complete original payload and returns the original event.
 SELECT * INTO v_existing FROM sw_police.field_activity_handover
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
   RETURN QUERY SELECT * FROM sw_police.accept_field_activity_handover(
     p_field_activity_id,p_receiving_deployment_id,
     v_existing.releasing_actor_ref,v_existing.accepting_actor_ref,
     p_reason,p_source_ref,p_idempotency_key,p_effective_tick
   );
   RETURN;
 END IF;

 SELECT fa.deployment_id INTO STRICT v_source_deployment_id
 FROM sw_police.field_activity fa
 WHERE fa.field_activity_id=p_field_activity_id AND fa.status='on_scene';

 SELECT 'officer-person:'||p.person_id::text INTO v_releasing_actor_ref
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m USING(membership_id)
 JOIN sw_police.personnel_service_current p USING(personnel_id)
 WHERE dm.deployment_id=v_source_deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary')
 ORDER BY p.person_id LIMIT 1;

 SELECT 'officer-person:'||p.person_id::text INTO v_accepting_actor_ref
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m USING(membership_id)
 JOIN sw_police.personnel_service_current p USING(personnel_id)
 WHERE dm.deployment_id=p_receiving_deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary')
 AND 'officer-person:'||p.person_id::text IS DISTINCT FROM v_releasing_actor_ref
 ORDER BY p.person_id LIMIT 1;

 IF v_releasing_actor_ref IS NULL OR v_accepting_actor_ref IS NULL THEN
   RAISE EXCEPTION 'Director cannot hand over until distinct active NPC crew members are available on both deployments';
 END IF;

 -- Use the same offer/recipient-acceptance workflow as every other handover.
 -- The Director selects eligible NPCs; the receiving NPC still explicitly accepts.
 SELECT offered.handover_id INTO v_handover_id
 FROM sw_police.offer_field_activity_handover(
   gen_random_uuid(),p_field_activity_id,p_receiving_deployment_id,
   v_releasing_actor_ref,v_accepting_actor_ref,p_reason,p_source_ref,
   left(p_idempotency_key,108)||':offer',p_effective_tick
 ) offered;
 RETURN QUERY
 SELECT v_handover_id,p_field_activity_id,resolved.field_activity_status,
        resolved.event_id
 FROM sw_police.resolve_field_activity_handover(
   v_handover_id,'accepted',v_accepting_actor_ref,p_reason,p_source_ref,
   left(p_idempotency_key,108)||':accept',p_effective_tick
 ) resolved;
END
$bp10_director_handover$;

REVOKE ALL ON FUNCTION sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint)
 TO sw_game_command;

COMMENT ON FUNCTION sw_police.handover_field_activity_automatically(uuid,uuid,text,text,text,bigint) IS
 'Single-call Director handover for NPC deployments. Selects distinct active crew members from both deployments and delegates to the existing authoritative BP10 writer, preserving task/type, simulation clock, idempotency and deployment-integrity checks.';

COMMIT;

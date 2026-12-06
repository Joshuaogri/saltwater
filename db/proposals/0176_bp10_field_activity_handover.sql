-- BP10 explicit offer/accept/decline handover for active field activities.
-- Responsibility remains with the outgoing activity until acceptance.
-- BP08 owns deployment membership; BP11/BP12 retain their task/incident ownership.
-- Proposal only: not applied to Neon; acceptance tests are deferred.
BEGIN;

CREATE TABLE sw_police.field_activity_handover_offer (
  handover_id uuid PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  receiving_deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  offered_by_actor_ref text NOT NULL CHECK(offered_by_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  receiving_actor_ref text NOT NULL CHECK(receiving_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  handover_state text NOT NULL CHECK(handover_state IN ('offered','accepted','declined','withdrawn')),
  offered_tick bigint NOT NULL CHECK(offered_tick>=0),
  resolved_tick bigint,
  offer_reason text NOT NULL CHECK(length(btrim(offer_reason)) BETWEEN 10 AND 1000),
  resolution_reason text,
  resolution_actor_ref text,
  resolution_source_ref text,
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  offer_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  resolution_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  resolution_idempotency_key text UNIQUE,
  CHECK((handover_state='offered' AND resolved_tick IS NULL AND resolution_event_id IS NULL)
     OR (handover_state<>'offered' AND resolved_tick IS NOT NULL AND resolution_event_id IS NOT NULL)),
  CHECK(resolved_tick IS NULL OR resolved_tick>=offered_tick)
);
CREATE UNIQUE INDEX field_activity_one_pending_handover
 ON sw_police.field_activity_handover_offer(field_activity_id)
 WHERE handover_state='offered';
CREATE INDEX field_activity_handover_recipient_idx
 ON sw_police.field_activity_handover_offer(receiving_actor_ref,handover_state,offered_tick);

-- Extend the existing BP10 activity chronology for the explicit handover terminal state.
ALTER TABLE sw_police.field_activity_event
 DROP CONSTRAINT field_activity_event_event_kind_check;
ALTER TABLE sw_police.field_activity_event
 ADD CONSTRAINT field_activity_event_event_kind_check
 CHECK(event_kind IN ('started','arrived','completed','cancelled','unable','handed_over'));

CREATE TABLE sw_police.field_activity_handover_offer_event (
  handover_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  handover_id uuid NOT NULL REFERENCES sw_police.field_activity_handover_offer(handover_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('offered','accepted','declined','withdrawn')),
  prior_state text,
  resulting_state text NOT NULL,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL
);
CREATE TRIGGER field_activity_handover_offer_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_handover_offer_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_HANDOVER_OFFERED','Field activity handover offered to an eligible receiving officer'),
 ('FIELD_ACTIVITY_HANDOVER_ACCEPTED','Field activity handover accepted by the receiving officer'),
 ('FIELD_ACTIVITY_HANDOVER_DECLINED','Field activity handover declined by the receiving officer'),
 ('FIELD_ACTIVITY_HANDOVER_WITHDRAWN','Field activity handover withdrawn by the offering officer')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.offer_field_activity_handover(
 p_handover_id uuid,p_field_activity_id uuid,p_receiving_deployment_id uuid,
 p_offered_by_actor_ref text,p_receiving_actor_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,handover_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_activity sw_police.field_activity%ROWTYPE;
 v_source_deployment sw_police.unit_deployment%ROWTYPE;
 v_target_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_existing sw_police.field_activity_handover_offer%ROWTYPE;
 v_event_id bigint;
 v_actor_assigned boolean;
 v_recipient_assigned boolean;
 v_crew_count integer;
BEGIN
 IF p_handover_id IS NULL OR p_field_activity_id IS NULL OR p_receiving_deployment_id IS NULL
 OR p_offered_by_actor_ref IS NULL OR p_offered_by_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_receiving_actor_ref IS NULL OR p_receiving_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid field activity handover offer';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:HANDOVER:OFFER:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.field_activity_handover_offer
 WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.handover_id<>p_handover_id
  OR v_existing.field_activity_id<>p_field_activity_id
  OR v_existing.receiving_deployment_id<>p_receiving_deployment_id
  OR v_existing.offered_by_actor_ref<>p_offered_by_actor_ref
  OR v_existing.receiving_actor_ref<>p_receiving_actor_ref
  OR v_existing.offer_reason<>p_reason OR v_existing.source_ref<>p_source_ref
  OR v_existing.offered_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'handover offer idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.handover_id,v_existing.handover_state,v_existing.offer_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=p_field_activity_id FOR UPDATE;
 IF NOT FOUND OR v_activity.status<>'on_scene' THEN
  RAISE EXCEPTION 'handover requires an on-scene field activity';
 END IF;
 SELECT * INTO v_source_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_activity.deployment_id FOR UPDATE;
 SELECT * INTO v_target_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=p_receiving_deployment_id FOR UPDATE;
 IF v_source_deployment.deployment_id IS NULL OR v_source_deployment.status<>'active'
 OR v_target_deployment.deployment_id IS NULL OR v_target_deployment.status<>'active' THEN
  RAISE EXCEPTION 'handover requires active source and receiving deployments';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
  RAISE EXCEPTION 'handover requires running player-present simulation';
 END IF;
 IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_activity.started_tick
 OR (v_activity.arrived_tick IS NOT NULL AND p_effective_tick<v_activity.arrived_tick) THEN
  RAISE EXCEPTION 'handover offer time violates activity chronology';
 END IF;
 SELECT count(*)::integer,
        coalesce(bool_or(p.person_id=substring(p_offered_by_actor_ref from 16)::integer),false)
 INTO v_crew_count,v_actor_assigned
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
 JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
 WHERE dm.deployment_id=v_activity.deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary');
 IF v_crew_count<(SELECT minimum_crew_size FROM sw_police.unit_profile WHERE unit_id=v_source_deployment.unit_id)
 OR NOT v_actor_assigned THEN
  RAISE EXCEPTION 'offering officer or source deployment is no longer eligible';
 END IF;
 SELECT EXISTS(
  SELECT 1 FROM sw_police.unit_deployment_member dm
  JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
  JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
  WHERE dm.deployment_id=p_receiving_deployment_id
  AND p.person_id=substring(p_receiving_actor_ref from 16)::integer
  AND dm.assigned_tick<=p_effective_tick
  AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
  AND m.effective_from_tick<=p_effective_tick
  AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
  AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
  AND p.service_state IN ('active','probationary')
 ) INTO v_recipient_assigned;
 IF NOT v_recipient_assigned THEN
  RAISE EXCEPTION 'receiving officer is not eligible in the receiving deployment';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.field_activity_handover_offer
           WHERE idempotency_key=p_idempotency_key) THEN
  RAISE EXCEPTION 'handover idempotency key already exists; retrieve original handover';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'FIELD_ACTIVITY_HANDOVER_OFFERED','police','bp10:field-activity:handover-offer',1,1,
  p_effective_tick,0,p_idempotency_key,p_offered_by_actor_ref,'bp10',
  p_source_ref,NULL,p_handover_id,'police_operational',5
 );
 INSERT INTO sw_police.field_activity_handover_offer(
  handover_id,field_activity_id,receiving_deployment_id,offered_by_actor_ref,
  receiving_actor_ref,handover_state,offered_tick,offer_reason,source_ref,offer_event_id,idempotency_key
 ) VALUES (
  p_handover_id,p_field_activity_id,p_receiving_deployment_id,p_offered_by_actor_ref,
  p_receiving_actor_ref,'offered',p_effective_tick,p_reason,p_source_ref,v_event_id,p_idempotency_key
 );
 INSERT INTO sw_police.field_activity_handover_offer_event(
  handover_id,source_event_id,event_kind,prior_state,resulting_state,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_handover_id,v_event_id,'offered',NULL,'offered',p_effective_tick,p_offered_by_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_handover_id,'offered'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.resolve_field_activity_handover(
 p_handover_id uuid,p_decision text,p_actor_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,handover_state text,event_id bigint,field_activity_status text)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_handover sw_police.field_activity_handover_offer%ROWTYPE;
 v_activity sw_police.field_activity%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_actor_assigned boolean;
 v_crew_count integer;
 v_event_code text;
BEGIN
 IF p_handover_id IS NULL OR p_decision IS NULL OR p_decision NOT IN ('accepted','declined','withdrawn')
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid field activity handover resolution';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:HANDOVER:RESOLVE:'||p_idempotency_key,0));
 SELECT * INTO v_handover FROM sw_police.field_activity_handover_offer ho
 WHERE ho.handover_id=p_handover_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'handover not found'; END IF;
 IF v_handover.handover_state<>'offered' THEN
  IF v_handover.handover_state=p_decision
  AND v_handover.resolution_idempotency_key=p_idempotency_key
  AND v_handover.resolution_actor_ref=p_actor_ref
  AND v_handover.resolution_reason=p_reason
  AND v_handover.resolution_source_ref=p_source_ref
  AND v_handover.resolved_tick=p_effective_tick THEN
   RETURN QUERY SELECT v_handover.handover_id,v_handover.handover_state,
     v_handover.resolution_event_id,(SELECT status FROM sw_police.field_activity WHERE field_activity_id=v_handover.field_activity_id);
   RETURN;
  END IF;
  RAISE EXCEPTION 'handover already resolved';
 END IF;
 SELECT * INTO v_activity FROM sw_police.field_activity
 WHERE field_activity_id=v_handover.field_activity_id FOR UPDATE;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=CASE WHEN p_decision='withdrawn'
   THEN v_activity.deployment_id ELSE v_handover.receiving_deployment_id END FOR UPDATE;
 IF v_activity.status NOT IN ('en_route','on_scene') OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'activity or receiving deployment is no longer eligible';
 END IF;
 IF (p_decision IN ('accepted','declined') AND p_actor_ref<>v_handover.receiving_actor_ref)
 OR (p_decision='withdrawn' AND p_actor_ref<>v_handover.offered_by_actor_ref) THEN
  RAISE EXCEPTION 'only the designated recipient may accept/decline; only the offering officer may withdraw';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
  RAISE EXCEPTION 'handover resolution requires running player-present simulation';
 END IF;
 IF p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_handover.offered_tick THEN
  RAISE EXCEPTION 'handover resolution time precedes committed clock or offer';
 END IF;
 SELECT count(*)::integer,
        coalesce(bool_or(p.person_id=substring(p_actor_ref from 16)::integer),false)
 INTO v_crew_count,v_actor_assigned
 FROM sw_police.unit_deployment_member dm
 JOIN sw_police.unit_membership m ON m.membership_id=dm.membership_id
 JOIN sw_police.personnel_service_current p ON p.personnel_id=m.personnel_id
 WHERE dm.deployment_id=v_deployment.deployment_id
 AND dm.assigned_tick<=p_effective_tick
 AND (dm.released_tick IS NULL OR dm.released_tick>=p_effective_tick)
 AND m.effective_from_tick<=p_effective_tick
 AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
 AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
 AND p.service_state IN ('active','probationary');
 IF v_crew_count<(SELECT minimum_crew_size FROM sw_police.unit_profile WHERE unit_id=v_deployment.unit_id)
 OR NOT v_actor_assigned THEN
  RAISE EXCEPTION 'resolving officer or deployment is no longer eligible';
 END IF;
 IF p_decision='accepted' AND EXISTS(
   SELECT 1 FROM sw_police.field_activity
   WHERE deployment_id=v_handover.receiving_deployment_id
   AND status IN ('en_route','on_scene')
 ) THEN
  RAISE EXCEPTION 'receiving deployment already owns an active field activity';
 END IF;
 IF p_decision='accepted' THEN
  -- The existing accepted-handover writer remains the single canonical transfer
  -- record and emits FIELD_ACTIVITY_HANDED_OVER for the BP12 timeline projection.
  SELECT accepted.event_id INTO v_event_id
  FROM sw_police.accept_field_activity_handover(
   v_activity.field_activity_id,v_handover.receiving_deployment_id,
   v_handover.offered_by_actor_ref,p_actor_ref,p_reason,p_source_ref,
   left(p_idempotency_key,110)||':accepted',p_effective_tick
  ) accepted;
 ELSE
  v_event_code:=CASE p_decision
   WHEN 'declined' THEN 'FIELD_ACTIVITY_HANDOVER_DECLINED'
   ELSE 'FIELD_ACTIVITY_HANDOVER_WITHDRAWN' END;
  v_event_id:=sw_runtime.submit_event_work(
   v_event_code,'police','bp10:field-activity:handover-resolution',1,1,
   p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
   p_source_ref,NULL,p_handover_id,'police_operational',5
  );
 END IF;
 UPDATE sw_police.field_activity_handover_offer AS ho
 SET handover_state=p_decision,resolved_tick=p_effective_tick,
     resolution_reason=p_reason,resolution_actor_ref=p_actor_ref,
     resolution_source_ref=p_source_ref,resolution_event_id=v_event_id,
     resolution_idempotency_key=p_idempotency_key
 WHERE ho.handover_id=p_handover_id;
 INSERT INTO sw_police.field_activity_handover_offer_event(
  handover_id,source_event_id,event_kind,prior_state,resulting_state,effective_tick,actor_ref,reason,source_ref
 ) VALUES (
  p_handover_id,v_event_id,p_decision,'offered',p_decision,p_effective_tick,p_actor_ref,p_reason,p_source_ref
 );
 -- Accepted transfer and BP12 timeline event are written by the canonical 0143 handover writer.
 RETURN QUERY SELECT p_handover_id,p_decision,v_event_id,
   CASE WHEN p_decision='accepted' THEN 'handed_over' ELSE v_activity.status END;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.field_activity_handover_offer,sw_police.field_activity_handover_offer_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.offer_field_activity_handover(uuid,uuid,uuid,text,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.offer_field_activity_handover(uuid,uuid,uuid,text,text,text,text,text,bigint),
 sw_police.resolve_field_activity_handover(uuid,text,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;

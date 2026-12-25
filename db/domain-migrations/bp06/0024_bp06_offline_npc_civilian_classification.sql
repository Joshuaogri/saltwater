-- Permit only the BP08-approved tick-zero NPC civilian entry classification
-- while the world is stopped and the player has not joined.
BEGIN;
CREATE OR REPLACE FUNCTION sw_police.record_npc_civilian_classification(p_personnel_id uuid, p_classification_code text, p_effective_from_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_auth', 'sw_runtime', 'sw_core'
AS $function$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.personnel_civilian_classification%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_assignment_id uuid;
  v_service_state text;
  v_personnel_category text;
BEGIN
  IF p_personnel_id IS NULL
     OR p_classification_code IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR (p_authority_ref NOT LIKE 'BP06:%' AND p_authority_ref NOT LIKE 'BP33:%')
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'civilian classification assignment requires personnel, classification and complete provenance';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.civilian_classification_definition
                WHERE classification_code=p_classification_code) THEN
    RAISE EXCEPTION 'unknown approved civilian classification';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:CIVCLASS:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.personnel_civilian_classification
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.classification_code<>p_classification_code
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'civilian classification idempotency key conflicts with a different assignment';
    END IF;
    RETURN v_existing.classification_assignment_id;
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id;
  IF NOT FOUND OR v_personnel.dossier_state<>'serving' OR v_personnel.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'civilian classification requires an active verified BP06 personnel dossier';
  END IF;
  SELECT service.service_state,service.personnel_category
    INTO v_service_state,v_personnel_category
  FROM sw_police.personnel_service_at_tick(p_personnel_id,p_effective_from_tick) service;
  IF NOT FOUND OR v_service_state<>'active' OR v_personnel_category<>'civilian_employee' THEN
    RAISE EXCEPTION 'civilian classification requires active BP06 civilian service';
  END IF;
  IF sw_auth.is_player_person_bound(v_personnel.person_id) THEN
    RAISE EXCEPTION 'player-bound identity cannot use NPC civilian classification pathway';
  END IF;
  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL AND career_status='active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'civilian classification requires one active non-player career episode';
  END IF;
  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'civilian classification requires a canonical runtime state row';
  END IF;
  IF v_runtime.state=2 AND v_runtime.player_present THEN
    NULL;
  ELSIF v_runtime.state=0 AND NOT v_runtime.player_present
        AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0
        AND p_effective_from_tick=0
        AND p_actor_ref='domain:opening-establishment'
        AND p_authority_ref='BP06:OPENING-CIVILIAN-ENTRY-CLASSIFICATION-V1'
        AND p_source_ref LIKE 'BP08:OPENING-CIVILIAN-CLASSIFICATION-V1:SWPSEED-%'
        AND p_idempotency_key=p_source_ref
        AND v_personnel.source_ref='SW-OPENING-POLICE-PERSONNEL-V1:'||
          split_part(p_source_ref,'BP08:OPENING-CIVILIAN-CLASSIFICATION-V1:',2) THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'civilian classification requires a running player-present simulation or the approved stopped, player-absent NPC opening classification at tick zero';
  END IF;
  IF p_effective_from_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'civilian classification cannot be backdated before the current simulation tick';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.personnel_civilian_classification
            WHERE personnel_id=p_personnel_id AND effective_to_tick IS NULL) THEN
    RAISE EXCEPTION 'civilian employee already has a current classification; a new classification requires a separately authorised BP33 reclassification transaction';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
  WHERE event_code='CIVILIAN_CLASSIFICATION_ASSIGNED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object('operation','npc_civilian_classification_assigned',
      'personnel_id',p_personnel_id,'classification_code',p_classification_code,
      'effective_from_tick',p_effective_from_tick,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'reason',p_reason,'player_controlled',false),
    'BP08:CIVCLASS:'||p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_assignment_id:=gen_random_uuid();
  INSERT INTO sw_police.personnel_civilian_classification(
    classification_assignment_id,personnel_id,source_event_id,classification_code,effective_from_tick,
    actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    v_assignment_id,p_personnel_id,v_event_id,p_classification_code,p_effective_from_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  );
  RETURN v_assignment_id;
END
$function$
;
COMMIT;

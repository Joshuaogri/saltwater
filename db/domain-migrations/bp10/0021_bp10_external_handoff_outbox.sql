-- BP10 durable, source-bounded handoff outbox for cross-division operational referrals.
-- BP10 records the request only; the target division owns its domain record and response.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES
  ('FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED','A BP10 field activity external handoff was requested'),
  ('PATROL_ACCESS_NODE_CONNECTOR_REGISTERED','A BP10 patrol access-node connector was registered')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_bp10_event(
  p_event_code text,
  p_world_tick bigint,
  p_idempotency_key text,
  p_correlation_id uuid,
  p_source_ref text,
  p_attributes jsonb
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10_event$
DECLARE
  v_event_type_id smallint;
  v_event_id bigint;
  v_state smallint;
  v_player_present boolean;
BEGIN
  IF p_event_code NOT IN (
       'FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED',
       'PATROL_ACCESS_NODE_CONNECTOR_REGISTERED'
     )
     OR p_world_tick IS NULL OR p_world_tick<0
     OR length(btrim(coalesce(p_idempotency_key,'')))<8
     OR p_correlation_id IS NULL
     OR length(btrim(coalesce(p_source_ref,'')))<3 THEN
    RAISE EXCEPTION 'invalid BP10 event envelope';
  END IF;

  PERFORM sw_runtime.lock_committed_world_tick(p_world_tick);
  SELECT state,player_present INTO v_state,v_player_present
  FROM sw_runtime.state WHERE singleton=1;
  IF v_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'BP10 event requires an active, player-present runtime';
  END IF;

  SELECT event_id INTO v_event_id
  FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    RETURN v_event_id;
  END IF;

  SELECT event_type_id INTO v_event_type_id
  FROM sw_core.event_type WHERE event_code=p_event_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP10 event type is not registered: %',p_event_code;
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,correlation_id,idempotency_key,
    subject_kind,subject_id,source_ref,attributes
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_world_tick,p_correlation_id,
    p_idempotency_key,'police_operational',5,p_source_ref,
    coalesce(p_attributes,'{}'::jsonb)
  )
  RETURNING event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp10_event$;

REVOKE ALL ON FUNCTION sw_police.record_bp10_event(text,bigint,text,uuid,text,jsonb)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_bp10_event(text,bigint,text,uuid,text,jsonb)
  TO sw_police_owner;


INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED','BP10 source-bounded referral queued for its owning division')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.field_activity_external_handoff (
  handoff_id uuid PRIMARY KEY,
  field_activity_id uuid NOT NULL REFERENCES sw_police.field_activity(field_activity_id),
  target_division text NOT NULL CHECK(target_division IN
    ('BP15','BP16','BP19','BP20','BP21','BP22','BP23','BP25','BP26','BP30','BP31','BP35','BP41','BP42')),
  handoff_kind text NOT NULL CHECK(handoff_kind IN
    ('case_referral','investigation_referral','interview_referral','surveillance_referral',
     'intelligence_referral','scene_protection','exhibit_referral','arrest_referral',
     'custody_referral','interagency_authority_request','professional_standards_referral',
     'environment_disruption_report','performance_metric_source','access_control_request')),
  source_refs jsonb NOT NULL CHECK(
    jsonb_typeof(source_refs)='array' AND jsonb_array_length(source_refs) BETWEEN 1 AND 12
  ),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
  requested_tick bigint NOT NULL CHECK(requested_tick>=0),
  requesting_actor_ref text NOT NULL CHECK(requesting_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 8 AND 128),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX field_activity_external_handoff_owner_queue_idx
  ON sw_police.field_activity_external_handoff(target_division,requested_tick,handoff_id);

CREATE TRIGGER field_activity_external_handoff_immutable
BEFORE UPDATE OR DELETE ON sw_police.field_activity_external_handoff
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

CREATE FUNCTION sw_police.request_field_activity_external_handoff(
  p_handoff_id uuid,p_field_activity_id uuid,p_target_division text,p_handoff_kind text,
  p_source_refs jsonb,p_authority_ref text,p_actor_ref text,p_reason text,
  p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(handoff_id uuid,target_division text,handoff_state text,requested_tick bigint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10_external_handoff$
DECLARE
  v_activity sw_police.field_activity%ROWTYPE;
  v_existing sw_police.field_activity_external_handoff%ROWTYPE;
  v_tick bigint;
  v_event_id bigint;
  v_expected_kind text;
BEGIN
  IF p_handoff_id IS NULL OR p_field_activity_id IS NULL
     OR p_target_division IS NULL OR p_handoff_kind IS NULL
     OR p_source_refs IS NULL OR jsonb_typeof(p_source_refs)<>'array'
     OR jsonb_array_length(p_source_refs) NOT BETWEEN 1 AND 12
     OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'external handoff requires a valid owner, typed source refs, accountable officer and provenance';
  END IF;
  v_expected_kind:=CASE p_target_division
    WHEN 'BP15' THEN 'case_referral'
    WHEN 'BP16' THEN 'investigation_referral'
    WHEN 'BP19' THEN 'interview_referral'
    WHEN 'BP20' THEN 'surveillance_referral'
    WHEN 'BP21' THEN 'intelligence_referral'
    WHEN 'BP22' THEN 'scene_protection'
    WHEN 'BP23' THEN 'exhibit_referral'
    WHEN 'BP25' THEN 'arrest_referral'
    WHEN 'BP26' THEN 'custody_referral'
    WHEN 'BP30' THEN 'interagency_authority_request'
    WHEN 'BP31' THEN 'professional_standards_referral'
    WHEN 'BP35' THEN 'environment_disruption_report'
    WHEN 'BP41' THEN 'performance_metric_source'
    WHEN 'BP42' THEN 'access_control_request'
    ELSE NULL END;
  IF v_expected_kind IS NULL OR p_handoff_kind<>v_expected_kind THEN
    RAISE EXCEPTION 'handoff kind does not match its owning division';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_source_refs) src(value)
    WHERE jsonb_typeof(src.value)<>'string'
       OR length(btrim(src.value#>>'{}')) NOT BETWEEN 1 AND 200
  ) THEN
    RAISE EXCEPTION 'external handoff source references must be non-empty strings';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(
    'BP10:EXTERNAL_HANDOFF:'||p_field_activity_id::text||':'||p_idempotency_key,10195
  ));
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
  IF p_effective_tick<>v_tick THEN
    RAISE EXCEPTION 'external handoff must use the current committed simulation tick';
  END IF;
  SELECT * INTO STRICT v_activity FROM sw_police.field_activity
  WHERE field_activity_id=p_field_activity_id FOR UPDATE;
  IF v_activity.status NOT IN ('on_scene','completed','handed_over','unable')
     OR v_activity.authority_ref<>p_authority_ref
     OR v_activity.actor_ref<>p_actor_ref THEN
    RAISE EXCEPTION 'external handoff requires the accountable officer and original activity authority';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.personnel_service_current p
    WHERE p.person_id=substring(p_actor_ref from 16)::integer
      AND p.service_state IN ('active','probationary')
  ) THEN
    RAISE EXCEPTION 'external handoff actor is not a current serving officer';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(p_source_refs) src(source_ref)
    WHERE NOT EXISTS (
      SELECT 1 FROM (
        SELECT e.source_ref FROM sw_police.field_activity_event e
          WHERE e.field_activity_id=p_field_activity_id
        UNION
        SELECT o.source_ref FROM sw_police.field_activity_observation o
          WHERE o.field_activity_id=p_field_activity_id
        UNION
        SELECT c.start_source_ref FROM sw_police.field_activity_contact c
          WHERE c.field_activity_id=p_field_activity_id
        UNION
        SELECT c.end_source_ref FROM sw_police.field_activity_contact c
          WHERE c.field_activity_id=p_field_activity_id AND c.end_source_ref IS NOT NULL
        UNION
        SELECT t.source_ref FROM sw_police.field_activity_traffic_event t
          WHERE t.field_activity_id=p_field_activity_id
        UNION
        SELECT a.source_ref FROM sw_police.field_activity_assistance_request a
          WHERE a.field_activity_id=p_field_activity_id
        UNION
        SELECT cp.source_ref FROM sw_police.patrol_checkpoint_event cp
          WHERE cp.field_activity_id=p_field_activity_id
      ) known_source
      WHERE known_source.source_ref=src.source_ref
    )
  ) THEN
    RAISE EXCEPTION 'external handoff may reference only evidence already recorded against this BP10 activity';
  END IF;

  SELECT * INTO v_existing FROM sw_police.field_activity_external_handoff
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.handoff_id<>p_handoff_id
       OR v_existing.field_activity_id<>p_field_activity_id
       OR v_existing.target_division<>p_target_division
       OR v_existing.handoff_kind<>p_handoff_kind
       OR v_existing.source_refs<>p_source_refs
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.requesting_actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.requested_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'external handoff idempotency key conflicts with its original request';
    END IF;
    RETURN QUERY SELECT v_existing.handoff_id,v_existing.target_division,
      'queued'::text,v_existing.requested_tick,v_existing.source_event_id;
    RETURN;
  END IF;

  v_event_id:=sw_police.record_bp10_event(
    'FIELD_ACTIVITY_EXTERNAL_HANDOFF_REQUESTED',v_tick,p_idempotency_key,
    p_handoff_id,p_source_ref,
    jsonb_build_object(
      'operation','bp10_external_handoff_requested',
      'handoff_id',p_handoff_id::text,
      'field_activity_id',p_field_activity_id::text,
      'target_division',p_target_division,
      'handoff_kind',p_handoff_kind,
      'source_refs',p_source_refs,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'requesting_actor_ref',p_actor_ref
    )
  );
  INSERT INTO sw_police.field_activity_external_handoff(
    handoff_id,field_activity_id,target_division,handoff_kind,source_refs,
    authority_ref,reason,requested_tick,requesting_actor_ref,source_ref,
    source_event_id,idempotency_key
  ) VALUES (
    p_handoff_id,p_field_activity_id,p_target_division,p_handoff_kind,p_source_refs,
    p_authority_ref,p_reason,v_tick,p_actor_ref,p_source_ref,v_event_id,p_idempotency_key
  );
  RETURN QUERY SELECT p_handoff_id,p_target_division,'queued'::text,v_tick,v_event_id;
END
$bp10_external_handoff$;

CREATE FUNCTION sw_police.field_activity_external_handoff_history(
  p_field_activity_id uuid,p_limit integer DEFAULT 20
) RETURNS TABLE(
  handoff_id uuid,target_division text,handoff_kind text,source_refs jsonb,
  authority_ref text,reason text,requested_tick bigint,requesting_actor_ref text,
  handoff_state text,source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10_handoff_history$
  SELECT h.handoff_id,h.target_division,h.handoff_kind,h.source_refs,
         h.authority_ref,h.reason,h.requested_tick,h.requesting_actor_ref,
         'queued'::text,h.source_ref
  FROM sw_police.field_activity_external_handoff h
  WHERE h.field_activity_id=p_field_activity_id
  ORDER BY h.requested_tick,h.handoff_id
  LIMIT greatest(1,least(coalesce(p_limit,20),100))
$bp10_handoff_history$;

CREATE FUNCTION sw_police.field_activity_external_handoff_queue(
  p_target_division text,p_limit integer DEFAULT 50
) RETURNS TABLE(
  handoff_id uuid,field_activity_id uuid,target_division text,handoff_kind text,
  source_refs jsonb,authority_ref text,reason text,requested_tick bigint,
  requesting_actor_ref text,source_ref text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10_handoff_queue$
  SELECT h.handoff_id,h.field_activity_id,h.target_division,h.handoff_kind,
         h.source_refs,h.authority_ref,h.reason,h.requested_tick,
         h.requesting_actor_ref,h.source_ref
  FROM sw_police.field_activity_external_handoff h
  WHERE h.target_division=p_target_division
  ORDER BY h.requested_tick,h.handoff_id
  LIMIT greatest(1,least(coalesce(p_limit,50),200))
$bp10_handoff_queue$;

REVOKE ALL ON TABLE sw_police.field_activity_external_handoff
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.request_field_activity_external_handoff(
  uuid,uuid,text,text,jsonb,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_external_handoff_history(uuid,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.field_activity_external_handoff_queue(text,integer)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.request_field_activity_external_handoff(
  uuid,uuid,text,text,jsonb,text,text,text,text,text,bigint
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_external_handoff_history(uuid,integer)
  TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.field_activity_external_handoff_queue(text,integer)
  TO sw_game_readonly,sw_game_command;

COMMIT;

-- BP07 manual, policy-version-locked promotion decisions.
-- The Board makes explicit decisions; this proposal introduces no scoring,
-- thresholds, automatic selection or automatic post appointment.
BEGIN;

CREATE TABLE sw_police.career_promotion_decision (
  promotion_decision_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  eligibility_snapshot_id uuid UNIQUE
    REFERENCES sw_police.career_eligibility_snapshot(eligibility_snapshot_id),
  player_id uuid REFERENCES sw_player.profile(player_id),
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  target_rank_code text NOT NULL REFERENCES sw_police.rank_definition(rank_code),
  policy_version_ref text NOT NULL CHECK(length(btrim(policy_version_ref)) BETWEEN 1 AND 240),
  decision_code text NOT NULL CHECK(decision_code IN ('approved','not_approved','player_declined')),
  decision_tick bigint NOT NULL CHECK(decision_tick>=0),
  effective_tick bigint,
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (
    (eligibility_snapshot_id IS NOT NULL AND player_id IS NULL
      AND decision_code IN ('approved','not_approved'))
    OR
    (eligibility_snapshot_id IS NULL AND player_id IS NOT NULL
      AND decision_code='player_declined')
  ),
  CHECK (
    (decision_code='approved' AND effective_tick IS NOT NULL)
    OR (decision_code<>'approved' AND effective_tick IS NULL)
  )
);
CREATE INDEX career_promotion_decision_person_history_idx
  ON sw_police.career_promotion_decision(personnel_id,decision_tick DESC);

CREATE FUNCTION sw_police.reject_career_promotion_decision_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog
AS $decision$
BEGIN
  RAISE EXCEPTION 'career promotion decisions are immutable';
END
$decision$;
CREATE TRIGGER career_promotion_decision_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_promotion_decision
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_promotion_decision_mutation();

CREATE FUNCTION sw_police.record_npc_promotion_board_decision(
  p_eligibility_snapshot_id uuid,
  p_decision_code text,
  p_policy_version_ref text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $decision$
DECLARE
  v_snapshot sw_police.career_eligibility_snapshot%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_current_rank sw_police.career_current_rank%ROWTYPE;
  v_current_rank_order smallint;
  v_target_rank_order smallint;
  v_event_type smallint;
  v_event_id bigint;
  v_new_rank_event bigint;
  v_existing sw_police.career_promotion_decision%ROWTYPE;
  v_decision_id uuid;
  v_current_rank_assignment uuid;
BEGIN
  IF p_eligibility_snapshot_id IS NULL
     OR p_decision_code NOT IN ('approved','not_approved')
     OR length(btrim(coalesce(p_policy_version_ref,''))) NOT BETWEEN 1 AND 240
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'manual Board decision requires a snapshot, decision, policy version and complete provenance';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:promotion-decision:'||p_idempotency_key,0));
  SELECT * INTO STRICT v_snapshot
  FROM sw_police.career_eligibility_snapshot
  WHERE eligibility_snapshot_id=p_eligibility_snapshot_id
  FOR SHARE;

  -- The Board must decide under exactly the version assessed. A policy change
  -- requires a new eligibility snapshot; an open case cannot silently drift.
  IF p_policy_version_ref<>v_snapshot.policy_version_ref THEN
    RAISE EXCEPTION 'promotion decision policy version differs from the immutable eligibility snapshot; reassess under the new version';
  END IF;
  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=v_snapshot.personnel_id
  FOR UPDATE;
  IF v_personnel.service_status<>'active'
     OR v_personnel.personnel_category<>'sworn_officer'
     OR EXISTS(SELECT 1 FROM sw_player.identity_binding b WHERE b.person_id=v_personnel.person_id) THEN
    RAISE EXCEPTION 'manual NPC Board decision requires active non-player sworn personnel';
  END IF;
  IF v_snapshot.target_post_id IS NOT NULL THEN
    RAISE EXCEPTION 'this decision records rank-only promotion; post appointment requires a separate vacant authorised post decision';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'promotion Board decisions require a running player-present simulation';
  END IF;
  SELECT * INTO v_existing FROM sw_police.career_promotion_decision
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.eligibility_snapshot_id<>p_eligibility_snapshot_id
       OR v_existing.decision_code<>p_decision_code
       OR v_existing.policy_version_ref<>p_policy_version_ref
       OR v_existing.effective_tick IS DISTINCT FROM p_effective_tick
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'promotion decision replay conflicts with its original decision';
    END IF;
    RETURN v_existing.promotion_decision_id;
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_promotion_decision
            WHERE eligibility_snapshot_id=p_eligibility_snapshot_id) THEN
    RAISE EXCEPTION 'this immutable eligibility snapshot already has a Board decision';
  END IF;

  IF p_decision_code='approved' THEN
    IF p_effective_tick IS NULL OR p_effective_tick<=v_runtime.world_tick THEN
      RAISE EXCEPTION 'approved promotion must have a future effective simulation tick';
    END IF;
    SELECT * INTO STRICT v_current_rank
    FROM sw_police.career_current_rank
    WHERE career_id=v_snapshot.career_id AND assignment_type='substantive';
    SELECT rank_order INTO STRICT v_current_rank_order
    FROM sw_police.rank_definition WHERE rank_code=v_current_rank.rank_code;
    SELECT rank_order INTO STRICT v_target_rank_order
    FROM sw_police.rank_definition WHERE rank_code=v_snapshot.target_rank_code;
    IF v_target_rank_order<=v_current_rank_order THEN
      RAISE EXCEPTION 'Board promotion target must be a higher substantive rank';
    END IF;
  ELSIF p_effective_tick IS NOT NULL THEN
    RAISE EXCEPTION 'a non-approval decision cannot carry an effective promotion tick';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_PROMOTION_DECIDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','manual_npc_promotion_board_decision',
      'eligibility_snapshot_id',p_eligibility_snapshot_id,
      'career_id',v_snapshot.career_id,
      'personnel_id',v_snapshot.personnel_id,
      'target_rank_code',v_snapshot.target_rank_code,
      'decision_code',p_decision_code,
      'policy_version_ref',p_policy_version_ref,
      'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'manual_board_decision',true,
      'automatic_scoring',false,'post_appointment',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_promotion_decision(
    eligibility_snapshot_id,career_id,personnel_id,target_rank_code,
    policy_version_ref,decision_code,decision_tick,effective_tick,
    actor_ref,authority_ref,reason,source_event_id,source_ref,idempotency_key
  ) VALUES(
    p_eligibility_snapshot_id,v_snapshot.career_id,v_snapshot.personnel_id,
    v_snapshot.target_rank_code,p_policy_version_ref,p_decision_code,
    v_runtime.world_tick,p_effective_tick,p_actor_ref,p_authority_ref,p_reason,
    v_event_id,p_source_ref,p_idempotency_key
  ) RETURNING promotion_decision_id INTO v_decision_id;

  IF p_decision_code='approved' THEN
    SELECT assignment.rank_assignment_id INTO STRICT v_current_rank_assignment
    FROM sw_police.career_rank_assignment assignment
    WHERE assignment.source_event_id=v_current_rank.source_event_id
      AND assignment.career_id=v_snapshot.career_id
      AND assignment.assignment_type='substantive';
    PERFORM sw_police.close_npc_substantive_rank(
      v_current_rank_assignment,p_effective_tick,p_actor_ref,p_authority_ref,
      'Promotion decision '||v_decision_id::text,
      p_source_ref||':rank-close',
      'Substantive rank ends when the manually approved promotion takes effect',
      p_idempotency_key||':rank-close'
    );
    SELECT event_type_id INTO STRICT v_event_type
    FROM sw_core.event_type WHERE event_code='CAREER_RANK_ASSIGNED';
    INSERT INTO sw_core.simulation_event(
      event_type_id,occurred_at,world_tick,subject_kind,subject_id,
      source_ref,attributes,idempotency_key
    ) VALUES(
      v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
      p_source_ref||':rank-assignment',
      jsonb_build_object(
        'operation','manually_approved_future_effective_promotion',
        'promotion_decision_id',v_decision_id,
        'rank_code',v_snapshot.target_rank_code,
        'effective_from_tick',p_effective_tick,
        'policy_version_ref',p_policy_version_ref,
        'player_controlled',false
      ),
      p_idempotency_key||':rank-assignment'
    ) RETURNING event_id INTO v_new_rank_event;
    INSERT INTO sw_police.career_rank_assignment(
      rank_assignment_id,career_id,personnel_id,rank_code,assignment_type,
      effective_from_tick,source_event_id,decision_ref,idempotency_key
    ) VALUES(
      gen_random_uuid(),v_snapshot.career_id,v_snapshot.personnel_id,
      v_snapshot.target_rank_code,'substantive',p_effective_tick,
      v_new_rank_event,'Promotion decision '||v_decision_id::text,
      p_idempotency_key||':rank-assignment'
    );
  END IF;
  RETURN v_decision_id;
END
$decision$;

CREATE FUNCTION sw_police.record_player_promotion_decline(
  p_session_id uuid,
  p_target_rank_code text,
  p_policy_version_ref text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_player,sw_runtime,sw_core
AS $decline$
DECLARE
  v_session sw_auth.session%ROWTYPE;
  v_binding sw_player.identity_binding%ROWTYPE;
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_current_rank sw_police.career_current_rank%ROWTYPE;
  v_current_order smallint;
  v_target_order smallint;
  v_event_type smallint;
  v_event_id bigint;
  v_existing sw_police.career_promotion_decision%ROWTYPE;
  v_decision_id uuid;
BEGIN
  IF length(btrim(coalesce(p_target_rank_code,''))) NOT BETWEEN 1 AND 80
     OR length(btrim(coalesce(p_policy_version_ref,''))) NOT BETWEEN 1 AND 240
     OR p_actor_ref IS DISTINCT FROM 'player:self'
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'player promotion decline requires target, policy reference and complete provenance';
  END IF;
  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'player promotion response requires a running player-present simulation';
  END IF;
  SELECT * INTO STRICT v_session
  FROM sw_auth.session
  WHERE session_id=p_session_id AND status='active'
    AND revoked_at IS NULL AND expires_at>statement_timestamp();
  SELECT binding.* INTO STRICT v_binding
  FROM sw_player.identity_binding binding
  JOIN sw_auth.principal principal
    ON principal.principal_id=binding.principal_id
   AND principal.person_id=binding.person_id
  WHERE binding.principal_id=v_session.principal_id
    AND principal.principal_kind='player'
    AND principal.status='active';
  -- A response may be recorded while the immutable career episode remains
  -- active even if a separate BP06 service-state transition is pending. This
  -- records only the player's decline; it never changes service standing.
  SELECT * INTO STRICT v_personnel
  FROM sw_police.personnel WHERE person_id=v_binding.person_id;
  -- The bound player controls the canonical personnel identity. Its career
  -- episode may have been opened as an NPC episode (player_id IS NULL); the
  -- identity binding, not a duplicate episode, establishes player agency.
  SELECT * INTO STRICT v_career
  FROM sw_police.career_episode
  WHERE personnel_id=v_personnel.personnel_id
    AND career_status='active'
  ORDER BY episode_no DESC LIMIT 1;
  SELECT * INTO STRICT v_current_rank
  FROM sw_police.career_current_rank
  WHERE career_id=v_career.career_id AND assignment_type='substantive';
  SELECT rank_order INTO STRICT v_current_order
  FROM sw_police.rank_definition WHERE rank_code=v_current_rank.rank_code;
  SELECT rank_order INTO STRICT v_target_order
  FROM sw_police.rank_definition WHERE rank_code=p_target_rank_code;
  IF v_target_order<=v_current_order THEN
    RAISE EXCEPTION 'player may decline only a higher-rank promotion offer';
  END IF;
  SELECT * INTO v_existing FROM sw_police.career_promotion_decision
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.player_id<>v_binding.player_id
       OR v_existing.target_rank_code<>p_target_rank_code
       OR v_existing.policy_version_ref<>p_policy_version_ref
       OR v_existing.decision_code<>'player_declined'
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'player decline replay conflicts with the original response';
    END IF;
    RETURN v_existing.promotion_decision_id;
  END IF;
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_PROMOTION_DECIDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','player_promotion_declined','player_id',v_binding.player_id,
      'career_id',v_career.career_id,'target_rank_code',p_target_rank_code,
      'policy_version_ref',p_policy_version_ref,'decision_code','player_declined',
      'actor_ref',p_actor_ref,'reason',p_reason,
      'no_adverse_inference',true,'career_continues',true,
      'rank_or_post_changed',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;
  INSERT INTO sw_police.career_promotion_decision(
    player_id,career_id,personnel_id,target_rank_code,policy_version_ref,
    decision_code,decision_tick,actor_ref,authority_ref,reason,
    source_event_id,source_ref,idempotency_key
  ) VALUES(
    v_binding.player_id,v_career.career_id,v_personnel.personnel_id,
    p_target_rank_code,p_policy_version_ref,'player_declined',v_runtime.world_tick,
    p_actor_ref,'player:self',p_reason,v_event_id,p_source_ref,p_idempotency_key
  ) RETURNING promotion_decision_id INTO v_decision_id;
  RETURN v_decision_id;
END
$decline$;

REVOKE ALL ON TABLE sw_police.career_promotion_decision
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_npc_promotion_board_decision(
  uuid,text,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_player_promotion_decline(
  uuid,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_promotion_board_decision(
  uuid,text,text,bigint,text,text,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_player_promotion_decline(
  uuid,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON TABLE sw_police.career_promotion_decision IS
  'Immutable manual Board decisions and player promotion declines. Decisions are bound to an immutable policy-versioned eligibility snapshot; approvals create future-effective substantive rank history only, never a post appointment.';
COMMENT ON FUNCTION sw_police.record_npc_promotion_board_decision(uuid,text,text,bigint,text,text,text,text,text) IS
  'Records an explicit manual Board decision against an immutable eligibility snapshot. Approved rank-only promotions take effect at a future tick; post appointments remain separate and require their own vacant authorised post decision.';
COMMENT ON FUNCTION sw_police.record_player_promotion_decline(uuid,text,text,text,text,text,text) IS
  'Records the bound player declining a higher-rank offer, with no adverse inference and no change to career, rank or post.';

COMMIT;

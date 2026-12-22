-- BP07 policy-neutral promotion eligibility evidence snapshot.
-- Records evidence only: it cannot select, promote, appoint, reserve or grant authority.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('CAREER_ELIGIBILITY_ASSESSED','Policy-versioned career eligibility evidence snapshot recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.career_eligibility_snapshot (
  eligibility_snapshot_id uuid PRIMARY KEY,
  career_id uuid NOT NULL REFERENCES sw_police.career_episode(career_id),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  target_rank_code text NOT NULL REFERENCES sw_police.rank_definition(rank_code),
  target_post_id text REFERENCES sw_police.authorised_post(post_id),
  assessed_tick bigint NOT NULL CHECK(assessed_tick>=0),
  policy_version_ref text NOT NULL CHECK(length(btrim(policy_version_ref)) BETWEEN 1 AND 240),
  criterion_results jsonb NOT NULL CHECK(jsonb_typeof(criterion_results)='array'),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 500),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(jsonb_array_length(criterion_results)>0)
);
CREATE INDEX career_eligibility_person_history_idx
  ON sw_police.career_eligibility_snapshot(personnel_id,assessed_tick DESC);

CREATE FUNCTION sw_police.reject_career_eligibility_snapshot_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
BEGIN
  RAISE EXCEPTION 'career eligibility snapshots are immutable; create a superseding snapshot';
END
$bp07$;
CREATE TRIGGER career_eligibility_snapshot_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_eligibility_snapshot
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_eligibility_snapshot_mutation();

CREATE FUNCTION sw_police.record_npc_eligibility_snapshot(
  p_personnel_id uuid,
  p_target_rank_code text,
  p_target_post_id text,
  p_assessed_tick bigint,
  p_policy_version_ref text,
  p_criterion_results jsonb,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_professional_standards,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_eligibility_snapshot%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_snapshot_id uuid;
  v_item jsonb;
  v_final_finding_refs jsonb;
BEGIN
  IF p_personnel_id IS NULL
     OR length(btrim(coalesce(p_target_rank_code,''))) NOT BETWEEN 1 AND 80
     OR p_assessed_tick IS NULL OR p_assessed_tick<0
     OR length(btrim(coalesce(p_policy_version_ref,''))) NOT BETWEEN 1 AND 240
     OR jsonb_typeof(p_criterion_results) IS DISTINCT FROM 'array'
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'eligibility snapshot requires a candidate, target rank, policy version, criteria evidence and complete provenance';
  END IF;

  IF jsonb_array_length(p_criterion_results)=0 THEN
    RAISE EXCEPTION 'eligibility snapshot requires at least one criterion result';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_criterion_results)
  LOOP
    IF jsonb_typeof(v_item)<>'object'
       OR length(btrim(coalesce(v_item->>'criterion_code',''))) NOT BETWEEN 1 AND 120
       OR v_item->>'outcome' IS NULL
       OR (v_item->>'outcome') NOT IN ('met','not_met','not_assessed','not_applicable')
       OR jsonb_typeof(v_item->'evidence_refs') IS DISTINCT FROM 'array'
       OR length(btrim(coalesce(v_item->>'reason',''))) NOT BETWEEN 1 AND 500 THEN
      RAISE EXCEPTION 'each criterion requires a code, permitted outcome, evidence_refs array and reason';
    END IF;
    IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_item->'evidence_refs') e
              WHERE jsonb_typeof(e)<>'string' OR length(btrim(e#>>'{}'))=0) THEN
      RAISE EXCEPTION 'criterion evidence references must be non-empty strings';
    END IF;
  END LOOP;

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:eligibility:'||p_idempotency_key,0));
  SELECT * INTO v_existing FROM sw_police.career_eligibility_snapshot
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.target_rank_code<>p_target_rank_code
       OR v_existing.target_post_id IS DISTINCT FROM p_target_post_id
       OR v_existing.assessed_tick<>p_assessed_tick
       OR v_existing.policy_version_ref<>p_policy_version_ref
       OR v_existing.criterion_results<>p_criterion_results
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'eligibility snapshot idempotency key conflicts with a different assessment';
    END IF;
    RETURN v_existing.eligibility_snapshot_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'eligibility snapshots require a running, player-present simulation';
  END IF;
  IF p_assessed_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'eligibility snapshot must be assessed at the committed simulation tick';
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR SHARE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.personnel_category<>'sworn_officer' THEN
    RAISE EXCEPTION 'eligibility snapshot requires active sworn personnel';
  END IF;

  -- A final BP31 finding (including its current overturned outcome) must be
  -- disclosed in the eligibility evidence. It is not an automatic promotion
  -- bar: the criterion remains not_assessed until the governing policy and
  -- competent authority determine its effect.
  SELECT coalesce(
    jsonb_agg(f.finding_id||':'||f.outcome ORDER BY f.effective_tick,f.finding_id),
    '[]'::jsonb
  ) INTO v_final_finding_refs
  FROM sw_professional_standards.bp31_downstream_finding_reference f
  WHERE f.subject_person_id=v_personnel.person_id
    AND f.effective_tick<=p_assessed_tick;
  IF jsonb_array_length(v_final_finding_refs)>0
     AND NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(p_criterion_results) x
       WHERE x->>'criterion_code'='professional_standards_final_finding'
         AND x->>'outcome'='not_assessed'
         AND (x->'evidence_refs') @> v_final_finding_refs
     ) THEN
    RAISE EXCEPTION 'current final BP31 finding(s) must be included as not_assessed eligibility evidence; no automatic bar is applied';
  END IF;

  IF EXISTS(SELECT 1 FROM sw_player.identity_binding WHERE person_id=v_personnel.person_id) THEN
    RAISE EXCEPTION 'player-bound candidates require a separately approved player-agency pathway';
  END IF;

  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id AND player_id IS NULL AND career_status='active'
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'eligibility snapshot requires an active NPC career episode';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM sw_police.rank_definition WHERE rank_code=p_target_rank_code) THEN
    RAISE EXCEPTION 'target rank is not in the authoritative BP05 rank catalogue';
  END IF;
  IF p_target_post_id IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM sw_police.authorised_post WHERE post_id=p_target_post_id
  ) THEN
    RAISE EXCEPTION 'target post reference is not an authorised BP05 post';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='CAREER_ELIGIBILITY_ASSESSED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_career_eligibility_snapshot',
      'personnel_id',p_personnel_id,'career_id',v_career.career_id,
      'target_rank_code',p_target_rank_code,'target_post_id',p_target_post_id,
      'assessed_tick',p_assessed_tick,'policy_version_ref',p_policy_version_ref,
      'criterion_results',p_criterion_results,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'reason',p_reason,
      'selection_made',false,'promotion_decision_made',false,
      'rank_or_post_changed',false
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_snapshot_id:=gen_random_uuid();
  INSERT INTO sw_police.career_eligibility_snapshot(
    eligibility_snapshot_id,career_id,personnel_id,target_rank_code,target_post_id,
    assessed_tick,policy_version_ref,criterion_results,actor_ref,authority_ref,
    reason,source_event_id,source_ref,idempotency_key
  ) VALUES (
    v_snapshot_id,v_career.career_id,p_personnel_id,p_target_rank_code,p_target_post_id,
    p_assessed_tick,p_policy_version_ref,p_criterion_results,p_actor_ref,p_authority_ref,
    p_reason,v_event_id,p_source_ref,p_idempotency_key
  );
  RETURN v_snapshot_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.record_npc_eligibility_snapshot(uuid,text,text,bigint,text,jsonb,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_npc_eligibility_snapshot(uuid,text,text,bigint,text,jsonb,text,text,text,text,text)
  TO sw_game_command;
REVOKE ALL ON TABLE sw_police.career_eligibility_snapshot FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.career_eligibility_snapshot IS
  'Immutable, policy-versioned NPC promotion eligibility evidence. It is not a selection, promotion decision, post appointment, vacancy reservation or authority grant.';

COMMIT;

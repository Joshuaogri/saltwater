-- BP07 promotion review persistence reuses the existing confidential BP42 panel ledger
-- and BP30 authority records. No duplicate promotion/career/notification ledger is created.
BEGIN;

CREATE FUNCTION sw_police.reject_promotion_panel_record_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog
AS $immutable$
BEGIN
  RAISE EXCEPTION 'career promotion panel records are append-only; add a linked review event';
END
$immutable$;
CREATE TRIGGER career_promotion_panel_record_immutable
BEFORE UPDATE OR DELETE ON sw_police.career_promotion_panel_record
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_promotion_panel_record_mutation();
CREATE TRIGGER career_promotion_panel_record_no_truncate
BEFORE TRUNCATE ON sw_police.career_promotion_panel_record
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_promotion_panel_record_mutation();

CREATE VIEW sw_police.career_promotion_review_current AS
SELECT DISTINCT ON (r.record_content->>'review_id')
  r.panel_record_id,
  r.eligibility_snapshot_id,
  r.record_content->>'review_id' AS review_id,
  r.record_content->>'promotion_decision_id' AS promotion_decision_id,
  r.record_content->>'personnel_id' AS personnel_id,
  r.record_content->>'reviewer_ref' AS reviewer_ref,
  r.record_content->>'status' AS status,
  r.record_content->>'outcome' AS outcome,
  r.record_content->>'remedy_ref' AS remedy_ref,
  (r.record_content->>'filing_deadline_tick')::bigint AS filing_deadline_tick,
  (r.record_content->>'determination_deadline_tick')::bigint AS determination_deadline_tick,
  (r.record_content->>'stay_until_tick')::bigint AS stay_until_tick,
  r.record_content->'required_handover_owners' AS required_handover_owners,
  r.record_content->'handover_acks' AS handover_acks,
  r.record_content AS record_content,
  r.recorded_tick,
  r.recorded_at
FROM sw_police.career_promotion_panel_record r
WHERE r.record_type='promotion_review_event'
ORDER BY r.record_content->>'review_id',r.recorded_tick DESC,r.recorded_at DESC,r.panel_record_id DESC;



CREATE FUNCTION sw_police.reject_approved_promotion_during_tie_deferral()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $tie_guard$
BEGIN
  IF NEW.decision_code='approved'
     AND NEW.eligibility_snapshot_id IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM sw_police.career_promotion_panel_record r
       WHERE r.record_type='comparative_tie_deferred'
         AND r.record_content->'eligibility_snapshot_ids' ? NEW.eligibility_snapshot_id::text
     ) THEN
    RAISE EXCEPTION 'promotion is deferred for this eligibility snapshot because the published-criteria tie remains unresolved; reassess under a new snapshot';
  END IF;
  RETURN NEW;
END
$tie_guard$;
CREATE TRIGGER career_promotion_tie_requires_new_snapshot
BEFORE INSERT ON sw_police.career_promotion_decision
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_approved_promotion_during_tie_deferral();

CREATE FUNCTION sw_police.reject_career_closure_during_promotion_review()
RETURNS trigger
LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $closure_guard$
BEGIN
  IF OLD.career_status='active' AND NEW.career_status='ended'
     AND EXISTS (
       SELECT 1
       FROM sw_police.career_promotion_review_current r
       JOIN sw_police.career_eligibility_snapshot s
         ON s.eligibility_snapshot_id=r.eligibility_snapshot_id
       WHERE s.career_id=OLD.career_id
         AND r.status IN ('filed','stayed','handover_pending')
     ) THEN
    RAISE EXCEPTION 'career closure is blocked while a linked BP07 promotion review or owner handover remains open';
  END IF;
  RETURN NEW;
END
$closure_guard$;
CREATE TRIGGER career_closure_waits_for_promotion_review
BEFORE UPDATE OF career_status ON sw_police.career_episode
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_career_closure_during_promotion_review();

CREATE FUNCTION sw_police.record_bp07_promotion_review(
  p_review_id text,
  p_promotion_decision_id uuid,
  p_notice_ref text,
  p_notice_delivery_ref text,
  p_notice_tick bigint,
  p_filing_deadline_tick bigint,
  p_determination_deadline_tick bigint,
  p_reviewer_ref text,
  p_original_panel_refs jsonb,
  p_excluded_refs jsonb,
  p_grounds jsonb,
  p_evidence_refs jsonb,
  p_required_handover_owners jsonb,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $review$
DECLARE
  v_tick bigint;
  v_decision sw_police.career_promotion_decision%ROWTYPE;
  v_personnel_ref text;
  v_content jsonb;
  v_existing sw_police.career_promotion_panel_record%ROWTYPE;
  v_owner text;
  v_ground text;
BEGIN
  IF length(btrim(coalesce(p_review_id,''))) NOT BETWEEN 1 AND 160
     OR p_promotion_decision_id IS NULL
     OR length(btrim(coalesce(p_notice_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_notice_delivery_ref,''))) NOT BETWEEN 1 AND 240
     OR p_notice_tick IS NULL OR p_filing_deadline_tick IS NULL
     OR p_determination_deadline_tick IS NULL
     OR length(btrim(coalesce(p_reviewer_ref,''))) NOT BETWEEN 1 AND 160
     OR jsonb_typeof(coalesce(p_original_panel_refs,'null'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_excluded_refs,'null'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_grounds,'null'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_evidence_refs,'null'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_required_handover_owners,'null'::jsonb))<>'array'
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 180
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 170 THEN
    RAISE EXCEPTION 'promotion review requires decision, delivered notice, deadlines, independent NPC reviewer, grounds, evidence and provenance';
  END IF;
  IF p_actor_ref NOT LIKE 'npc-director:%' THEN
    RAISE EXCEPTION 'NPC promotion review filing must be administered by the NPC Director';
  END IF;
  IF p_reviewer_ref NOT LIKE 'npc:%' THEN
    RAISE EXCEPTION 'promotion reviewer must be an NPC';
  END IF;
  IF jsonb_array_length(p_grounds)=0 OR jsonb_array_length(p_evidence_refs)=0 THEN
    RAISE EXCEPTION 'promotion review requires at least one permitted ground and evidence reference';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(p_grounds) g(value)
    WHERE g.value NOT IN (
      'material_procedural_error','misapplication_of_policy',
      'material_factual_or_evidential_error','bias_or_conflict',
      'unreasoned_or_irrational_outcome','new_material_evidence'
    )
  ) THEN
    RAISE EXCEPTION 'promotion review contains an unsupported ground';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(p_required_handover_owners) o(value)
    WHERE o.value NOT IN ('BP05','BP06','BP08','BP32','BP42','BP44')
  ) THEN
    RAISE EXCEPTION 'promotion review contains an unsupported handover owner';
  END IF;
  SELECT * INTO STRICT v_decision
  FROM sw_police.career_promotion_decision
  WHERE promotion_decision_id=p_promotion_decision_id;
  IF v_decision.eligibility_snapshot_id IS NULL
     OR v_decision.player_id IS NOT NULL
     OR v_decision.decision_code NOT IN ('approved','not_approved') THEN
    RAISE EXCEPTION 'review must reference a final NPC promotion Board decision';
  END IF;
  v_personnel_ref:='personnel:'||v_decision.personnel_id::text;
  IF p_reviewer_ref IN (v_personnel_ref,v_decision.personnel_id::text)
     OR p_original_panel_refs ? p_reviewer_ref
     OR p_excluded_refs ? p_reviewer_ref THEN
    RAISE EXCEPTION 'reviewer must be independent of the candidate, original panel and excluded participants';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_promotion_panel_record
    WHERE record_type='promotion_review_event'
      AND record_content->>'review_id'=p_review_id
  ) THEN
    SELECT * INTO STRICT v_existing
    FROM sw_police.career_promotion_panel_record
    WHERE record_type='promotion_review_event'
      AND record_content->>'review_id'=p_review_id
    ORDER BY recorded_tick,recorded_at,panel_record_id LIMIT 1;
    IF v_existing.record_content->>'promotion_decision_id'<>p_promotion_decision_id::text
       OR v_existing.record_content->>'notice_ref'<>p_notice_ref
       OR v_existing.record_content->>'notice_delivery_ref'<>p_notice_delivery_ref
       OR v_existing.record_content->>'reviewer_ref'<>p_reviewer_ref THEN
      RAISE EXCEPTION 'promotion review ID is already bound to a different case';
    END IF;
    RETURN v_existing.panel_record_id;
  END IF;

  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;
  IF p_notice_tick<0 OR p_notice_tick>v_tick
     OR p_filing_deadline_tick<v_tick
     OR p_determination_deadline_tick<p_filing_deadline_tick THEN
    RAISE EXCEPTION 'promotion review filing is outside the BP37 notice/deadline window';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_authority_ref,p_actor_ref,'BP07_PROMOTION_REVIEW_MANAGE',
    'promotion_review',p_review_id,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 has not authorised this promotion review case';
  END IF;

  v_content:=jsonb_build_object(
    'review_id',p_review_id,
    'event_kind','filed',
    'promotion_decision_id',p_promotion_decision_id,
    'eligibility_snapshot_id',v_decision.eligibility_snapshot_id,
    'personnel_id',v_decision.personnel_id,
    'candidate_ref',v_personnel_ref,
    'notice_ref',p_notice_ref,
    'notice_delivery_ref',p_notice_delivery_ref,
    'notice_tick',p_notice_tick,
    'filed_tick',v_tick,
    'filing_deadline_tick',p_filing_deadline_tick,
    'determination_deadline_tick',p_determination_deadline_tick,
    'reviewer_ref',p_reviewer_ref,
    'original_panel_refs',p_original_panel_refs,
    'excluded_refs',p_excluded_refs,
    'grounds',p_grounds,
    'evidence_refs',p_evidence_refs,
    'required_handover_owners',p_required_handover_owners,
    'handover_acks','[]'::jsonb,
    'status','filed',
    'outcome',NULL,
    'remedy_ref',NULL,
    'stay_until_tick',NULL,
    'actor_ref',p_actor_ref,
    'authority_ref',p_authority_ref,
    'reason',p_reason,
    'event_tick',v_tick
  );
  RETURN sw_police.record_career_promotion_panel_record(
    v_decision.eligibility_snapshot_id,'promotion_review_event',v_content,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  );
END
$review$;

CREATE FUNCTION sw_police.record_bp07_promotion_review_event(
  p_review_id text,
  p_event_kind text,
  p_reviewer_ref text,
  p_outcome text,
  p_remedy_ref text,
  p_stay_until_tick bigint,
  p_handover_owner text,
  p_handover_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_substitution_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $review_event$
DECLARE
  v_tick bigint;
  v_current sw_police.career_promotion_panel_record%ROWTYPE;
  v_content jsonb;
  v_review_status text;
  v_required jsonb;
  v_acks jsonb;
  v_owner_count integer;
  v_ack_count integer;
  v_authority_action text:='BP07_PROMOTION_REVIEW_MANAGE';
BEGIN
  IF length(btrim(coalesce(p_review_id,''))) NOT BETWEEN 1 AND 160
     OR coalesce(p_event_kind,'') NOT IN ('stay_ordered','determined','handover_acknowledged')
     OR length(btrim(coalesce(p_reviewer_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 180
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 170 THEN
    RAISE EXCEPTION 'promotion review event requires a case, event, authority and complete provenance';
  END IF;
  IF p_actor_ref NOT LIKE 'npc-director:%' THEN
    RAISE EXCEPTION 'promotion review events are administered by the NPC Director';
  END IF;
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present;
  SELECT * INTO STRICT v_current
  FROM sw_police.career_promotion_panel_record
  WHERE record_type='promotion_review_event'
    AND record_content->>'review_id'=p_review_id
  ORDER BY recorded_tick DESC,recorded_at DESC,panel_record_id DESC
  LIMIT 1;
  v_content:=v_current.record_content;
  v_review_status:=v_content->>'status';
  v_required:=v_content->'required_handover_owners';
  v_acks:=coalesce(v_content->'handover_acks','[]'::jsonb);
  IF v_content->>'reviewer_ref'<>p_reviewer_ref THEN
    RAISE EXCEPTION 'review event does not identify the appointed independent reviewer';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_authority_ref,p_actor_ref,v_authority_action,
    'promotion_review',p_review_id,v_tick
  ) THEN
    RAISE EXCEPTION 'BP30 has not authorised this promotion review event';
  END IF;

  IF p_event_kind='stay_ordered' THEN
    IF v_review_status<>'filed'
       OR p_stay_until_tick IS NULL OR p_stay_until_tick<=v_tick
       OR p_stay_until_tick>(v_content->>'determination_deadline_tick')::bigint THEN
      RAISE EXCEPTION 'review stay must be explicit, future-effective and within the determination deadline';
    END IF;
    v_content:=v_content||jsonb_build_object(
      'event_kind',p_event_kind,'status','stayed',
      'stay_until_tick',p_stay_until_tick,'event_tick',v_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    );
  ELSIF p_event_kind='determined' THEN
    IF v_review_status NOT IN ('filed','stayed')
       OR v_tick>(v_content->>'determination_deadline_tick')::bigint
       OR (v_review_status='stayed' AND v_tick>(v_content->>'stay_until_tick')::bigint)
       OR p_outcome IS NULL OR p_outcome NOT IN ('upheld','corrected','remitted','substituted') THEN
      RAISE EXCEPTION 'review determination is outside its window or has an invalid outcome';
    END IF;
    IF p_outcome IN ('corrected','remitted','substituted')
       AND length(btrim(coalesce(p_remedy_ref,''))) NOT BETWEEN 1 AND 200 THEN
      RAISE EXCEPTION 'review remedy reference is required for this outcome';
    END IF;
    IF p_outcome='substituted' AND NOT sw_governance.decision_authorises(
      p_substitution_authority_ref,p_actor_ref,'BP07_PROMOTION_REVIEW_SUBSTITUTE',
      'promotion_review',p_review_id,v_tick
    ) THEN
      RAISE EXCEPTION 'substituted review outcome requires express BP30 delegation';
    END IF;
    v_owner_count:=jsonb_array_length(v_required);
    v_content:=v_content||jsonb_build_object(
      'event_kind',p_event_kind,'status',
      CASE WHEN v_owner_count=0 THEN 'complete' ELSE 'handover_pending' END,
      'outcome',p_outcome,'remedy_ref',p_remedy_ref,
      'determined_tick',v_tick,'event_tick',v_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    );
  ELSE
    IF v_review_status NOT IN ('handover_pending','complete')
       OR NOT (v_required ? p_handover_owner)
       OR length(btrim(coalesce(p_handover_owner,''))) NOT BETWEEN 1 AND 20
       OR length(btrim(coalesce(p_handover_ref,''))) NOT BETWEEN 1 AND 200 THEN
      RAISE EXCEPTION 'handover acknowledgement is not required or is incomplete';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_acks) a
      WHERE a->>'owner'=p_handover_owner
    ) THEN
      IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(v_acks) a
        WHERE a->>'owner'=p_handover_owner AND a->>'handover_ref'=p_handover_ref
      ) THEN
        RETURN v_current.panel_record_id;
      END IF;
      RAISE EXCEPTION 'handover owner already acknowledged a different reference';
    END IF;
    v_acks:=v_acks||jsonb_build_array(jsonb_build_object(
      'owner',p_handover_owner,'handover_ref',p_handover_ref,'acknowledged_tick',v_tick
    ));
    v_owner_count:=jsonb_array_length(v_required);
    v_ack_count:=jsonb_array_length(v_acks);
    v_content:=v_content||jsonb_build_object(
      'event_kind',p_event_kind,
      'status',CASE WHEN v_ack_count=v_owner_count THEN 'complete' ELSE 'handover_pending' END,
      'handover_acks',v_acks,'event_tick',v_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    );
  END IF;

  RETURN sw_police.record_career_promotion_panel_record(
    v_current.eligibility_snapshot_id,'promotion_review_event',v_content,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  );
END
$review_event$;

REVOKE ALL ON FUNCTION sw_police.reject_promotion_panel_record_mutation(),
  sw_police.record_bp07_promotion_review(text,uuid,text,text,bigint,bigint,bigint,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text,text,text,text),
  sw_police.record_bp07_promotion_review_event(text,text,text,text,text,bigint,text,text,text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_bp07_promotion_review(
  text,uuid,text,text,bigint,bigint,bigint,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_bp07_promotion_review_event(
  text,text,text,text,text,bigint,text,text,text,text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.career_promotion_review_current IS
  'Latest immutable BP07 promotion-review event per case. Source records remain confidential and are read through the existing BP42 panel-record reader.';
COMMENT ON FUNCTION sw_police.record_bp07_promotion_review(text,uuid,text,text,bigint,bigint,bigint,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text,text,text,text) IS
  'Records a candidate review request against the original immutable NPC promotion decision, with BP30 authority, independent NPC reviewer, BP37 filing/deadline ticks and affected-owner list.';
COMMENT ON FUNCTION sw_police.record_bp07_promotion_review_event(text,text,text,text,text,bigint,text,text,text,text,text,text,text,text) IS
  'Appends a BP30-authorised stay, determination or owner handover acknowledgement to the existing confidential BP42-protected panel record ledger.';

COMMIT;

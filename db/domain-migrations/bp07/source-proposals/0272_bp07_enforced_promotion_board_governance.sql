-- BP07 Board proceeding validation and decision gate.
-- Board proceedings remain in the existing confidential BP42 panel ledger.
BEGIN;

CREATE FUNCTION sw_police.validate_bp07_board_proceeding_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
AS $board$
DECLARE
  v_content jsonb:=NEW.record_content;
  v_members jsonb;
  v_appointments jsonb;
  v_attendance jsonb;
  v_recused jsonb;
  v_conflicts jsonb;
  v_criteria jsonb;
  v_decisions jsonb;
  v_fairness jsonb;
  v_votes jsonb;
  v_board_ref text;
  v_candidate_ref text;
  v_personnel_id uuid;
  v_snapshot_personnel_id uuid;
  v_decision text;
  v_reasons jsonb;
  v_vote_records jsonb;
  v_criterion_count integer;
  v_quorum integer;
  v_yes integer;
  v_no integer;
  v_abstain integer;
BEGIN
  IF NEW.record_type<>'board_proceeding' THEN RETURN NEW; END IF;
  v_members:=v_content->'voting_members';
  v_appointments:=v_content->'member_appointments';
  v_attendance:=v_content->'attendance_refs';
  v_recused:=v_content->'recused_refs';
  v_conflicts:=v_content->'conflicts';
  v_criteria:=v_content->'criteria';
  v_decisions:=v_content->'candidate_decisions';
  v_fairness:=v_content->'candidate_fairness_records';
  v_vote_records:=v_content->'votes';
  v_board_ref:=v_content->>'board_ref';
  v_candidate_ref:=v_content->>'candidate_ref';
  SELECT personnel_id INTO STRICT v_snapshot_personnel_id
  FROM sw_police.career_eligibility_snapshot
  WHERE eligibility_snapshot_id=NEW.eligibility_snapshot_id;
  BEGIN
    v_personnel_id:=(v_content->>'candidate_personnel_id')::uuid;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'BP07 Board record requires the canonical candidate personnel UUID';
  END;

  IF jsonb_typeof(v_members)<>'array' OR jsonb_array_length(v_members)<>5
     OR (SELECT count(DISTINCT value) FROM jsonb_array_elements_text(v_members))<>5
     OR jsonb_typeof(v_appointments)<>'array' OR jsonb_array_length(v_appointments)<>5
     OR jsonb_typeof(v_attendance)<>'array'
     OR jsonb_typeof(v_recused)<>'array'
     OR jsonb_typeof(v_conflicts)<>'array'
     OR jsonb_typeof(v_criteria)<>'array' OR jsonb_array_length(v_criteria)=0
     OR jsonb_typeof(v_decisions)<>'array'
     OR jsonb_typeof(v_fairness)<>'array'
     OR jsonb_typeof(v_votes)<>'array'
     OR length(btrim(coalesce(v_board_ref,'')))=0
     OR length(btrim(coalesce(v_content->>'meeting_ref','')))=0
     OR length(btrim(coalesce(v_content->>'policy_version_ref','')))=0
     OR (v_content->>'eligibility_snapshot_id')::uuid<>NEW.eligibility_snapshot_id
     OR v_personnel_id<>v_snapshot_personnel_id
     OR length(btrim(coalesce(v_candidate_ref,'')))=0
     OR (v_content->>'assessment_start_tick') IS NULL
     OR v_content->>'record_type'<>'board_proceeding'
     OR coalesce((v_content->>'automatic_scoring')::boolean,true)
     OR coalesce((v_content->>'automatic_quota')::boolean,true)
     OR coalesce((v_content->>'chair_casting_vote')::boolean,true)
     OR coalesce((v_content->>'npc_response_silence_is_consent')::boolean,true) THEN
    RAISE EXCEPTION 'BP07 Board proceeding record is incomplete or violates manual five-member governance';
  END IF;
  IF NOT (v_members ? (v_content->>'chair_ref'))
     OR v_content->>'secretary_ref'=ANY(ARRAY(SELECT jsonb_array_elements_text(v_members)))
     OR v_content->>'secretary_ref'=ANY(ARRAY(SELECT jsonb_array_elements_text(coalesce(v_content->'adviser_refs','[]'::jsonb)))) THEN
    RAISE EXCEPTION 'BP07 chair, secretary and voting Board roles are not properly separated';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_appointments) a
    WHERE NOT (v_members ? (a->>'member_ref'))
       OR coalesce((a->>'serving')::boolean,false)=false
       OR coalesce((a->>'substantive')::boolean,false)=false
       OR coalesce((a->>'renewal_count')::integer,99)>1
       OR coalesce((a->>'appointment_end_tick')::bigint,0)
          -coalesce((a->>'appointment_start_tick')::bigint,0)>1095
       OR coalesce((a->>'appointment_start_tick')::bigint,9223372036854775807)>NEW.recorded_tick
       OR coalesce((a->>'appointment_end_tick')::bigint,0)<=NEW.recorded_tick
  ) THEN
    RAISE EXCEPTION 'BP07 Board appointments must be active, substantive and fixed-term with no more than one renewal';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_appointments) a
    WHERE a->>'member_ref'=v_content->>'chair_ref'
      AND (a->>'substantive_rank_order')::integer=(a->>'police_chief_rank_order')::integer-1
  ) THEN
    RAISE EXCEPTION 'BP07 Board chair must hold substantive rank immediately below Police Chief';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_appointments) a
    GROUP BY a->>'unit_ref' HAVING count(*)>2
  ) OR NOT (
    EXISTS(SELECT 1 FROM jsonb_array_elements(v_appointments) a, jsonb_array_elements_text(a->'expertise') e WHERE e.value='command')
    AND EXISTS(SELECT 1 FROM jsonb_array_elements(v_appointments) a, jsonb_array_elements_text(a->'expertise') e WHERE e.value='operational')
    AND EXISTS(SELECT 1 FROM jsonb_array_elements(v_appointments) a, jsonb_array_elements_text(a->'expertise') e WHERE e.value='professional')
  ) THEN
    RAISE EXCEPTION 'BP07 Board must have a balanced unit and command/operational/professional expertise spread';
  END IF;
  IF NOT (v_attendance ? (v_content->>'chair_ref'))
     OR (SELECT count(*) FROM jsonb_array_elements_text(v_attendance) a
         WHERE NOT (v_recused ? a.value))<3
     OR coalesce((v_content->>'quorum')::integer,0)<3
     OR (v_content->>'quorum')::integer<>
        (SELECT count(*) FROM jsonb_array_elements_text(v_attendance) a
         WHERE NOT (v_recused ? a.value)) THEN
    RAISE EXCEPTION 'BP07 Board quorum requires at least three unconflicted attendees including the chair';
  END IF;
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_conflicts) c
    WHERE NOT (v_members ? (c->>'member_ref'))
       OR NOT (v_recused ? (c->>'member_ref'))
       OR jsonb_array_length(coalesce(c->'conflict_types','[]'::jsonb))=0
       OR (c->>'declared_tick')::bigint>(c->>'restricted_material_access_tick')::bigint
  ) OR v_recused ? (v_content->>'chair_ref') THEN
    RAISE EXCEPTION 'BP07 conflict declarations must precede access and conflicted members must recuse; chair must be unconflicted';
  END IF;
  v_criterion_count:=jsonb_array_length(v_criteria);
  IF EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_criteria) c
    WHERE c->>'policy_version_ref'<>v_content->>'policy_version_ref'
       OR (c->>'published_tick')::bigint>=(v_content->>'assessment_start_tick')::bigint
       OR length(btrim(coalesce(c->>'description','')))=0
  ) THEN
    RAISE EXCEPTION 'BP07 Board must use one version of criteria published before assessment';
  END IF;
  IF jsonb_array_length(v_decisions)<>1 OR jsonb_array_length(v_fairness)<>1 THEN
    RAISE EXCEPTION 'one Board proceeding must record the candidate and fairness snapshot linked to this eligibility decision';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM jsonb_array_elements(v_fairness) f
    WHERE f->>'candidate_ref'=v_candidate_ref
      AND (f->>'personnel_id')::uuid=v_personnel_id
      AND coalesce((f->>'mandatory_gates_met')::boolean,false)
      AND (f->>'notice_tick')::bigint<=(v_content->>'assessment_start_tick')::bigint
      AND (f->>'representation_deadline_tick')::bigint>=(v_content->>'assessment_start_tick')::bigint
      AND f->>'response_status' IN ('submitted','declined','no_response')
      AND jsonb_typeof(f->'evidence')='array'
      AND NOT EXISTS(
        SELECT 1 FROM jsonb_array_elements(f->'evidence') e
        WHERE NOT coalesce((e->>'verified')::boolean,false)
           OR NOT coalesce((e->>'final')::boolean,false)
           OR NOT coalesce((e->>'relevant')::boolean,false)
           OR NOT coalesce((e->>'permitted_for_promotion')::boolean,false)
           OR coalesce((e->>'protected_or_irrelevant_personal_data')::boolean,true)
      )
  ) THEN
    RAISE EXCEPTION 'BP07 candidate fairness record lacks notice, representation opportunity or verified admissible material evidence';
  END IF;
  SELECT d->>'decision',d->'reasons_by_criterion'
    INTO v_decision,v_reasons
  FROM jsonb_array_elements(v_decisions) d
  WHERE d->>'candidate_ref'=v_candidate_ref;
  IF v_decision IS NULL OR v_decision NOT IN ('approved','not_approved','deferred')
     OR (SELECT count(*) FROM jsonb_object_keys(v_reasons))<>v_criterion_count
     OR EXISTS(SELECT 1 FROM jsonb_array_elements(v_criteria) c WHERE NOT (v_reasons ? (c->>'criterion_code')))
     OR coalesce(jsonb_array_length((SELECT d->'evidence_refs' FROM jsonb_array_elements(v_decisions) d WHERE d->>'candidate_ref'=v_candidate_ref)),0)=0 THEN
    RAISE EXCEPTION 'BP07 Board decision must be reasoned against every pre-published criterion and cite evidence';
  END IF;
  SELECT v->'member_votes' INTO v_votes
  FROM jsonb_array_elements(v_vote_records) v
  WHERE v->>'candidate_ref'=v_candidate_ref;
  IF v_votes IS NULL
     OR (SELECT count(*) FROM jsonb_object_keys(v_votes))<>
        (SELECT count(*) FROM jsonb_array_elements_text(v_attendance) a WHERE NOT (v_recused ? a.value))
     OR EXISTS(
       SELECT 1 FROM jsonb_each_text(v_votes) vote
       WHERE NOT (v_attendance ? vote.key) OR (v_recused ? vote.key)
          OR vote.value NOT IN ('approve','not_approve','abstain')
     ) THEN
    RAISE EXCEPTION 'BP07 Board vote must contain one vote or abstention from every unconflicted attendee and no proxy';
  END IF;
  SELECT count(*) FILTER(WHERE value='approve'),
         count(*) FILTER(WHERE value='not_approve'),
         count(*) FILTER(WHERE value='abstain')
    INTO v_yes,v_no,v_abstain
  FROM jsonb_each_text(v_votes);
  IF (v_yes=v_no AND v_decision<>'deferred')
     OR (v_yes>v_no AND v_decision<>'approved')
     OR (v_no>v_yes AND v_decision<>'not_approved') THEN
    RAISE EXCEPTION 'BP07 Board outcome must follow simple majority; tied votes are deferred without a casting vote';
  END IF;
  IF NOT sw_governance.decision_authorises(
    NEW.authority_ref,NEW.actor_ref,'BP07_PROMOTION_BOARD_DECIDE',
    'promotion_board',v_board_ref,NEW.recorded_tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this BP07 Board proceeding';
  END IF;
  RETURN NEW;
END
$board$;

CREATE TRIGGER career_promotion_panel_bp07_board_validation
BEFORE INSERT ON sw_police.career_promotion_panel_record
FOR EACH ROW EXECUTE FUNCTION sw_police.validate_bp07_board_proceeding_record();

CREATE FUNCTION sw_police.require_bp07_board_decision_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance
AS $board_decision$
DECLARE
  v_board sw_police.career_promotion_panel_record%ROWTYPE;
  v_board_ref text;
BEGIN
  IF NEW.actor_ref='player:self' THEN RETURN NEW; END IF;
  IF EXISTS(
    SELECT 1
    FROM sw_police.career_promotion_panel_record tie_record
    WHERE tie_record.record_type='comparative_tie_deferred'
      AND tie_record.record_content->>'status'='deferred'
      AND tie_record.record_content->'eligibility_snapshot_ids' ? NEW.eligibility_snapshot_id::text
  ) THEN
    RAISE EXCEPTION 'promotion approval rejected: comparative tie remains unresolved';
  END IF;
  SELECT * INTO v_board
  FROM sw_police.career_promotion_panel_record r
  WHERE r.record_type='board_proceeding'
    AND r.eligibility_snapshot_id=NEW.eligibility_snapshot_id
    AND r.record_content->>'candidate_personnel_id'=NEW.personnel_id::text
    AND r.record_content->>'policy_version_ref'=NEW.policy_version_ref
    AND EXISTS(
      SELECT 1 FROM jsonb_array_elements(r.record_content->'candidate_decisions') d
      WHERE d->>'candidate_ref'=r.record_content->>'candidate_ref'
        AND d->>'decision'=NEW.decision_code
    )
  ORDER BY r.recorded_tick DESC,r.panel_record_id DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC promotion decision requires a validated five-member BP07 Board proceeding for this candidate and policy snapshot';
  END IF;
  v_board_ref:=v_board.record_content->>'board_ref';
  IF NEW.actor_ref IS DISTINCT FROM v_board.actor_ref
     OR NEW.authority_ref IS DISTINCT FROM v_board.authority_ref
     OR NOT sw_governance.decision_authorises(
       NEW.authority_ref,NEW.actor_ref,'BP07_PROMOTION_BOARD_DECIDE',
       'promotion_board',v_board_ref,NEW.decision_tick
     ) THEN
    RAISE EXCEPTION 'NPC promotion decision actor and BP30 authority must match the validated Board proceeding';
  END IF;
  RETURN NEW;
END
$board_decision$;

CREATE TRIGGER career_promotion_decision_requires_board
BEFORE INSERT ON sw_police.career_promotion_decision
FOR EACH ROW EXECUTE FUNCTION sw_police.require_bp07_board_decision_record();

REVOKE ALL ON FUNCTION sw_police.validate_bp07_board_proceeding_record(),
  sw_police.require_bp07_board_decision_record()
FROM PUBLIC,sw_game_readonly,sw_game_command;

COMMIT;

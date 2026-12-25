-- Permit approved pre-game NPC opening qualification evidence and awards
-- while the world is stopped, bootstrap-closed, player-absent and at tick zero.
-- Existing running/player-present qualification workflows remain unchanged.
BEGIN;
CREATE OR REPLACE FUNCTION sw_training.record_opening_baseline_qualification_evidence(p_evidence_ref text, p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_award_decision_ref text, p_actor_ref text, p_source_ref text, p_idempotency_key text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_training', 'sw_governance', 'sw_runtime', 'sw_police'
AS $function$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_old sw_training.opening_baseline_qualification_evidence%ROWTYPE;
BEGIN
  IF p_evidence_ref IS NULL
     OR p_evidence_ref !~ '^BP32:OPENING-BASELINE:EVIDENCE:[A-Z0-9:_-]{2,160}$'
     OR p_personnel_id IS NULL
     OR p_qualification_ref IS NULL
     OR p_qualification_ref !~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'
     OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
     OR p_award_decision_ref IS NULL
     OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 160
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 8 AND 180
  THEN
    RAISE EXCEPTION 'invalid BP32 opening-baseline qualification evidence request';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT (
    (v_runtime.state=2 AND v_runtime.player_present AND v_runtime.world_tick=0)
    OR (
      v_runtime.state=0
      AND NOT v_runtime.player_present
      AND NOT v_runtime.bootstrap_open
      AND v_runtime.world_tick=0
      AND p_actor_ref='domain:opening-establishment'
      AND p_evidence_ref LIKE 'BP32:OPENING-BASELINE:EVIDENCE:SWPSEED-%:SWPS-QUAL-%'
      AND p_award_decision_ref='BP30:OPENING:DECISION:QUALIFICATION_AWARD:'||p_qualification_ref
      AND p_source_ref LIKE 'BP32:OPENING-BASELINE:EVIDENCE-SOURCE:SWPSEED-%:SWPS-QUAL-%'
      AND p_idempotency_key LIKE 'BP32:OPENING-BASELINE:EVIDENCE-IDEM:SWPSEED-%:SWPS-QUAL-%'
      AND p_evidence_ref LIKE '%'||':'||p_qualification_ref
      AND p_source_ref LIKE '%'||':'||p_qualification_ref
      AND p_idempotency_key LIKE '%'||':'||p_qualification_ref
      AND EXISTS (
        SELECT 1 FROM sw_police.personnel p
        WHERE p.personnel_id=p_personnel_id
          AND p.personnel_category='sworn_officer'
          AND p.source_ref='SW-OPENING-POLICE-PERSONNEL-V1:'||
            split_part(split_part(p_evidence_ref,'BP32:OPENING-BASELINE:EVIDENCE:',2),':',1)
      )
    )
  ) THEN
    RAISE EXCEPTION 'opening-baseline qualification evidence requires either running player-present tick zero or the approved stopped, player-absent NPC opening baseline at tick zero';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_police.personnel p WHERE p.personnel_id=p_personnel_id
  ) THEN
    RAISE EXCEPTION 'opening-baseline qualification evidence recipient is not canonical personnel';
  END IF;

  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition d
    WHERE d.qualification_ref=p_qualification_ref
      AND d.qualification_version=p_qualification_version
      AND d.effective_from_tick=0
      AND d.approval_decision_ref IS NOT NULL
      AND sw_governance.decision_authorises(
        d.approval_decision_ref,d.approver_ref,'qualification_definition',
        'qualification',p_qualification_ref,0
      )
  ) THEN
    RAISE EXCEPTION 'opening-baseline evidence requires a current BP30-approved qualification definition';
  END IF;

  IF NOT sw_governance.decision_authorises(
    p_award_decision_ref,p_actor_ref,'qualification_award',
    'qualification',p_qualification_ref,0
  ) THEN
    RAISE EXCEPTION 'opening-baseline evidence requires the matching BP30 qualification-award decision';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP32:OPENING-EVIDENCE:'||p_idempotency_key,0));
  SELECT * INTO v_old
  FROM sw_training.opening_baseline_qualification_evidence
  WHERE evidence_ref=p_evidence_ref OR idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF ROW(v_old.evidence_ref,v_old.personnel_id,v_old.qualification_ref,
           v_old.qualification_version,v_old.award_decision_ref,v_old.actor_ref,
           v_old.source_ref,v_old.idempotency_key)
       IS DISTINCT FROM
       ROW(p_evidence_ref,p_personnel_id,p_qualification_ref,
           p_qualification_version,p_award_decision_ref,p_actor_ref,
           p_source_ref,p_idempotency_key) THEN
      RAISE EXCEPTION 'opening-baseline qualification evidence replay conflicts with original evidence';
    END IF;
    RETURN v_old.evidence_ref;
  END IF;

  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,
    award_decision_ref,provenance,effective_tick,actor_ref,source_ref,idempotency_key
  ) VALUES(
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
    p_award_decision_ref,'opening_baseline',0,p_actor_ref,p_source_ref,p_idempotency_key
  );
  RETURN p_evidence_ref;
END
$function$
;
CREATE OR REPLACE FUNCTION sw_training.record_qualification_award(p_award_ref text, p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_issuer_ref text, p_award_decision_ref text, p_approver_ref text, p_effective_from_tick bigint, p_valid_to_tick bigint, p_evidence_ref text, p_source_ref text, p_idempotency_key text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_training', 'sw_governance', 'sw_runtime', 'sw_police'
AS $function$
DECLARE v_runtime sw_runtime.state%ROWTYPE;
 v_def sw_training.qualification_definition%ROWTYPE;
 v_old sw_training.qualification_award_authority%ROWTYPE;
 v_tick bigint;
BEGIN
 IF p_award_ref IS NULL OR p_award_ref !~ '^BP32:[A-Z0-9:_-]{2,150}$'
 OR p_personnel_id IS NULL OR p_qualification_ref IS NULL
 OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
 OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
 OR length(btrim(coalesce(p_evidence_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 160 THEN
   RAISE EXCEPTION 'invalid BP32 qualification award request';
 END IF;
 SELECT * INTO STRICT v_runtime FROM sw_runtime.state
 WHERE singleton=1 FOR UPDATE;
 IF v_runtime.state=2 AND v_runtime.player_present THEN
   v_tick:=v_runtime.world_tick;
 ELSIF v_runtime.state=0 AND NOT v_runtime.player_present
       AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0
       AND p_effective_from_tick=0
       AND p_approver_ref='domain:opening-establishment'
       AND p_award_decision_ref='BP30:OPENING:DECISION:QUALIFICATION_AWARD:'||p_qualification_ref
       AND EXISTS (
         SELECT 1
         FROM sw_training.opening_baseline_qualification_evidence e
         JOIN sw_police.personnel p ON p.personnel_id=e.personnel_id
         WHERE e.evidence_ref=p_evidence_ref
           AND e.personnel_id=p_personnel_id
           AND e.qualification_ref=p_qualification_ref
           AND e.qualification_version=p_qualification_version
           AND e.award_decision_ref=p_award_decision_ref
           AND e.actor_ref=p_approver_ref
           AND e.provenance='opening_baseline'
           AND e.source_ref LIKE 'BP32:OPENING-BASELINE:EVIDENCE-SOURCE:SWPSEED-%:SWPS-QUAL-%'
           AND p.personnel_category='sworn_officer'
           AND p.source_ref='SW-OPENING-POLICE-PERSONNEL-V1:'||
             split_part(split_part(e.evidence_ref,'BP32:OPENING-BASELINE:EVIDENCE:',2),':',1)
           AND p_source_ref='BP32:OPENING-BASELINE:AWARD:'||
             split_part(split_part(e.evidence_ref,'BP32:OPENING-BASELINE:EVIDENCE:',2),':',1)||':'||p_qualification_ref
           AND p_idempotency_key=p_source_ref
       ) THEN
   v_tick:=0;
 ELSE
   RAISE EXCEPTION 'BP32 qualification award requires a running player-present world or the approved stopped, player-absent NPC opening baseline at tick zero';
 END IF;
 IF p_effective_from_tick<v_tick THEN
   RAISE EXCEPTION 'BP32 qualification award cannot be backdated before current simulation tick';
 END IF;
 PERFORM 1 FROM sw_police.personnel WHERE personnel_id=p_personnel_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'BP32 award recipient is not canonical police personnel'; END IF;
 SELECT * INTO STRICT v_def FROM sw_training.qualification_definition
 WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
 AND issuer_ref=p_issuer_ref AND effective_from_tick<=p_effective_from_tick
 AND (effective_to_tick IS NULL OR p_effective_from_tick<effective_to_tick);
 IF NOT sw_governance.decision_authorises(
   v_def.approval_decision_ref,v_def.approver_ref,'qualification_definition',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 qualification definition approval is no longer effective'; END IF;
 IF NOT sw_governance.decision_authorises(
   p_award_decision_ref,p_approver_ref,'qualification_award',
   'qualification',p_qualification_ref,p_effective_from_tick
 ) THEN RAISE EXCEPTION 'BP32 award requires effective BP30 qualification_award approval'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP32:AWARD:'||p_idempotency_key,0));
 SELECT * INTO v_old FROM sw_training.qualification_award_authority
 WHERE idempotency_key=p_idempotency_key OR award_ref=p_award_ref;
 IF FOUND THEN
   IF ROW(v_old.award_ref,v_old.personnel_id,v_old.qualification_ref,v_old.qualification_version,
     v_old.issuer_ref,v_old.authority_decision_ref,v_old.approver_ref,v_old.effective_from_tick,
     v_old.valid_to_tick,v_old.evidence_ref,v_old.source_ref,v_old.idempotency_key)
    IS DISTINCT FROM ROW(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,
     p_issuer_ref,p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
     p_evidence_ref,p_source_ref,p_idempotency_key) THEN
     RAISE EXCEPTION 'BP32 award idempotency replay conflicts with original award';
   END IF;
   RETURN v_old.award_ref;
 END IF;
 INSERT INTO sw_training.qualification_award_authority(
  award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
  authority_decision_ref,approver_ref,effective_from_tick,valid_to_tick,
  evidence_ref,source_ref,idempotency_key
 ) VALUES(p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
  p_award_decision_ref,p_approver_ref,p_effective_from_tick,p_valid_to_tick,
  p_evidence_ref,p_source_ref,p_idempotency_key);
 RETURN p_award_ref;
END
$function$
;
GRANT USAGE ON SCHEMA sw_training TO sw_police_personnel_owner;
GRANT SELECT ON TABLE sw_training.qualification_award_authority TO sw_police_personnel_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_personnel_owner','sw_training.qualification_award_authority','SELECT') THEN
    RAISE EXCEPTION 'BP06 personnel owner must read BP32 approved qualification award authority rows';
  END IF;
END
$verify$;
COMMIT;

-- BP07 confidential promotion-panel evidence is stored separately from the
-- player-facing career history and is readable only through BP42 session grants.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES(
  'CAREER_PROMOTION_PANEL_RECORD_RECORDED',
  'Confidential promotion panel evidence recorded'
)
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.career_promotion_panel_record (
  panel_record_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  eligibility_snapshot_id uuid NOT NULL
    REFERENCES sw_police.career_eligibility_snapshot(eligibility_snapshot_id),
  record_type text NOT NULL CHECK(length(record_type) BETWEEN 1 AND 80),
  record_content jsonb NOT NULL CHECK(jsonb_typeof(record_content)='object'),
  classification text NOT NULL DEFAULT 'confidential'
    CHECK(classification='confidential'),
  recorded_tick bigint NOT NULL CHECK(recorded_tick>=0),
  source_event_id bigint NOT NULL UNIQUE
    REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL CHECK(length(actor_ref) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK(length(authority_ref) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(source_ref) BETWEEN 1 AND 180),
  idempotency_key text NOT NULL UNIQUE CHECK(length(idempotency_key) BETWEEN 1 AND 170),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION sw_police.record_career_promotion_panel_record(
  p_eligibility_snapshot_id uuid,
  p_record_type text,
  p_record_content jsonb,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $panel$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_snapshot sw_police.career_eligibility_snapshot%ROWTYPE;
  v_event_type integer;
  v_event_id bigint;
  v_person_id integer;
  v_record_id uuid;
  v_existing sw_police.career_promotion_panel_record%ROWTYPE;
BEGIN
  IF p_eligibility_snapshot_id IS NULL
     OR length(btrim(coalesce(p_record_type,''))) NOT BETWEEN 1 AND 80
     OR jsonb_typeof(coalesce(p_record_content,'null'::jsonb))<>'object'
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 180
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 170 THEN
    RAISE EXCEPTION 'confidential promotion panel record requires a snapshot and complete provenance';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'promotion panel records require a running player-present simulation';
  END IF;
  SELECT * INTO STRICT v_snapshot
  FROM sw_police.career_eligibility_snapshot
  WHERE eligibility_snapshot_id=p_eligibility_snapshot_id;
  SELECT person_id INTO STRICT v_person_id
  FROM sw_police.personnel
  WHERE personnel_id=v_snapshot.personnel_id;

  SELECT * INTO v_existing
  FROM sw_police.career_promotion_panel_record
  WHERE idempotency_key=p_idempotency_key OR source_ref=p_source_ref;
  IF FOUND THEN
    IF v_existing.eligibility_snapshot_id<>p_eligibility_snapshot_id
       OR v_existing.record_type<>p_record_type
       OR v_existing.record_content<>p_record_content
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.idempotency_key<>p_idempotency_key THEN
      RAISE EXCEPTION 'promotion panel record replay conflicts with its original content';
    END IF;
    RETURN v_existing.panel_record_id;
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='CAREER_PROMOTION_PANEL_RECORD_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES(
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'eligibility_snapshot_id',p_eligibility_snapshot_id,
      'record_type',p_record_type,
      'classification','confidential',
      'reason',p_reason
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_promotion_panel_record(
    eligibility_snapshot_id,record_type,record_content,recorded_tick,
    source_event_id,actor_ref,authority_ref,source_ref,idempotency_key
  ) VALUES(
    p_eligibility_snapshot_id,p_record_type,p_record_content,v_runtime.world_tick,
    v_event_id,p_actor_ref,p_authority_ref,p_source_ref,p_idempotency_key
  ) RETURNING panel_record_id INTO v_record_id;

  RETURN v_record_id;
END
$panel$;

CREATE FUNCTION sw_police.career_promotion_panel_record_for_session(
  p_session_id uuid,
  p_panel_record_id uuid,
  p_purpose text
) RETURNS TABLE(
  panel_record_id uuid,
  eligibility_snapshot_id uuid,
  record_type text,
  record_content jsonb,
  classification text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth
AS $panel$
DECLARE
  v_session sw_auth.session%ROWTYPE;
  v_record sw_police.career_promotion_panel_record%ROWTYPE;
  v_allow boolean:=false;
  v_deny boolean:=false;
  v_resource text;
  v_audit_policy_version text;
BEGIN
  IF p_session_id IS NULL OR p_panel_record_id IS NULL
     OR length(btrim(coalesce(p_purpose,''))) NOT BETWEEN 1 AND 120 THEN
    RETURN;
  END IF;

  SELECT * INTO v_session
  FROM sw_auth.session
  WHERE session_id=p_session_id
    AND status='active'
    AND revoked_at IS NULL
    AND expires_at>statement_timestamp();

  v_resource:='promotion-panel/'||p_panel_record_id::text;
  IF FOUND THEN
    SELECT coalesce(bool_or(g.effect='allow'),false),
           coalesce(bool_or(g.effect='deny'),false)
      INTO v_allow,v_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,'read_promotion_panel_record',v_resource,p_purpose,statement_timestamp()
    ) g;
  END IF;

  v_audit_policy_version:=v_session.policy_version;
  IF v_audit_policy_version IS NULL THEN
    SELECT policy_version INTO v_audit_policy_version
    FROM sw_auth.policy_version WHERE active;
  END IF;
  IF v_audit_policy_version IS NULL THEN
    RAISE EXCEPTION 'BP42 audit cannot proceed without an active policy version';
  END IF;

  INSERT INTO sw_auth.audit(
    decided_at,principal_id,session_id,action,resource,purpose,
    allowed,reason,policy_version,correlation_id
  ) VALUES(
    statement_timestamp(),v_session.principal_id,v_session.session_id,
    'read_promotion_panel_record',v_resource,p_purpose,
    coalesce(v_allow AND NOT v_deny,false),
    CASE
      WHEN v_session.session_id IS NULL THEN 'session missing, expired or revoked'
      WHEN v_deny THEN 'explicit BP42 deny grant'
      WHEN NOT v_allow THEN 'no matching BP42 allow grant'
      ELSE 'BP42 allow grant'
    END,
    v_audit_policy_version,p_panel_record_id
  );

  IF NOT coalesce(v_allow AND NOT v_deny,false) THEN
    RETURN;
  END IF;

  SELECT * INTO STRICT v_record
  FROM sw_police.career_promotion_panel_record
  WHERE career_promotion_panel_record.panel_record_id=p_panel_record_id;

  RETURN QUERY SELECT
    v_record.panel_record_id,v_record.eligibility_snapshot_id,
    v_record.record_type,v_record.record_content,v_record.classification;
END
$panel$;

REVOKE ALL ON sw_police.career_promotion_panel_record
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_career_promotion_panel_record(uuid,text,jsonb,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.career_promotion_panel_record_for_session(uuid,uuid,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;

GRANT EXECUTE ON FUNCTION sw_police.record_career_promotion_panel_record(uuid,text,jsonb,text,text,text,text,text)
  TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.career_promotion_panel_record_for_session(uuid,uuid,text)
  TO sw_game_command,sw_game_readonly;

COMMENT ON TABLE sw_police.career_promotion_panel_record IS
  'Confidential promotion-panel deliberation/evidence records. Game roles have no direct table access; BP42 session permission is required through the audited reader.';
COMMENT ON FUNCTION sw_police.career_promotion_panel_record_for_session(uuid,uuid,text) IS
  'Returns confidential promotion panel evidence only after BP42 matching_permission_grants permits the session, and records both allowed and denied attempts in sw_auth.audit.';

COMMIT;

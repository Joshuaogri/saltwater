-- Preserve the BP30 decision reference on a BP32 award when it is published into BP06.
-- The BP32 award itself remains the source_ref; authority_ref retains the exact BP30 approval
-- decision required by the BP32 exact-award trigger.
BEGIN;

CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,
  p_qualification_ref text,
  p_qualification_version text,
  p_issuer_ref text,
  p_verification_status text,
  p_effective_from_tick bigint,
  p_valid_to_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp06$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.personnel_qualification_reference%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_record_id bigint;
BEGIN
  IF p_personnel_id IS NULL
     OR p_qualification_ref IS NULL OR p_qualification_ref !~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'
     OR length(btrim(coalesce(p_qualification_version,''))) NOT BETWEEN 1 AND 40
     OR length(btrim(coalesce(p_issuer_ref,''))) NOT BETWEEN 1 AND 160
     OR p_verification_status IS NULL OR p_verification_status NOT IN ('verified','unverified','suspended','revoked','expired')
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR p_authority_ref IS NULL
     OR NOT (p_authority_ref LIKE 'BP32:%' OR p_authority_ref LIKE 'BP30:%')
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 5 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR p_source_ref IS NULL OR p_source_ref NOT LIKE 'BP32:%'
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 5 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 180 THEN
    RAISE EXCEPTION 'qualification reference requires a BP32 award source, BP30/BP32 authority reference and complete bounded provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp06:qualification:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing FROM sw_police.personnel_qualification_reference
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.qualification_ref<>p_qualification_ref
       OR v_existing.qualification_version<>p_qualification_version
       OR v_existing.issuer_ref<>p_issuer_ref
       OR v_existing.verification_status<>p_verification_status
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.valid_to_tick IS DISTINCT FROM p_valid_to_tick
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason THEN
      RAISE EXCEPTION 'qualification reference idempotency key conflicts with a different outcome';
    END IF;
    RETURN v_existing.qualification_record_id;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state
  WHERE singleton=1 FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'qualification reference recording requires a running, player-present simulation';
  END IF;
  IF p_effective_from_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'qualification reference cannot be backdated before the current simulation tick';
  END IF;

  SELECT * INTO v_personnel FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'qualification reference personnel does not exist'; END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='PERSONNEL_QUALIFICATION_REFERENCE_RECORDED';
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','personnel_qualification_reference_recorded',
      'personnel_id',p_personnel_id,
      'qualification_ref',p_qualification_ref,
      'qualification_version',p_qualification_version,
      'issuer_ref',p_issuer_ref,
      'verification_status',p_verification_status,
      'effective_from_tick',p_effective_from_tick,
      'valid_to_tick',p_valid_to_tick,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'reason',p_reason,'source_ref',p_source_ref
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.personnel_qualification_reference(
    personnel_id,qualification_ref,qualification_version,issuer_ref,
    verification_status,effective_from_tick,valid_to_tick,source_event_id,
    actor_ref,authority_ref,reason,source_ref,idempotency_key
  ) VALUES (
    p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_verification_status,p_effective_from_tick,p_valid_to_tick,v_event_id,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref,p_idempotency_key
  ) RETURNING qualification_record_id INTO v_record_id;

  RETURN v_record_id;
END
$bp06$;

REVOKE ALL ON FUNCTION sw_police.record_personnel_qualification_reference(
 uuid,text,text,text,text,bigint,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_personnel_qualification_reference(
 uuid,text,text,text,text,bigint,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;

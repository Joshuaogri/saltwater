-- BP06 canonical personnel qualification-reference record and controlled writer.
-- BP32 owns qualification definitions/awards; BP06 owns the personnel-history reference.
BEGIN;

CREATE TABLE sw_police.personnel_qualification_reference (
  qualification_record_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  qualification_ref text NOT NULL CHECK (qualification_ref ~ '^SWPS-QUAL-[A-Z0-9-]{2,80}$'),
  qualification_version text NOT NULL CHECK (length(btrim(qualification_version)) BETWEEN 1 AND 40),
  issuer_ref text NOT NULL CHECK (length(btrim(issuer_ref)) BETWEEN 1 AND 160),
  verification_status text NOT NULL CHECK (verification_status IN ('verified','unverified','suspended','revoked','expired')),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick>=0),
  valid_to_tick bigint CHECK (valid_to_tick IS NULL OR valid_to_tick>=effective_from_tick),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK (
    length(btrim(authority_ref)) BETWEEN 5 AND 200
    AND (authority_ref LIKE 'BP32:%' OR authority_ref LIKE 'BP30:%')
  ),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  source_ref text NOT NULL UNIQUE CHECK (
    length(btrim(source_ref)) BETWEEN 5 AND 200 AND source_ref LIKE 'BP32:%'
  ),
  idempotency_key text NOT NULL UNIQUE CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 180),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE FUNCTION sw_police.prevent_personnel_qualification_reference_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $immutable$
BEGIN
  RAISE EXCEPTION 'personnel qualification references are append-only; record a new status reference instead';
END
$immutable$;

CREATE TRIGGER personnel_qualification_reference_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_qualification_reference
FOR EACH ROW EXECUTE FUNCTION sw_police.prevent_personnel_qualification_reference_mutation();

CREATE TRIGGER personnel_qualification_reference_no_truncate
BEFORE TRUNCATE ON sw_police.personnel_qualification_reference
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.prevent_personnel_qualification_reference_mutation();

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('PERSONNEL_QUALIFICATION_REFERENCE_RECORDED','A BP32 qualification reference was recorded against a police personnel dossier')
ON CONFLICT (event_code) DO NOTHING;

DO $event_type_check$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM sw_core.event_type
    WHERE event_code='PERSONNEL_QUALIFICATION_REFERENCE_RECORDED'
      AND description='A BP32 qualification reference was recorded against a police personnel dossier'
  ) THEN
    RAISE EXCEPTION 'BP06 qualification event type exists with an unexpected description';
  END IF;
END
$event_type_check$;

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

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp06:qualification:'||p_idempotency_key,0));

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
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR v_runtime.bootstrap_open THEN
    RAISE EXCEPTION 'qualification reference recording requires a running, player-present, post-bootstrap simulation';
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
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_personnel.person_id::text,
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

REVOKE ALL ON TABLE sw_police.personnel_qualification_reference FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.prevent_personnel_qualification_reference_mutation() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_personnel_qualification_reference(
 uuid,text,text,text,text,bigint,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_personnel_qualification_reference(
 uuid,text,text,text,text,bigint,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;

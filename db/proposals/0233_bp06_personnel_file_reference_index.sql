-- BP06 minimal logical personnel-file index.
-- Stores metadata and typed owner references only; never duplicates document payloads.
-- BP03/BP31/BP32/BP33/BP38 and other domains remain authoritative for their records.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PERSONNEL_FILE_REFERENCE_RECORDED','An authorised metadata-only reference was added to a personnel file')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.personnel_file_reference (
  file_reference_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  section_code text NOT NULL CHECK(section_code IN (
    'identity_appointment','service_history','rank_position','assignments_secondments',
    'qualifications_training','commendations','conduct_outcomes','leave_availability',
    'issued_property','notices_acknowledgements','separation_retirement','restricted_annex'
  )),
  reference_type text NOT NULL CHECK(length(btrim(reference_type)) BETWEEN 1 AND 80),
  owner_domain text NOT NULL CHECK(owner_domain IN (
    'bp03','bp05','bp06','bp07','bp08','bp09','bp30','bp31','bp32','bp33','bp34','bp38','bp39','bp42'
  )),
  owner_record_ref text NOT NULL CHECK(length(btrim(owner_record_ref)) BETWEEN 3 AND 200),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  reference_status text NOT NULL CHECK(reference_status IN (
    'current','superseded','disputed','missing','unverified'
  )),
  version integer NOT NULL CHECK(version>=1),
  access_classification text NOT NULL CHECK(access_classification IN (
    'directory','service','management','restricted','highly_restricted','audit'
  )),
  retention_policy_ref text NOT NULL CHECK(length(btrim(retention_policy_ref)) BETWEEN 1 AND 200),
  integrity_ref text NOT NULL CHECK(length(btrim(integrity_ref)) BETWEEN 1 AND 200),
  related_event_id bigint REFERENCES sw_core.simulation_event(event_id),
  event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 3 AND 200),
  actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 160),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 500),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 3 AND 160),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(personnel_id,owner_domain,owner_record_ref,version)
);

CREATE INDEX personnel_file_reference_lookup_idx
  ON sw_police.personnel_file_reference(personnel_id,effective_tick DESC,section_code);

CREATE FUNCTION sw_police.reject_personnel_file_reference_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'BP06 personnel-file references are append-only; add a superseding reference';
END
$guard$;

CREATE TRIGGER personnel_file_reference_append_only
BEFORE UPDATE OR DELETE ON sw_police.personnel_file_reference
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_file_reference_mutation();

CREATE FUNCTION sw_police.record_personnel_file_reference(
  p_session_id uuid,
  p_personnel_id uuid,
  p_section_code text,
  p_reference_type text,
  p_owner_domain text,
  p_owner_record_ref text,
  p_effective_tick bigint,
  p_reference_status text,
  p_version integer,
  p_access_classification text,
  p_retention_policy_ref text,
  p_integrity_ref text,
  p_related_event_id bigint,
  p_source_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime,sw_core
AS $bp06_file_write$
DECLARE
  v_tick bigint;
  v_allow boolean;
  v_deny boolean;
  v_existing sw_police.personnel_file_reference%ROWTYPE;
  v_event bigint;
  v_id uuid:=gen_random_uuid();
BEGIN
  IF p_session_id IS NULL OR p_personnel_id IS NULL
     OR p_section_code NOT IN (
       'identity_appointment','service_history','rank_position','assignments_secondments',
       'qualifications_training','commendations','conduct_outcomes','leave_availability',
       'issued_property','notices_acknowledgements','separation_retirement','restricted_annex'
     )
     OR p_owner_domain NOT IN (
       'bp03','bp05','bp06','bp07','bp08','bp09','bp30','bp31','bp32','bp33','bp34','bp38','bp39','bp42'
     )
     OR p_reference_status NOT IN ('current','superseded','disputed','missing','unverified')
     OR p_access_classification NOT IN ('directory','service','management','restricted','highly_restricted','audit')
     OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_version IS NULL OR p_version<1
     OR length(btrim(coalesce(p_reference_type,''))) NOT BETWEEN 1 AND 80
     OR length(btrim(coalesce(p_owner_record_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_retention_policy_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_integrity_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 3 AND 160 THEN
    RAISE EXCEPTION 'BP06 file reference requires supported metadata and bounded provenance';
  END IF;

  SELECT world_tick INTO STRICT v_tick
  FROM sw_runtime.state
  WHERE singleton=1 AND state=2 AND player_present
  FOR UPDATE;
  IF p_effective_tick>v_tick THEN
    RAISE EXCEPTION 'BP06 file reference cannot be effective after the current simulation tick';
  END IF;

  SELECT count(*) FILTER(WHERE g.effect='allow')>0,
         count(*) FILTER(WHERE g.effect='deny')>0
    INTO v_allow,v_deny
  FROM sw_auth.matching_permission_grants(
    p_session_id,'manage_personnel_file_reference',
    'personnel/'||p_personnel_id::text||'/file',
    'personnel_management',statement_timestamp()
  ) g;
  IF NOT v_allow OR v_deny THEN
    RAISE EXCEPTION 'BP42 denied personnel-file reference management';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.personnel_file_reference
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id=p_personnel_id
       AND v_existing.section_code=p_section_code
       AND v_existing.reference_type=p_reference_type
       AND v_existing.owner_domain=p_owner_domain
       AND v_existing.owner_record_ref=p_owner_record_ref
       AND v_existing.effective_tick=p_effective_tick
       AND v_existing.reference_status=p_reference_status
       AND v_existing.version=p_version
       AND v_existing.access_classification=p_access_classification
       AND v_existing.retention_policy_ref=p_retention_policy_ref
       AND v_existing.integrity_ref=p_integrity_ref
       AND v_existing.related_event_id IS NOT DISTINCT FROM p_related_event_id
       AND v_existing.source_ref=p_source_ref
       AND v_existing.actor_ref=p_actor_ref
       AND v_existing.authority_ref=p_authority_ref
       AND v_existing.reason=p_reason THEN
      RETURN v_existing.file_reference_id;
    END IF;
    RAISE EXCEPTION 'BP06 file-reference idempotency key conflicts with different metadata';
  END IF;

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,source_ref,attributes,idempotency_key
  )
  SELECT et.event_type_id,clock_timestamp(),v_tick,'person',p.person_id,
    p_source_ref,
    jsonb_build_object(
      'personnel_id',p_personnel_id,'section_code',p_section_code,
      'reference_type',p_reference_type,'owner_domain',p_owner_domain,
      'owner_record_ref',p_owner_record_ref,'effective_tick',p_effective_tick,
      'reference_status',p_reference_status,'version',p_version,
      'access_classification',p_access_classification,
      'retention_policy_ref',p_retention_policy_ref,'integrity_ref',p_integrity_ref,
      'related_event_id',p_related_event_id,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'reason',p_reason
    ),
    'BP06:PERSONNEL-FILE-REFERENCE:'||p_idempotency_key
  FROM sw_core.event_type et
  JOIN sw_police.personnel p ON p.personnel_id=p_personnel_id
  WHERE et.event_code='PERSONNEL_FILE_REFERENCE_RECORDED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'BP06 personnel-file reference event type is missing'; END IF;

  INSERT INTO sw_police.personnel_file_reference(
    file_reference_id,personnel_id,section_code,reference_type,owner_domain,
    owner_record_ref,effective_tick,reference_status,version,access_classification,
    retention_policy_ref,integrity_ref,related_event_id,event_id,source_ref,
    actor_ref,authority_ref,reason,idempotency_key
  ) VALUES (
    v_id,p_personnel_id,p_section_code,p_reference_type,p_owner_domain,
    p_owner_record_ref,p_effective_tick,p_reference_status,p_version,p_access_classification,
    p_retention_policy_ref,p_integrity_ref,p_related_event_id,v_event,p_source_ref,
    p_actor_ref,p_authority_ref,p_reason,p_idempotency_key
  );
  RETURN v_id;
END
$bp06_file_write$;

CREATE FUNCTION sw_police.personnel_file_index_at_tick(
  p_session_id uuid,p_personnel_id uuid,p_tick bigint
) RETURNS TABLE(
  file_reference_id uuid,section_code text,reference_type text,
  owner_domain text,owner_record_ref text,effective_tick bigint,
  reference_status text,version integer,access_classification text,
  retention_policy_ref text,integrity_ref text,related_event_id bigint,
  source_ref text,actor_ref text,authority_ref text,reason text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_runtime
AS $bp06_file_read$
  WITH decision AS (
    SELECT count(*) FILTER(WHERE g.effect='allow')>0 AS has_allow,
           count(*) FILTER(WHERE g.effect='deny')>0 AS has_deny
    FROM sw_auth.matching_permission_grants(
      p_session_id,'read_restricted_personnel_file',
      'personnel/'||p_personnel_id::text||'/restricted',
      'personnel_management',statement_timestamp()
    ) g
  ), current_tick AS (
    SELECT world_tick FROM sw_runtime.state WHERE singleton=1
  )
  SELECT f.file_reference_id,f.section_code,f.reference_type,f.owner_domain,
         f.owner_record_ref,f.effective_tick,f.reference_status,f.version,
         f.access_classification,f.retention_policy_ref,f.integrity_ref,
         f.related_event_id,f.source_ref,f.actor_ref,f.authority_ref,f.reason
  FROM sw_police.personnel_file_reference f
  CROSS JOIN decision d
  CROSS JOIN current_tick t
  WHERE p_session_id IS NOT NULL AND p_personnel_id IS NOT NULL
    AND p_tick>=0 AND p_tick=t.world_tick
    AND d.has_allow AND NOT d.has_deny
    AND f.personnel_id=p_personnel_id AND f.effective_tick<=p_tick
    AND NOT EXISTS (
      SELECT 1 FROM sw_player.identity_binding binding
      JOIN sw_police.personnel p ON p.person_id=binding.person_id
      WHERE p.personnel_id=f.personnel_id
    )
  ORDER BY f.section_code,f.effective_tick,f.version,f.file_reference_id
$bp06_file_read$;

REVOKE ALL ON sw_police.personnel_file_reference FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reject_personnel_file_reference_mutation() FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_personnel_file_reference(
  uuid,uuid,text,text,text,text,bigint,text,integer,text,text,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.personnel_file_index_at_tick(uuid,uuid,bigint)
  FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.record_personnel_file_reference(
  uuid,uuid,text,text,text,text,bigint,text,integer,text,text,text,bigint,text,text,text,text,text
) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.personnel_file_index_at_tick(uuid,uuid,bigint)
  TO sw_game_command;

COMMENT ON TABLE sw_police.personnel_file_reference IS
 'Metadata-only logical personnel-file index. Source documents and authoritative records remain with their owner domains; BP06 stores typed references, provenance, classification, version and integrity/retention pointers only.';

COMMIT;

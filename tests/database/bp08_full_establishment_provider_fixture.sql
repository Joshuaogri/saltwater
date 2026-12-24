-- Test-only provider interfaces for full BP08 opening-establishment disposable acceptance.
-- The BP07/BP06 writer bodies below are copied from the production owner functions;
-- the fixture supplies only their required schema and test authority dependencies.

DO $roles$
BEGIN
  CREATE ROLE sw_governance_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;
DO $roles$
BEGIN
  CREATE ROLE sw_training_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS sw_governance AUTHORIZATION sw_governance_owner;
CREATE SCHEMA IF NOT EXISTS sw_training AUTHORIZATION sw_training_owner;

SET ROLE sw_governance_owner;
CREATE TABLE IF NOT EXISTS sw_governance.authority_grant (
  authority_grant_id text PRIMARY KEY,
  grantor_ref text NOT NULL,
  recipient_ref text NOT NULL,
  authority_code text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  subdelegation_allowed boolean NOT NULL DEFAULT false,
  source_decision_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_governance.governance_decision (
  decision_id text PRIMARY KEY,
  decision_class text NOT NULL,
  decision_status text NOT NULL,
  proposer_ref text NOT NULL,
  approver_ref text NOT NULL,
  authority_grant_id text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_tick bigint NOT NULL,
  expires_tick bigint,
  rationale text NOT NULL,
  conditions jsonb NOT NULL DEFAULT '[]'::jsonb,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  p_decision_ref text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $fn$
  SELECT EXISTS(
    SELECT 1
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_ref
      AND d.decision_status='approved'
      AND d.decision_class=p_action
      AND d.approver_ref=p_actor_ref
      AND d.scope_kind=p_scope_kind AND d.scope_ref=p_scope_ref
      AND d.effective_tick<=p_tick
      AND (d.expires_tick IS NULL OR d.expires_tick>=p_tick)
      AND g.recipient_ref=p_actor_ref
      AND g.permitted_action=p_action
      AND g.scope_kind=p_scope_kind AND g.scope_ref=p_scope_ref
      AND g.effective_from_tick<=p_tick
      AND (g.effective_to_tick IS NULL OR g.effective_to_tick>=p_tick)
      AND NOT g.subdelegation_allowed
  )
$fn$;
RESET ROLE;

GRANT USAGE ON SCHEMA sw_governance,sw_police TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner;
CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,p_issuer_ref text,
  p_verification_status text,p_effective_from_tick bigint,p_valid_to_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint LANGUAGE sql AS $stub$ SELECT NULL::bigint $stub$;

SET ROLE sw_training_owner;
CREATE TABLE IF NOT EXISTS sw_training.qualification_definition (
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  qualification_title text NOT NULL,
  issuer_ref text NOT NULL,
  standard jsonb NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  PRIMARY KEY(qualification_ref,qualification_version)
);
CREATE TABLE IF NOT EXISTS sw_training.opening_baseline_qualification_evidence (
  evidence_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  provenance text NOT NULL,
  effective_tick bigint NOT NULL
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_award_authority (
  award_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  issuer_ref text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  evidence_ref text NOT NULL REFERENCES sw_training.opening_baseline_qualification_evidence(evidence_ref),
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_assessment_outcome (
  assessment_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  outcome text NOT NULL,
  effective_tick bigint NOT NULL
);

CREATE OR REPLACE FUNCTION sw_training.register_qualification_definition(
  p_qualification_ref text,p_qualification_version text,p_qualification_title text,
  p_issuer_ref text,p_standard jsonb,p_authority_ref text,p_actor_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_definition','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification definition lacks approved BP30 authority';
  END IF;
  INSERT INTO sw_training.qualification_definition(
    qualification_ref,qualification_version,qualification_title,issuer_ref,standard,
    authority_ref,actor_ref,effective_from_tick,effective_to_tick,source_ref
  ) VALUES (
    p_qualification_ref,p_qualification_version,p_qualification_title,p_issuer_ref,p_standard,
    p_authority_ref,p_actor_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref
  ) ON CONFLICT(qualification_ref,qualification_version) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition
    WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND qualification_title=p_qualification_title AND issuer_ref=p_issuer_ref
      AND standard=p_standard AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref
  ) THEN RAISE EXCEPTION 'qualification definition replay conflicts with existing content'; END IF;
  RETURN p_qualification_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  p_evidence_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_authority_ref text,p_actor_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,0) THEN
    RAISE EXCEPTION 'opening baseline evidence lacks approved BP30 award authority';
  END IF;
  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,authority_ref,
    actor_ref,source_ref,idempotency_key,provenance,effective_tick
  ) VALUES (
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_authority_ref,
    p_actor_ref,p_source_ref,p_idempotency_key,'opening_baseline',0
  ) ON CONFLICT(evidence_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
      AND provenance='opening_baseline' AND effective_tick=0
  ) THEN RAISE EXCEPTION 'opening baseline evidence replay conflicts with existing content'; END IF;
  RETURN p_evidence_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_qualification_award(
  p_award_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_issuer_ref text,p_authority_ref text,p_actor_ref text,p_evidence_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification award lacks approved BP30 authority';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
  ) THEN RAISE EXCEPTION 'qualification award has no matching opening baseline evidence'; END IF;
  INSERT INTO sw_training.qualification_award_authority(
    award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
    authority_ref,actor_ref,evidence_ref,effective_from_tick,effective_to_tick,source_ref,idempotency_key
  ) VALUES (
    p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_authority_ref,p_actor_ref,p_evidence_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref,p_idempotency_key
  ) ON CONFLICT(award_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority
    WHERE award_ref=p_award_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND issuer_ref=p_issuer_ref AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND evidence_ref=p_evidence_ref AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
  ) THEN RAISE EXCEPTION 'qualification award replay conflicts with existing content'; END IF;
  RETURN p_award_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.publish_qualification_award_to_bp06(
  p_award_ref text,p_reason text,p_source_ref text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_police
AS $fn$
DECLARE v_award sw_training.qualification_award_authority%ROWTYPE; v_record bigint;
BEGIN
  SELECT * INTO STRICT v_award FROM sw_training.qualification_award_authority
  WHERE award_ref=p_award_ref;
  SELECT sw_police.record_personnel_qualification_reference(
    v_award.personnel_id,v_award.qualification_ref,v_award.qualification_version,
    v_award.issuer_ref,'verified',v_award.effective_from_tick,v_award.effective_to_tick,
    v_award.actor_ref,v_award.authority_ref,p_reason,p_source_ref,v_award.idempotency_key
  ) INTO v_record;
  RETURN v_record;
END
$fn$;
RESET ROLE;

ALTER TABLE sw_police.personnel
  ADD COLUMN IF NOT EXISTS personnel_category text,
  ADD COLUMN IF NOT EXISTS service_classification text,
  ADD COLUMN IF NOT EXISTS service_number text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS created_by_ref text,
  ADD COLUMN IF NOT EXISTS created_tick bigint NOT NULL DEFAULT 0;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS source_ref text;
CREATE UNIQUE INDEX IF NOT EXISTS people_source_ref_uq
  ON sw_people.person(source_ref) WHERE source_ref IS NOT NULL;

ALTER TABLE sw_police.personnel_service_engagement
  ADD COLUMN IF NOT EXISTS appointment_type text DEFAULT 'substantive',
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text;

ALTER TABLE sw_police.career_episode
  ADD COLUMN IF NOT EXISTS career_track text DEFAULT 'sworn',
  ADD COLUMN IF NOT EXISTS career_state text DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS career_stage text DEFAULT 'established',
  ADD COLUMN IF NOT EXISTS effective_from_tick bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS effective_to_tick bigint;

ALTER TABLE sw_police.career_rank_assignment
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS rank_assignment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS decision_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_rank_assignment_idempotency_uq
  ON sw_police.career_rank_assignment(idempotency_key) WHERE idempotency_key IS NOT NULL;

ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN IF NOT EXISTS career_post_appointment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS position_id text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_id_uq
  ON sw_police.career_post_appointment(career_post_appointment_id);
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_source_uq
  ON sw_police.career_post_appointment(source_ref) WHERE source_ref IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_idempotency_uq
  ON sw_police.career_post_appointment(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS sw_police.career_event (
  career_event_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  career_episode_id uuid NOT NULL,
  event_kind text NOT NULL,
  effective_tick bigint NOT NULL,
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  event_id bigint NOT NULL UNIQUE,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE sw_police.career_event OWNER TO sw_police_career_owner;

ALTER TABLE sw_police.personnel_qualification_reference
  ADD COLUMN IF NOT EXISTS bp06_record_id bigint GENERATED BY DEFAULT AS IDENTITY,
  ADD COLUMN IF NOT EXISTS issuer_ref text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS actor_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS reason text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_bp06_record_uq
  ON sw_police.personnel_qualification_reference(bp06_record_id);
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_idempotency_uq
  ON sw_police.personnel_qualification_reference(idempotency_key) WHERE idempotency_key IS NOT NULL;

DROP FUNCTION IF EXISTS sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid);
CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog','sw_police'
AS $function$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.position_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick; END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$function$;


CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_issuer_ref text, p_verification_status text, p_effective_from_tick bigint, p_valid_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_runtime', 'sw_core'
AS $function$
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
    RETURN v_existing.bp06_record_id;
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
  ) RETURNING bp06_record_id INTO v_record_id;

  RETURN v_record_id;
END
$function$;

ALTER FUNCTION sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_personnel_owner;
CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(p_personnel_id uuid, p_post_id text, p_effective_from_tick bigint, p_effective_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_core', 'sw_runtime', 'sw_auth'
AS $function$
DECLARE
  v_tick bigint; v_state smallint; v_bootstrap boolean; v_player_present boolean;
  v_person_id integer; v_personnel_category text; v_service_state text;
  v_episode record; v_post record; v_rank_order smallint;
  v_appointment_id uuid; v_event_type_id smallint; v_event_id bigint;
  v_event record; v_existing record; v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'NPC post appointment requires a valid personnel, interval and complete authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:post:'||p_post_id,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:personnel:'||p_personnel_id::text,0));

  SELECT world_tick,state,bootstrap_open,player_present
    INTO STRICT v_tick,v_state,v_bootstrap,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'NPC post appointment cannot be backdated before the current world tick';
  END IF;
  IF NOT ((v_state=0 AND v_bootstrap AND p_effective_from_tick=0)
       OR (v_state=2 AND v_player_present)) THEN
    RAISE EXCEPTION 'NPC post appointment requires an active world or tick-zero bootstrap';
  END IF;

  SELECT event_id,source_ref,attributes INTO v_event
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_event.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_event.attributes->>'post_id' IS DISTINCT FROM p_post_id
       OR v_event.attributes->>'effective_from_tick' IS DISTINCT FROM p_effective_from_tick::text
       OR v_event.attributes->>'effective_to_tick' IS DISTINCT FROM p_effective_to_tick::text
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'BP07 post appointment idempotency key was reused for different input';
    END IF;
    v_appointment_id:=(v_event.attributes->>'career_post_appointment_id')::uuid;
    SELECT * INTO STRICT v_existing FROM sw_police.career_post_appointment
      WHERE career_post_appointment_id=v_appointment_id;
    RETURN v_appointment_id;
  END IF;

  SELECT p.person_id,s.personnel_category,s.service_state
    INTO STRICT v_person_id,v_personnel_category,v_service_state
  FROM sw_police.personnel p
  CROSS JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_effective_from_tick) s
  WHERE p.personnel_id=p_personnel_id;
  IF v_service_state<>'active' THEN
    RAISE EXCEPTION 'only an actively serving NPC may receive a post appointment';
  END IF;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player-bound personnel cannot be appointed by the NPC Director';
  END IF;

  SELECT c.* INTO STRICT v_episode
  FROM sw_police.career_episode c
  WHERE c.personnel_id=p_personnel_id
    AND c.career_state='active' AND c.career_status='active'
    AND c.effective_from_tick<=p_effective_from_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_from_tick)
  FOR SHARE;
  IF p_effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick<p_effective_to_tick THEN
    RAISE EXCEPTION 'career episode does not cover the requested post appointment interval';
  END IF;

  SELECT ap.post_status,ap.authorised_tick,ap.position_id,
         pd.position_type,pd.minimum_rank_order,pd.maximum_rank_order
    INTO STRICT v_post
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  WHERE ap.post_id=p_post_id
;
  IF v_post.authorised_tick>p_effective_from_tick
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post is not authorised and available at the requested tick';
  END IF;
  IF (v_episode.career_track='sworn' AND v_personnel_category<>'sworn_officer')
     OR (v_episode.career_track='civilian' AND v_personnel_category<>'civilian_employee')
     OR (v_episode.career_track='reserve' AND v_personnel_category<>'reserve') THEN
    RAISE EXCEPTION 'career track and BP06 personnel-service category do not agree';
  END IF;
  IF v_post.position_type='sworn' AND v_episode.career_track<>'sworn'
     OR v_post.position_type='civilian' AND v_episode.career_track<>'civilian' THEN
    RAISE EXCEPTION 'career track is not eligible for the post type';
  END IF;
  IF v_post.minimum_rank_order IS NOT NULL THEN
    SELECT rd.rank_order INTO v_rank_order
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    WHERE ra.career_episode_id=v_episode.career_episode_id
      AND ra.effective_from_tick<=p_effective_from_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_to_tick)
    ORDER BY ra.effective_from_tick DESC LIMIT 1;
    IF v_rank_order IS NULL OR v_rank_order NOT BETWEEN v_post.minimum_rank_order AND v_post.maximum_rank_order THEN
      RAISE EXCEPTION 'NPC rank is not eligible for the authorised post';
    END IF;
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(p_post_id,p_effective_from_tick,NULL);
  IF v_occupancy<>'vacant' THEN
    RAISE EXCEPTION 'authorised post % is not vacant at tick % (status=%)',p_post_id,p_effective_from_tick,v_occupancy;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment a
    WHERE (a.post_id=p_post_id OR a.career_episode_id=v_episode.career_episode_id)
      AND a.effective_from_tick<=COALESCE(p_effective_to_tick,9223372036854775807)
      AND COALESCE(a.effective_to_tick,9223372036854775807)>=p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'post or career episode has an overlapping appointment interval';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE source_ref=p_source_ref
            OR idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP07 appointment source/idempotency reference already exists without its event';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_effective_from_tick,
    'police_personnel',NULL,p_source_ref,
    jsonb_build_object(
      'career_post_appointment_id',v_appointment_id::text,
      'personnel_id',p_personnel_id::text,'post_id',p_post_id,
      'career_episode_id',v_episode.career_episode_id::text,
      'effective_from_tick',p_effective_from_tick::text,
      'effective_to_tick',p_effective_to_tick::text,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    career_post_appointment_id,career_episode_id,post_id,effective_from_tick,effective_to_tick,
    source_ref,authority_ref,position_appointment_id,career_id,personnel_id,position_id,
    appointment_type,source_event_id,idempotency_key
  ) VALUES (
    v_appointment_id,v_episode.career_episode_id,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_source_ref,p_authority_ref,v_appointment_id,v_episode.career_id,p_personnel_id,
    v_post.position_id,'substantive',v_event_id,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,reason,
    career_id,personnel_id,event_id,resulting_stage,resulting_status
  ) VALUES (
    v_episode.career_episode_id,'post_appointed',p_effective_from_tick,
    p_source_ref||':career-event',p_actor_ref,p_authority_ref,p_reason,
    v_episode.career_id,p_personnel_id,v_event_id,v_episode.career_stage,v_episode.career_status
  );
  RETURN v_appointment_id;
END
$function$

ALTER FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_career_owner;
ly provider interfaces for full BP08 opening-establishment disposable acceptance.
-- The BP07/BP06 writer bodies below are copied from the production owner functions;
-- the fixture supplies only their required schema and test authority dependencies.

DO $roles$
BEGIN
  CREATE ROLE sw_governance_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;
DO $roles$
BEGIN
  CREATE ROLE sw_training_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS sw_governance AUTHORIZATION sw_governance_owner;
CREATE SCHEMA IF NOT EXISTS sw_training AUTHORIZATION sw_training_owner;

SET ROLE sw_governance_owner;
CREATE TABLE IF NOT EXISTS sw_governance.authority_grant (
  authority_grant_id text PRIMARY KEY,
  grantor_ref text NOT NULL,
  recipient_ref text NOT NULL,
  authority_code text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  subdelegation_allowed boolean NOT NULL DEFAULT false,
  source_decision_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_governance.governance_decision (
  decision_id text PRIMARY KEY,
  decision_class text NOT NULL,
  decision_status text NOT NULL,
  proposer_ref text NOT NULL,
  approver_ref text NOT NULL,
  authority_grant_id text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_tick bigint NOT NULL,
  expires_tick bigint,
  rationale text NOT NULL,
  conditions jsonb NOT NULL DEFAULT '[]'::jsonb,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  p_decision_ref text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $fn$
  SELECT EXISTS(
    SELECT 1
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_ref
      AND d.decision_status='approved'
      AND d.decision_class=p_action
      AND d.approver_ref=p_actor_ref
      AND d.scope_kind=p_scope_kind AND d.scope_ref=p_scope_ref
      AND d.effective_tick<=p_tick
      AND (d.expires_tick IS NULL OR d.expires_tick>=p_tick)
      AND g.recipient_ref=p_actor_ref
      AND g.permitted_action=p_action
      AND g.scope_kind=p_scope_kind AND g.scope_ref=p_scope_ref
      AND g.effective_from_tick<=p_tick
      AND (g.effective_to_tick IS NULL OR g.effective_to_tick>=p_tick)
      AND NOT g.subdelegation_allowed
  )
$fn$;
RESET ROLE;

GRANT USAGE ON SCHEMA sw_governance,sw_police TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner;
CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,p_issuer_ref text,
  p_verification_status text,p_effective_from_tick bigint,p_valid_to_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint LANGUAGE sql AS $stub$ SELECT NULL::bigint $stub$;

SET ROLE sw_training_owner;
CREATE TABLE IF NOT EXISTS sw_training.qualification_definition (
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  qualification_title text NOT NULL,
  issuer_ref text NOT NULL,
  standard jsonb NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  PRIMARY KEY(qualification_ref,qualification_version)
);
CREATE TABLE IF NOT EXISTS sw_training.opening_baseline_qualification_evidence (
  evidence_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  provenance text NOT NULL,
  effective_tick bigint NOT NULL
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_award_authority (
  award_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  issuer_ref text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  evidence_ref text NOT NULL REFERENCES sw_training.opening_baseline_qualification_evidence(evidence_ref),
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_assessment_outcome (
  assessment_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  outcome text NOT NULL,
  effective_tick bigint NOT NULL
);

CREATE OR REPLACE FUNCTION sw_training.register_qualification_definition(
  p_qualification_ref text,p_qualification_version text,p_qualification_title text,
  p_issuer_ref text,p_standard jsonb,p_authority_ref text,p_actor_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_definition','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification definition lacks approved BP30 authority';
  END IF;
  INSERT INTO sw_training.qualification_definition(
    qualification_ref,qualification_version,qualification_title,issuer_ref,standard,
    authority_ref,actor_ref,effective_from_tick,effective_to_tick,source_ref
  ) VALUES (
    p_qualification_ref,p_qualification_version,p_qualification_title,p_issuer_ref,p_standard,
    p_authority_ref,p_actor_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref
  ) ON CONFLICT(qualification_ref,qualification_version) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition
    WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND qualification_title=p_qualification_title AND issuer_ref=p_issuer_ref
      AND standard=p_standard AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref
  ) THEN RAISE EXCEPTION 'qualification definition replay conflicts with existing content'; END IF;
  RETURN p_qualification_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  p_evidence_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_authority_ref text,p_actor_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,0) THEN
    RAISE EXCEPTION 'opening baseline evidence lacks approved BP30 award authority';
  END IF;
  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,authority_ref,
    actor_ref,source_ref,idempotency_key,provenance,effective_tick
  ) VALUES (
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_authority_ref,
    p_actor_ref,p_source_ref,p_idempotency_key,'opening_baseline',0
  ) ON CONFLICT(evidence_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
      AND provenance='opening_baseline' AND effective_tick=0
  ) THEN RAISE EXCEPTION 'opening baseline evidence replay conflicts with existing content'; END IF;
  RETURN p_evidence_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_qualification_award(
  p_award_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_issuer_ref text,p_authority_ref text,p_actor_ref text,p_evidence_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification award lacks approved BP30 authority';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
  ) THEN RAISE EXCEPTION 'qualification award has no matching opening baseline evidence'; END IF;
  INSERT INTO sw_training.qualification_award_authority(
    award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
    authority_ref,actor_ref,evidence_ref,effective_from_tick,effective_to_tick,source_ref,idempotency_key
  ) VALUES (
    p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_authority_ref,p_actor_ref,p_evidence_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref,p_idempotency_key
  ) ON CONFLICT(award_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority
    WHERE award_ref=p_award_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND issuer_ref=p_issuer_ref AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND evidence_ref=p_evidence_ref AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
  ) THEN RAISE EXCEPTION 'qualification award replay conflicts with existing content'; END IF;
  RETURN p_award_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.publish_qualification_award_to_bp06(
  p_award_ref text,p_reason text,p_source_ref text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_police
AS $fn$
DECLARE v_award sw_training.qualification_award_authority%ROWTYPE; v_record bigint;
BEGIN
  SELECT * INTO STRICT v_award FROM sw_training.qualification_award_authority
  WHERE award_ref=p_award_ref;
  SELECT sw_police.record_personnel_qualification_reference(
    v_award.personnel_id,v_award.qualification_ref,v_award.qualification_version,
    v_award.issuer_ref,'verified',v_award.effective_from_tick,v_award.effective_to_tick,
    v_award.actor_ref,v_award.authority_ref,p_reason,p_source_ref,v_award.idempotency_key
  ) INTO v_record;
  RETURN v_record;
END
$fn$;
RESET ROLE;

ALTER TABLE sw_police.personnel
  ADD COLUMN IF NOT EXISTS personnel_category text,
  ADD COLUMN IF NOT EXISTS service_classification text,
  ADD COLUMN IF NOT EXISTS service_number text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS created_by_ref text,
  ADD COLUMN IF NOT EXISTS created_tick bigint NOT NULL DEFAULT 0;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS source_ref text;
CREATE UNIQUE INDEX IF NOT EXISTS people_source_ref_uq
  ON sw_people.person(source_ref) WHERE source_ref IS NOT NULL;

ALTER TABLE sw_police.personnel_service_engagement
  ADD COLUMN IF NOT EXISTS appointment_type text DEFAULT 'substantive',
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text;

ALTER TABLE sw_police.career_episode
  ADD COLUMN IF NOT EXISTS career_track text DEFAULT 'sworn',
  ADD COLUMN IF NOT EXISTS career_state text DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS career_stage text DEFAULT 'established',
  ADD COLUMN IF NOT EXISTS effective_from_tick bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS effective_to_tick bigint;

ALTER TABLE sw_police.career_rank_assignment
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS rank_assignment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS decision_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_rank_assignment_idempotency_uq
  ON sw_police.career_rank_assignment(idempotency_key) WHERE idempotency_key IS NOT NULL;

ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN IF NOT EXISTS career_post_appointment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS position_id text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_id_uq
  ON sw_police.career_post_appointment(career_post_appointment_id);
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_source_uq
  ON sw_police.career_post_appointment(source_ref) WHERE source_ref IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_idempotency_uq
  ON sw_police.career_post_appointment(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS sw_police.career_event (
  career_event_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  career_episode_id uuid NOT NULL,
  event_kind text NOT NULL,
  effective_tick bigint NOT NULL,
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  event_id bigint NOT NULL UNIQUE,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE sw_police.career_event OWNER TO sw_police_career_owner;

ALTER TABLE sw_police.personnel_qualification_reference
  ADD COLUMN IF NOT EXISTS bp06_record_id bigint GENERATED BY DEFAULT AS IDENTITY,
  ADD COLUMN IF NOT EXISTS issuer_ref text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS actor_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS reason text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_bp06_record_uq
  ON sw_police.personnel_qualification_reference(bp06_record_id);
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_idempotency_uq
  ON sw_police.personnel_qualification_reference(idempotency_key) WHERE idempotency_key IS NOT NULL;

DROP FUNCTION IF EXISTS sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid);
CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog','sw_police'
AS $function$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.position_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick; END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$function$;


CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_issuer_ref text, p_verification_status text, p_effective_from_tick bigint, p_valid_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_runtime', 'sw_core'
AS $function$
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
    RETURN v_existing.bp06_record_id;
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
  ) RETURNING bp06_record_id INTO v_record_id;

  RETURN v_record_id;
END
$function$;

ALTER FUNCTION sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_personnel_owner;
CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(p_personnel_id uuid, p_post_id text, p_effective_from_tick bigint, p_effective_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_core', 'sw_runtime', 'sw_auth'
AS $function$
DECLARE
  v_tick bigint; v_state smallint; v_bootstrap boolean; v_player_present boolean;
  v_person_id integer; v_personnel_category text; v_service_state text;
  v_episode record; v_post record; v_rank_order smallint;
  v_appointment_id uuid; v_event_type_id smallint; v_event_id bigint;
  v_event record; v_existing record; v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'NPC post appointment requires a valid personnel, interval and complete authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:post:'||p_post_id,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:personnel:'||p_personnel_id::text,0));

  SELECT world_tick,state,bootstrap_open,player_present
    INTO STRICT v_tick,v_state,v_bootstrap,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'NPC post appointment cannot be backdated before the current world tick';
  END IF;
  IF NOT ((v_state=0 AND v_bootstrap AND p_effective_from_tick=0)
       OR (v_state=2 AND v_player_present)) THEN
    RAISE EXCEPTION 'NPC post appointment requires an active world or tick-zero bootstrap';
  END IF;

  SELECT event_id,source_ref,attributes INTO v_event
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_event.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_event.attributes->>'post_id' IS DISTINCT FROM p_post_id
       OR v_event.attributes->>'effective_from_tick' IS DISTINCT FROM p_effective_from_tick::text
       OR v_event.attributes->>'effective_to_tick' IS DISTINCT FROM p_effective_to_tick::text
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'BP07 post appointment idempotency key was reused for different input';
    END IF;
    v_appointment_id:=(v_event.attributes->>'career_post_appointment_id')::uuid;
    SELECT * INTO STRICT v_existing FROM sw_police.career_post_appointment
      WHERE career_post_appointment_id=v_appointment_id;
    RETURN v_appointment_id;
  END IF;

  SELECT p.person_id,s.personnel_category,s.service_state
    INTO STRICT v_person_id,v_personnel_category,v_service_state
  FROM sw_police.personnel p
  CROSS JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_effective_from_tick) s
  WHERE p.personnel_id=p_personnel_id;
  IF v_service_state<>'active' THEN
    RAISE EXCEPTION 'only an actively serving NPC may receive a post appointment';
  END IF;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player-bound personnel cannot be appointed by the NPC Director';
  END IF;

  SELECT c.* INTO STRICT v_episode
  FROM sw_police.career_episode c
  WHERE c.personnel_id=p_personnel_id
    AND c.career_state='active' AND c.career_status='active'
    AND c.effective_from_tick<=p_effective_from_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_from_tick)
  FOR SHARE;
  IF p_effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick<p_effective_to_tick THEN
    RAISE EXCEPTION 'career episode does not cover the requested post appointment interval';
  END IF;

  SELECT ap.post_status,ap.authorised_tick,ap.position_id,
         pd.position_type,pd.minimum_rank_order,pd.maximum_rank_order
    INTO STRICT v_post
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  WHERE ap.post_id=p_post_id
;
  IF v_post.authorised_tick>p_effective_from_tick
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post is not authorised and available at the requested tick';
  END IF;
  IF (v_episode.career_track='sworn' AND v_personnel_category<>'sworn_officer')
     OR (v_episode.career_track='civilian' AND v_personnel_category<>'civilian_employee')
     OR (v_episode.career_track='reserve' AND v_personnel_category<>'reserve') THEN
    RAISE EXCEPTION 'career track and BP06 personnel-service category do not agree';
  END IF;
  IF v_post.position_type='sworn' AND v_episode.career_track<>'sworn'
     OR v_post.position_type='civilian' AND v_episode.career_track<>'civilian' THEN
    RAISE EXCEPTION 'career track is not eligible for the post type';
  END IF;
  IF v_post.minimum_rank_order IS NOT NULL THEN
    SELECT rd.rank_order INTO v_rank_order
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    WHERE ra.career_episode_id=v_episode.career_episode_id
      AND ra.effective_from_tick<=p_effective_from_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_to_tick)
    ORDER BY ra.effective_from_tick DESC LIMIT 1;
    IF v_rank_order IS NULL OR v_rank_order NOT BETWEEN v_post.minimum_rank_order AND v_post.maximum_rank_order THEN
      RAISE EXCEPTION 'NPC rank is not eligible for the authorised post';
    END IF;
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(p_post_id,p_effective_from_tick,NULL);
  IF v_occupancy<>'vacant' THEN
    RAISE EXCEPTION 'authorised post % is not vacant at tick % (status=%)',p_post_id,p_effective_from_tick,v_occupancy;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment a
    WHERE (a.post_id=p_post_id OR a.career_episode_id=v_episode.career_episode_id)
      AND a.effective_from_tick<=COALESCE(p_effective_to_tick,9223372036854775807)
      AND COALESCE(a.effective_to_tick,9223372036854775807)>=p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'post or career episode has an overlapping appointment interval';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE source_ref=p_source_ref
            OR idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP07 appointment source/idempotency reference already exists without its event';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_effective_from_tick,
    'police_personnel',NULL,p_source_ref,
    jsonb_build_object(
      'career_post_appointment_id',v_appointment_id::text,
      'personnel_id',p_personnel_id::text,'post_id',p_post_id,
      'career_episode_id',v_episode.career_episode_id::text,
      'effective_from_tick',p_effective_from_tick::text,
      'effective_to_tick',p_effective_to_tick::text,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    career_post_appointment_id,career_episode_id,post_id,effective_from_tick,effective_to_tick,
    source_ref,authority_ref,position_appointment_id,career_id,personnel_id,position_id,
    appointment_type,source_event_id,idempotency_key
  ) VALUES (
    v_appointment_id,v_episode.career_episode_id,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_source_ref,p_authority_ref,v_appointment_id,v_episode.career_id,p_personnel_id,
    v_post.position_id,'substantive',v_event_id,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,reason,
    career_id,personnel_id,event_id,resulting_stage,resulting_status
  ) VALUES (
    v_episode.career_episode_id,'post_appointed',p_effective_from_tick,
    p_source_ref||':career-event',p_actor_ref,p_authority_ref,p_reason,
    v_episode.career_id,p_personnel_id,v_event_id,v_episode.career_stage,v_episode.career_status
  );
  RETURN v_appointment_id;
END
$function$

ALTER FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_career_owner;
ly provider interfaces for full BP08 opening-establishment disposable acceptance.
-- The BP07/BP06 writer bodies below are copied from the production owner functions;
-- the fixture supplies only their required schema and test authority dependencies.

DO $roles$
BEGIN
  CREATE ROLE sw_governance_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;
DO $roles$
BEGIN
  CREATE ROLE sw_training_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS sw_governance AUTHORIZATION sw_governance_owner;
CREATE SCHEMA IF NOT EXISTS sw_training AUTHORIZATION sw_training_owner;

SET ROLE sw_governance_owner;
CREATE TABLE IF NOT EXISTS sw_governance.authority_grant (
  authority_grant_id text PRIMARY KEY,
  grantor_ref text NOT NULL,
  recipient_ref text NOT NULL,
  authority_code text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  subdelegation_allowed boolean NOT NULL DEFAULT false,
  source_decision_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_governance.governance_decision (
  decision_id text PRIMARY KEY,
  decision_class text NOT NULL,
  decision_status text NOT NULL,
  proposer_ref text NOT NULL,
  approver_ref text NOT NULL,
  authority_grant_id text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_tick bigint NOT NULL,
  expires_tick bigint,
  rationale text NOT NULL,
  conditions jsonb NOT NULL DEFAULT '[]'::jsonb,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  p_decision_ref text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $fn$
  SELECT EXISTS(
    SELECT 1
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_ref
      AND d.decision_status='approved'
      AND d.decision_class=p_action
      AND d.approver_ref=p_actor_ref
      AND d.scope_kind=p_scope_kind AND d.scope_ref=p_scope_ref
      AND d.effective_tick<=p_tick
      AND (d.expires_tick IS NULL OR d.expires_tick>=p_tick)
      AND g.recipient_ref=p_actor_ref
      AND g.permitted_action=p_action
      AND g.scope_kind=p_scope_kind AND g.scope_ref=p_scope_ref
      AND g.effective_from_tick<=p_tick
      AND (g.effective_to_tick IS NULL OR g.effective_to_tick>=p_tick)
      AND NOT g.subdelegation_allowed
  )
$fn$;
RESET ROLE;

GRANT USAGE ON SCHEMA sw_governance,sw_police TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner;
CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,p_issuer_ref text,
  p_verification_status text,p_effective_from_tick bigint,p_valid_to_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint LANGUAGE sql AS $stub$ SELECT NULL::bigint $stub$;

SET ROLE sw_training_owner;
CREATE TABLE IF NOT EXISTS sw_training.qualification_definition (
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  qualification_title text NOT NULL,
  issuer_ref text NOT NULL,
  standard jsonb NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  PRIMARY KEY(qualification_ref,qualification_version)
);
CREATE TABLE IF NOT EXISTS sw_training.opening_baseline_qualification_evidence (
  evidence_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  provenance text NOT NULL,
  effective_tick bigint NOT NULL
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_award_authority (
  award_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  issuer_ref text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  evidence_ref text NOT NULL REFERENCES sw_training.opening_baseline_qualification_evidence(evidence_ref),
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_assessment_outcome (
  assessment_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  outcome text NOT NULL,
  effective_tick bigint NOT NULL
);

CREATE OR REPLACE FUNCTION sw_training.register_qualification_definition(
  p_qualification_ref text,p_qualification_version text,p_qualification_title text,
  p_issuer_ref text,p_standard jsonb,p_authority_ref text,p_actor_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_definition','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification definition lacks approved BP30 authority';
  END IF;
  INSERT INTO sw_training.qualification_definition(
    qualification_ref,qualification_version,qualification_title,issuer_ref,standard,
    authority_ref,actor_ref,effective_from_tick,effective_to_tick,source_ref
  ) VALUES (
    p_qualification_ref,p_qualification_version,p_qualification_title,p_issuer_ref,p_standard,
    p_authority_ref,p_actor_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref
  ) ON CONFLICT(qualification_ref,qualification_version) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition
    WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND qualification_title=p_qualification_title AND issuer_ref=p_issuer_ref
      AND standard=p_standard AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref
  ) THEN RAISE EXCEPTION 'qualification definition replay conflicts with existing content'; END IF;
  RETURN p_qualification_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  p_evidence_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_authority_ref text,p_actor_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,0) THEN
    RAISE EXCEPTION 'opening baseline evidence lacks approved BP30 award authority';
  END IF;
  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,authority_ref,
    actor_ref,source_ref,idempotency_key,provenance,effective_tick
  ) VALUES (
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_authority_ref,
    p_actor_ref,p_source_ref,p_idempotency_key,'opening_baseline',0
  ) ON CONFLICT(evidence_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
      AND provenance='opening_baseline' AND effective_tick=0
  ) THEN RAISE EXCEPTION 'opening baseline evidence replay conflicts with existing content'; END IF;
  RETURN p_evidence_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_qualification_award(
  p_award_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_issuer_ref text,p_authority_ref text,p_actor_ref text,p_evidence_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification award lacks approved BP30 authority';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
  ) THEN RAISE EXCEPTION 'qualification award has no matching opening baseline evidence'; END IF;
  INSERT INTO sw_training.qualification_award_authority(
    award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
    authority_ref,actor_ref,evidence_ref,effective_from_tick,effective_to_tick,source_ref,idempotency_key
  ) VALUES (
    p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_authority_ref,p_actor_ref,p_evidence_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref,p_idempotency_key
  ) ON CONFLICT(award_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority
    WHERE award_ref=p_award_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND issuer_ref=p_issuer_ref AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND evidence_ref=p_evidence_ref AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
  ) THEN RAISE EXCEPTION 'qualification award replay conflicts with existing content'; END IF;
  RETURN p_award_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.publish_qualification_award_to_bp06(
  p_award_ref text,p_reason text,p_source_ref text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_police
AS $fn$
DECLARE v_award sw_training.qualification_award_authority%ROWTYPE; v_record bigint;
BEGIN
  SELECT * INTO STRICT v_award FROM sw_training.qualification_award_authority
  WHERE award_ref=p_award_ref;
  SELECT sw_police.record_personnel_qualification_reference(
    v_award.personnel_id,v_award.qualification_ref,v_award.qualification_version,
    v_award.issuer_ref,'verified',v_award.effective_from_tick,v_award.effective_to_tick,
    v_award.actor_ref,v_award.authority_ref,p_reason,p_source_ref,v_award.idempotency_key
  ) INTO v_record;
  RETURN v_record;
END
$fn$;
RESET ROLE;

ALTER TABLE sw_police.personnel
  ADD COLUMN IF NOT EXISTS personnel_category text,
  ADD COLUMN IF NOT EXISTS service_classification text,
  ADD COLUMN IF NOT EXISTS service_number text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS created_by_ref text,
  ADD COLUMN IF NOT EXISTS created_tick bigint NOT NULL DEFAULT 0;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS source_ref text;
CREATE UNIQUE INDEX IF NOT EXISTS people_source_ref_uq
  ON sw_people.person(source_ref) WHERE source_ref IS NOT NULL;

ALTER TABLE sw_police.personnel_service_engagement
  ADD COLUMN IF NOT EXISTS appointment_type text DEFAULT 'substantive',
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text;

ALTER TABLE sw_police.career_episode
  ADD COLUMN IF NOT EXISTS career_track text DEFAULT 'sworn',
  ADD COLUMN IF NOT EXISTS career_state text DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS career_stage text DEFAULT 'established',
  ADD COLUMN IF NOT EXISTS effective_from_tick bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS effective_to_tick bigint;

ALTER TABLE sw_police.career_rank_assignment
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS rank_assignment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS decision_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_rank_assignment_idempotency_uq
  ON sw_police.career_rank_assignment(idempotency_key) WHERE idempotency_key IS NOT NULL;

ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN IF NOT EXISTS career_post_appointment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS position_id text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_id_uq
  ON sw_police.career_post_appointment(career_post_appointment_id);
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_source_uq
  ON sw_police.career_post_appointment(source_ref) WHERE source_ref IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_idempotency_uq
  ON sw_police.career_post_appointment(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS sw_police.career_event (
  career_event_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  career_episode_id uuid NOT NULL,
  event_kind text NOT NULL,
  effective_tick bigint NOT NULL,
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  event_id bigint NOT NULL UNIQUE,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE sw_police.career_event OWNER TO sw_police_career_owner;

ALTER TABLE sw_police.personnel_qualification_reference
  ADD COLUMN IF NOT EXISTS bp06_record_id bigint GENERATED BY DEFAULT AS IDENTITY,
  ADD COLUMN IF NOT EXISTS issuer_ref text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS actor_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS reason text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_bp06_record_uq
  ON sw_police.personnel_qualification_reference(bp06_record_id);
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_idempotency_uq
  ON sw_police.personnel_qualification_reference(idempotency_key) WHERE idempotency_key IS NOT NULL;

DROP FUNCTION IF EXISTS sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid);
CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog','sw_police'
AS $function$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.position_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick; END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$function$;


CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_issuer_ref text, p_verification_status text, p_effective_from_tick bigint, p_valid_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_runtime', 'sw_core'
AS $function$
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
    RETURN v_existing.bp06_record_id;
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
  ) RETURNING bp06_record_id INTO v_record_id;

  RETURN v_record_id;
END
$function$;

ALTER FUNCTION sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_personnel_owner;
CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(p_personnel_id uuid, p_post_id text, p_effective_from_tick bigint, p_effective_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_core', 'sw_runtime', 'sw_auth'
AS $function$
DECLARE
  v_tick bigint; v_state smallint; v_bootstrap boolean; v_player_present boolean;
  v_person_id integer; v_personnel_category text; v_service_state text;
  v_episode record; v_post record; v_rank_order smallint;
  v_appointment_id uuid; v_event_type_id smallint; v_event_id bigint;
  v_event record; v_existing record; v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'NPC post appointment requires a valid personnel, interval and complete authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:post:'||p_post_id,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:personnel:'||p_personnel_id::text,0));

  SELECT world_tick,state,bootstrap_open,player_present
    INTO STRICT v_tick,v_state,v_bootstrap,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'NPC post appointment cannot be backdated before the current world tick';
  END IF;
  IF NOT ((v_state=0 AND v_bootstrap AND p_effective_from_tick=0)
       OR (v_state=2 AND v_player_present)) THEN
    RAISE EXCEPTION 'NPC post appointment requires an active world or tick-zero bootstrap';
  END IF;

  SELECT event_id,source_ref,attributes INTO v_event
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_event.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_event.attributes->>'post_id' IS DISTINCT FROM p_post_id
       OR v_event.attributes->>'effective_from_tick' IS DISTINCT FROM p_effective_from_tick::text
       OR v_event.attributes->>'effective_to_tick' IS DISTINCT FROM p_effective_to_tick::text
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'BP07 post appointment idempotency key was reused for different input';
    END IF;
    v_appointment_id:=(v_event.attributes->>'career_post_appointment_id')::uuid;
    SELECT * INTO STRICT v_existing FROM sw_police.career_post_appointment
      WHERE career_post_appointment_id=v_appointment_id;
    RETURN v_appointment_id;
  END IF;

  SELECT p.person_id,s.personnel_category,s.service_state
    INTO STRICT v_person_id,v_personnel_category,v_service_state
  FROM sw_police.personnel p
  CROSS JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_effective_from_tick) s
  WHERE p.personnel_id=p_personnel_id;
  IF v_service_state<>'active' THEN
    RAISE EXCEPTION 'only an actively serving NPC may receive a post appointment';
  END IF;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player-bound personnel cannot be appointed by the NPC Director';
  END IF;

  SELECT c.* INTO STRICT v_episode
  FROM sw_police.career_episode c
  WHERE c.personnel_id=p_personnel_id
    AND c.career_state='active' AND c.career_status='active'
    AND c.effective_from_tick<=p_effective_from_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_from_tick)
  FOR SHARE;
  IF p_effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick<p_effective_to_tick THEN
    RAISE EXCEPTION 'career episode does not cover the requested post appointment interval';
  END IF;

  SELECT ap.post_status,ap.authorised_tick,ap.position_id,
         pd.position_type,pd.minimum_rank_order,pd.maximum_rank_order
    INTO STRICT v_post
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  WHERE ap.post_id=p_post_id
;
  IF v_post.authorised_tick>p_effective_from_tick
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post is not authorised and available at the requested tick';
  END IF;
  IF (v_episode.career_track='sworn' AND v_personnel_category<>'sworn_officer')
     OR (v_episode.career_track='civilian' AND v_personnel_category<>'civilian_employee')
     OR (v_episode.career_track='reserve' AND v_personnel_category<>'reserve') THEN
    RAISE EXCEPTION 'career track and BP06 personnel-service category do not agree';
  END IF;
  IF v_post.position_type='sworn' AND v_episode.career_track<>'sworn'
     OR v_post.position_type='civilian' AND v_episode.career_track<>'civilian' THEN
    RAISE EXCEPTION 'career track is not eligible for the post type';
  END IF;
  IF v_post.minimum_rank_order IS NOT NULL THEN
    SELECT rd.rank_order INTO v_rank_order
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    WHERE ra.career_episode_id=v_episode.career_episode_id
      AND ra.effective_from_tick<=p_effective_from_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_to_tick)
    ORDER BY ra.effective_from_tick DESC LIMIT 1;
    IF v_rank_order IS NULL OR v_rank_order NOT BETWEEN v_post.minimum_rank_order AND v_post.maximum_rank_order THEN
      RAISE EXCEPTION 'NPC rank is not eligible for the authorised post';
    END IF;
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(p_post_id,p_effective_from_tick,NULL);
  IF v_occupancy<>'vacant' THEN
    RAISE EXCEPTION 'authorised post % is not vacant at tick % (status=%)',p_post_id,p_effective_from_tick,v_occupancy;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment a
    WHERE (a.post_id=p_post_id OR a.career_episode_id=v_episode.career_episode_id)
      AND a.effective_from_tick<=COALESCE(p_effective_to_tick,9223372036854775807)
      AND COALESCE(a.effective_to_tick,9223372036854775807)>=p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'post or career episode has an overlapping appointment interval';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE source_ref=p_source_ref
            OR idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP07 appointment source/idempotency reference already exists without its event';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_effective_from_tick,
    'police_personnel',NULL,p_source_ref,
    jsonb_build_object(
      'career_post_appointment_id',v_appointment_id::text,
      'personnel_id',p_personnel_id::text,'post_id',p_post_id,
      'career_episode_id',v_episode.career_episode_id::text,
      'effective_from_tick',p_effective_from_tick::text,
      'effective_to_tick',p_effective_to_tick::text,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    career_post_appointment_id,career_episode_id,post_id,effective_from_tick,effective_to_tick,
    source_ref,authority_ref,position_appointment_id,career_id,personnel_id,position_id,
    appointment_type,source_event_id,idempotency_key
  ) VALUES (
    v_appointment_id,v_episode.career_episode_id,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_source_ref,p_authority_ref,v_appointment_id,v_episode.career_id,p_personnel_id,
    v_post.position_id,'substantive',v_event_id,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,reason,
    career_id,personnel_id,event_id,resulting_stage,resulting_status
  ) VALUES (
    v_episode.career_episode_id,'post_appointed',p_effective_from_tick,
    p_source_ref||':career-event',p_actor_ref,p_authority_ref,p_reason,
    v_episode.career_id,p_personnel_id,v_event_id,v_episode.career_stage,v_episode.career_status
  );
  RETURN v_appointment_id;
END
$function$

ALTER FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_career_owner;
ly provider interfaces for full BP08 opening-establishment disposable acceptance.
-- The BP07/BP06 writer bodies below are copied from the production owner functions;
-- the fixture supplies only their required schema and test authority dependencies.

DO $roles$
BEGIN
  CREATE ROLE sw_governance_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;
DO $roles$
BEGIN
  CREATE ROLE sw_training_owner NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS sw_governance AUTHORIZATION sw_governance_owner;
CREATE SCHEMA IF NOT EXISTS sw_training AUTHORIZATION sw_training_owner;

SET ROLE sw_governance_owner;
CREATE TABLE IF NOT EXISTS sw_governance.authority_grant (
  authority_grant_id text PRIMARY KEY,
  grantor_ref text NOT NULL,
  recipient_ref text NOT NULL,
  authority_code text NOT NULL,
  permitted_action text NOT NULL,
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  subdelegation_allowed boolean NOT NULL DEFAULT false,
  source_decision_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_governance.governance_decision (
  decision_id text PRIMARY KEY,
  decision_class text NOT NULL,
  decision_status text NOT NULL,
  proposer_ref text NOT NULL,
  approver_ref text NOT NULL,
  authority_grant_id text NOT NULL REFERENCES sw_governance.authority_grant(authority_grant_id),
  scope_kind text NOT NULL,
  scope_ref text NOT NULL,
  effective_tick bigint NOT NULL,
  expires_tick bigint,
  rationale text NOT NULL,
  conditions jsonb NOT NULL DEFAULT '[]'::jsonb,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE OR REPLACE FUNCTION sw_governance.decision_authorises(
  p_decision_ref text,p_actor_ref text,p_action text,
  p_scope_kind text,p_scope_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_governance
AS $fn$
  SELECT EXISTS(
    SELECT 1
    FROM sw_governance.governance_decision d
    JOIN sw_governance.authority_grant g USING(authority_grant_id)
    WHERE d.decision_id=p_decision_ref
      AND d.decision_status='approved'
      AND d.decision_class=p_action
      AND d.approver_ref=p_actor_ref
      AND d.scope_kind=p_scope_kind AND d.scope_ref=p_scope_ref
      AND d.effective_tick<=p_tick
      AND (d.expires_tick IS NULL OR d.expires_tick>=p_tick)
      AND g.recipient_ref=p_actor_ref
      AND g.permitted_action=p_action
      AND g.scope_kind=p_scope_kind AND g.scope_ref=p_scope_ref
      AND g.effective_from_tick<=p_tick
      AND (g.effective_to_tick IS NULL OR g.effective_to_tick>=p_tick)
      AND NOT g.subdelegation_allowed
  )
$fn$;
RESET ROLE;

GRANT USAGE ON SCHEMA sw_governance,sw_police TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner;
CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(
  p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,p_issuer_ref text,
  p_verification_status text,p_effective_from_tick bigint,p_valid_to_tick bigint,p_actor_ref text,
  p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint LANGUAGE sql AS $stub$ SELECT NULL::bigint $stub$;

SET ROLE sw_training_owner;
CREATE TABLE IF NOT EXISTS sw_training.qualification_definition (
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  qualification_title text NOT NULL,
  issuer_ref text NOT NULL,
  standard jsonb NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  PRIMARY KEY(qualification_ref,qualification_version)
);
CREATE TABLE IF NOT EXISTS sw_training.opening_baseline_qualification_evidence (
  evidence_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  provenance text NOT NULL,
  effective_tick bigint NOT NULL
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_award_authority (
  award_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  issuer_ref text NOT NULL,
  authority_ref text NOT NULL,
  actor_ref text NOT NULL,
  evidence_ref text NOT NULL REFERENCES sw_training.opening_baseline_qualification_evidence(evidence_ref),
  effective_from_tick bigint NOT NULL,
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS sw_training.qualification_assessment_outcome (
  assessment_ref text PRIMARY KEY,
  personnel_id uuid NOT NULL,
  qualification_ref text NOT NULL,
  qualification_version text NOT NULL,
  outcome text NOT NULL,
  effective_tick bigint NOT NULL
);

CREATE OR REPLACE FUNCTION sw_training.register_qualification_definition(
  p_qualification_ref text,p_qualification_version text,p_qualification_title text,
  p_issuer_ref text,p_standard jsonb,p_authority_ref text,p_actor_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_definition','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification definition lacks approved BP30 authority';
  END IF;
  INSERT INTO sw_training.qualification_definition(
    qualification_ref,qualification_version,qualification_title,issuer_ref,standard,
    authority_ref,actor_ref,effective_from_tick,effective_to_tick,source_ref
  ) VALUES (
    p_qualification_ref,p_qualification_version,p_qualification_title,p_issuer_ref,p_standard,
    p_authority_ref,p_actor_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref
  ) ON CONFLICT(qualification_ref,qualification_version) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_definition
    WHERE qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND qualification_title=p_qualification_title AND issuer_ref=p_issuer_ref
      AND standard=p_standard AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref
  ) THEN RAISE EXCEPTION 'qualification definition replay conflicts with existing content'; END IF;
  RETURN p_qualification_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_opening_baseline_qualification_evidence(
  p_evidence_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_authority_ref text,p_actor_ref text,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,0) THEN
    RAISE EXCEPTION 'opening baseline evidence lacks approved BP30 award authority';
  END IF;
  INSERT INTO sw_training.opening_baseline_qualification_evidence(
    evidence_ref,personnel_id,qualification_ref,qualification_version,authority_ref,
    actor_ref,source_ref,idempotency_key,provenance,effective_tick
  ) VALUES (
    p_evidence_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_authority_ref,
    p_actor_ref,p_source_ref,p_idempotency_key,'opening_baseline',0
  ) ON CONFLICT(evidence_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
      AND provenance='opening_baseline' AND effective_tick=0
  ) THEN RAISE EXCEPTION 'opening baseline evidence replay conflicts with existing content'; END IF;
  RETURN p_evidence_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.record_qualification_award(
  p_award_ref text,p_personnel_id uuid,p_qualification_ref text,p_qualification_version text,
  p_issuer_ref text,p_authority_ref text,p_actor_ref text,p_evidence_ref text,
  p_effective_from_tick bigint,p_effective_to_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_governance
AS $fn$
BEGIN
  IF NOT sw_governance.decision_authorises(p_authority_ref,p_actor_ref,
      'qualification_award','qualification',p_qualification_ref,p_effective_from_tick) THEN
    RAISE EXCEPTION 'qualification award lacks approved BP30 authority';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.opening_baseline_qualification_evidence
    WHERE evidence_ref=p_evidence_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
  ) THEN RAISE EXCEPTION 'qualification award has no matching opening baseline evidence'; END IF;
  INSERT INTO sw_training.qualification_award_authority(
    award_ref,personnel_id,qualification_ref,qualification_version,issuer_ref,
    authority_ref,actor_ref,evidence_ref,effective_from_tick,effective_to_tick,source_ref,idempotency_key
  ) VALUES (
    p_award_ref,p_personnel_id,p_qualification_ref,p_qualification_version,p_issuer_ref,
    p_authority_ref,p_actor_ref,p_evidence_ref,p_effective_from_tick,p_effective_to_tick,p_source_ref,p_idempotency_key
  ) ON CONFLICT(award_ref) DO NOTHING;
  IF NOT EXISTS(
    SELECT 1 FROM sw_training.qualification_award_authority
    WHERE award_ref=p_award_ref AND personnel_id=p_personnel_id
      AND qualification_ref=p_qualification_ref AND qualification_version=p_qualification_version
      AND issuer_ref=p_issuer_ref AND authority_ref=p_authority_ref AND actor_ref=p_actor_ref
      AND evidence_ref=p_evidence_ref AND effective_from_tick=p_effective_from_tick
      AND effective_to_tick IS NOT DISTINCT FROM p_effective_to_tick
      AND source_ref=p_source_ref AND idempotency_key=p_idempotency_key
  ) THEN RAISE EXCEPTION 'qualification award replay conflicts with existing content'; END IF;
  RETURN p_award_ref;
END
$fn$;

CREATE OR REPLACE FUNCTION sw_training.publish_qualification_award_to_bp06(
  p_award_ref text,p_reason text,p_source_ref text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_training,sw_police
AS $fn$
DECLARE v_award sw_training.qualification_award_authority%ROWTYPE; v_record bigint;
BEGIN
  SELECT * INTO STRICT v_award FROM sw_training.qualification_award_authority
  WHERE award_ref=p_award_ref;
  SELECT sw_police.record_personnel_qualification_reference(
    v_award.personnel_id,v_award.qualification_ref,v_award.qualification_version,
    v_award.issuer_ref,'verified',v_award.effective_from_tick,v_award.effective_to_tick,
    v_award.actor_ref,v_award.authority_ref,p_reason,p_source_ref,v_award.idempotency_key
  ) INTO v_record;
  RETURN v_record;
END
$fn$;
RESET ROLE;

ALTER TABLE sw_police.personnel
  ADD COLUMN IF NOT EXISTS personnel_category text,
  ADD COLUMN IF NOT EXISTS service_classification text,
  ADD COLUMN IF NOT EXISTS service_number text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS created_by_ref text,
  ADD COLUMN IF NOT EXISTS created_tick bigint NOT NULL DEFAULT 0;
ALTER TABLE sw_people.person
  ADD COLUMN IF NOT EXISTS source_ref text;
CREATE UNIQUE INDEX IF NOT EXISTS people_source_ref_uq
  ON sw_people.person(source_ref) WHERE source_ref IS NOT NULL;

ALTER TABLE sw_police.personnel_service_engagement
  ADD COLUMN IF NOT EXISTS appointment_type text DEFAULT 'substantive',
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text;

ALTER TABLE sw_police.career_episode
  ADD COLUMN IF NOT EXISTS career_track text DEFAULT 'sworn',
  ADD COLUMN IF NOT EXISTS career_state text DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS career_stage text DEFAULT 'established',
  ADD COLUMN IF NOT EXISTS effective_from_tick bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS effective_to_tick bigint;

ALTER TABLE sw_police.career_rank_assignment
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS rank_assignment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS decision_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_rank_assignment_idempotency_uq
  ON sw_police.career_rank_assignment(idempotency_key) WHERE idempotency_key IS NOT NULL;

ALTER TABLE sw_police.career_post_appointment
  ADD COLUMN IF NOT EXISTS career_post_appointment_id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS career_episode_id uuid,
  ADD COLUMN IF NOT EXISTS position_id text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_id_uq
  ON sw_police.career_post_appointment(career_post_appointment_id);
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_source_uq
  ON sw_police.career_post_appointment(source_ref) WHERE source_ref IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS career_post_appointment_idempotency_uq
  ON sw_police.career_post_appointment(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS sw_police.career_event (
  career_event_id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
  career_episode_id uuid NOT NULL,
  event_kind text NOT NULL,
  effective_tick bigint NOT NULL,
  source_ref text NOT NULL UNIQUE,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  career_id uuid NOT NULL,
  personnel_id uuid NOT NULL,
  event_id bigint NOT NULL UNIQUE,
  resulting_stage text NOT NULL,
  resulting_status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE sw_police.career_event OWNER TO sw_police_career_owner;

ALTER TABLE sw_police.personnel_qualification_reference
  ADD COLUMN IF NOT EXISTS bp06_record_id bigint GENERATED BY DEFAULT AS IDENTITY,
  ADD COLUMN IF NOT EXISTS issuer_ref text,
  ADD COLUMN IF NOT EXISTS source_event_id bigint,
  ADD COLUMN IF NOT EXISTS actor_ref text,
  ADD COLUMN IF NOT EXISTS authority_ref text,
  ADD COLUMN IF NOT EXISTS reason text,
  ADD COLUMN IF NOT EXISTS source_ref text,
  ADD COLUMN IF NOT EXISTS idempotency_key text;
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_bp06_record_uq
  ON sw_police.personnel_qualification_reference(bp06_record_id);
CREATE UNIQUE INDEX IF NOT EXISTS personnel_qualification_reference_idempotency_uq
  ON sw_police.personnel_qualification_reference(idempotency_key) WHERE idempotency_key IS NOT NULL;

DROP FUNCTION IF EXISTS sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid);
CREATE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text,p_tick bigint,p_exclude_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog','sw_police'
AS $function$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.position_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick; END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$function$;


CREATE OR REPLACE FUNCTION sw_police.record_personnel_qualification_reference(p_personnel_id uuid, p_qualification_ref text, p_qualification_version text, p_issuer_ref text, p_verification_status text, p_effective_from_tick bigint, p_valid_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_runtime', 'sw_core'
AS $function$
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
    RETURN v_existing.bp06_record_id;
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
  ) RETURNING bp06_record_id INTO v_record_id;

  RETURN v_record_id;
END
$function$;

ALTER FUNCTION sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_personnel_owner;
CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(p_personnel_id uuid, p_post_id text, p_effective_from_tick bigint, p_effective_to_tick bigint, p_actor_ref text, p_authority_ref text, p_reason text, p_source_ref text, p_idempotency_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police', 'sw_core', 'sw_runtime', 'sw_auth'
AS $function$
DECLARE
  v_tick bigint; v_state smallint; v_bootstrap boolean; v_player_present boolean;
  v_person_id integer; v_personnel_category text; v_service_state text;
  v_episode record; v_post record; v_rank_order smallint;
  v_appointment_id uuid; v_event_type_id smallint; v_event_id bigint;
  v_event record; v_existing record; v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR (p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick)
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 128 THEN
    RAISE EXCEPTION 'NPC post appointment requires a valid personnel, interval and complete authority/provenance';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:post:'||p_post_id,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('saltwater:bp07:personnel:'||p_personnel_id::text,0));

  SELECT world_tick,state,bootstrap_open,player_present
    INTO STRICT v_tick,v_state,v_bootstrap,v_player_present
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF p_effective_from_tick<v_tick THEN
    RAISE EXCEPTION 'NPC post appointment cannot be backdated before the current world tick';
  END IF;
  IF NOT ((v_state=0 AND v_bootstrap AND p_effective_from_tick=0)
       OR (v_state=2 AND v_player_present)) THEN
    RAISE EXCEPTION 'NPC post appointment requires an active world or tick-zero bootstrap';
  END IF;

  SELECT event_id,source_ref,attributes INTO v_event
  FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_event.attributes->>'personnel_id' IS DISTINCT FROM p_personnel_id::text
       OR v_event.attributes->>'post_id' IS DISTINCT FROM p_post_id
       OR v_event.attributes->>'effective_from_tick' IS DISTINCT FROM p_effective_from_tick::text
       OR v_event.attributes->>'effective_to_tick' IS DISTINCT FROM p_effective_to_tick::text
       OR v_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_event.attributes->>'reason' IS DISTINCT FROM p_reason THEN
      RAISE EXCEPTION 'BP07 post appointment idempotency key was reused for different input';
    END IF;
    v_appointment_id:=(v_event.attributes->>'career_post_appointment_id')::uuid;
    SELECT * INTO STRICT v_existing FROM sw_police.career_post_appointment
      WHERE career_post_appointment_id=v_appointment_id;
    RETURN v_appointment_id;
  END IF;

  SELECT p.person_id,s.personnel_category,s.service_state
    INTO STRICT v_person_id,v_personnel_category,v_service_state
  FROM sw_police.personnel p
  CROSS JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,p_effective_from_tick) s
  WHERE p.personnel_id=p_personnel_id;
  IF v_service_state<>'active' THEN
    RAISE EXCEPTION 'only an actively serving NPC may receive a post appointment';
  END IF;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player-bound personnel cannot be appointed by the NPC Director';
  END IF;

  SELECT c.* INTO STRICT v_episode
  FROM sw_police.career_episode c
  WHERE c.personnel_id=p_personnel_id
    AND c.career_state='active' AND c.career_status='active'
    AND c.effective_from_tick<=p_effective_from_tick
    AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_from_tick)
  FOR SHARE;
  IF p_effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick IS NOT NULL
     AND v_episode.effective_to_tick<p_effective_to_tick THEN
    RAISE EXCEPTION 'career episode does not cover the requested post appointment interval';
  END IF;

  SELECT ap.post_status,ap.authorised_tick,ap.position_id,
         pd.position_type,pd.minimum_rank_order,pd.maximum_rank_order
    INTO STRICT v_post
  FROM sw_police.authorised_post ap
  JOIN sw_police.position_definition pd ON pd.position_id=ap.position_id
  WHERE ap.post_id=p_post_id
;
  IF v_post.authorised_tick>p_effective_from_tick
     OR v_post.post_status IN ('frozen','abolished') THEN
    RAISE EXCEPTION 'post is not authorised and available at the requested tick';
  END IF;
  IF (v_episode.career_track='sworn' AND v_personnel_category<>'sworn_officer')
     OR (v_episode.career_track='civilian' AND v_personnel_category<>'civilian_employee')
     OR (v_episode.career_track='reserve' AND v_personnel_category<>'reserve') THEN
    RAISE EXCEPTION 'career track and BP06 personnel-service category do not agree';
  END IF;
  IF v_post.position_type='sworn' AND v_episode.career_track<>'sworn'
     OR v_post.position_type='civilian' AND v_episode.career_track<>'civilian' THEN
    RAISE EXCEPTION 'career track is not eligible for the post type';
  END IF;
  IF v_post.minimum_rank_order IS NOT NULL THEN
    SELECT rd.rank_order INTO v_rank_order
    FROM sw_police.career_rank_assignment ra
    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
    WHERE ra.career_episode_id=v_episode.career_episode_id
      AND ra.effective_from_tick<=p_effective_from_tick
      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_from_tick)
      AND (p_effective_to_tick IS NULL OR ra.effective_to_tick IS NULL OR ra.effective_to_tick>=p_effective_to_tick)
    ORDER BY ra.effective_from_tick DESC LIMIT 1;
    IF v_rank_order IS NULL OR v_rank_order NOT BETWEEN v_post.minimum_rank_order AND v_post.maximum_rank_order THEN
      RAISE EXCEPTION 'NPC rank is not eligible for the authorised post';
    END IF;
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(p_post_id,p_effective_from_tick,NULL);
  IF v_occupancy<>'vacant' THEN
    RAISE EXCEPTION 'authorised post % is not vacant at tick % (status=%)',p_post_id,p_effective_from_tick,v_occupancy;
  END IF;
  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment a
    WHERE (a.post_id=p_post_id OR a.career_episode_id=v_episode.career_episode_id)
      AND a.effective_from_tick<=COALESCE(p_effective_to_tick,9223372036854775807)
      AND COALESCE(a.effective_to_tick,9223372036854775807)>=p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'post or career episode has an overlapping appointment interval';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.career_post_appointment WHERE source_ref=p_source_ref
            OR idempotency_key=p_idempotency_key) THEN
    RAISE EXCEPTION 'BP07 appointment source/idempotency reference already exists without its event';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type_id
  FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED';
  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type_id,clock_timestamp(),p_effective_from_tick,
    'police_personnel',NULL,p_source_ref,
    jsonb_build_object(
      'career_post_appointment_id',v_appointment_id::text,
      'personnel_id',p_personnel_id::text,'post_id',p_post_id,
      'career_episode_id',v_episode.career_episode_id::text,
      'effective_from_tick',p_effective_from_tick::text,
      'effective_to_tick',p_effective_to_tick::text,
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  INSERT INTO sw_police.career_post_appointment(
    career_post_appointment_id,career_episode_id,post_id,effective_from_tick,effective_to_tick,
    source_ref,authority_ref,position_appointment_id,career_id,personnel_id,position_id,
    appointment_type,source_event_id,idempotency_key
  ) VALUES (
    v_appointment_id,v_episode.career_episode_id,p_post_id,p_effective_from_tick,p_effective_to_tick,
    p_source_ref,p_authority_ref,v_appointment_id,v_episode.career_id,p_personnel_id,
    v_post.position_id,'substantive',v_event_id,p_idempotency_key
  );

  INSERT INTO sw_police.career_event(
    career_episode_id,event_kind,effective_tick,source_ref,actor_ref,authority_ref,reason,
    career_id,personnel_id,event_id,resulting_stage,resulting_status
  ) VALUES (
    v_episode.career_episode_id,'post_appointed',p_effective_from_tick,
    p_source_ref||':career-event',p_actor_ref,p_authority_ref,p_reason,
    v_episode.career_id,p_personnel_id,v_event_id,v_episode.career_stage,v_episode.career_status
  );
  RETURN v_appointment_id;
END
$function$

ALTER FUNCTION sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text) OWNER TO sw_police_career_owner;
CREATE OR REPLACE FUNCTION sw_police.authorised_post_occupancy_at_tick(p_post_id text, p_tick bigint, p_exclude_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_police'
AS $function$
DECLARE v_status text; v_count integer;
BEGIN
  IF p_post_id IS NULL OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'post occupancy requires a post and non-negative tick';
  END IF;
  SELECT post_status INTO STRICT v_status
  FROM sw_police.authorised_post WHERE post_id=p_post_id;
  IF v_status IN ('frozen','abolished') THEN RETURN v_status; END IF;
  SELECT count(*) INTO v_count
  FROM sw_police.career_post_appointment a
  WHERE a.post_id=p_post_id
    AND a.career_post_appointment_id IS DISTINCT FROM p_exclude_appointment_id
    AND a.effective_from_tick<=p_tick
    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=p_tick);
  IF v_count>1 THEN
    RAISE EXCEPTION 'multiple BP07 appointments occupy post % at tick %',p_post_id,p_tick;
  END IF;
  IF v_count=1 OR v_status='filled' THEN RETURN 'filled'; END IF;
  RETURN 'vacant';
END
$function$

ALTER FUNCTION sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid) OWNER TO sw_police_owner;


GRANT USAGE ON SCHEMA sw_governance TO sw_training_owner,sw_police_career_owner;
GRANT SELECT ON sw_governance.authority_grant,sw_governance.governance_decision TO sw_training_owner,sw_police_career_owner;
GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint)
  TO sw_training_owner,sw_police_career_owner;
GRANT USAGE ON SCHEMA sw_training TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_training.register_qualification_definition(text,text,text,text,jsonb,text,text,bigint,bigint,text),
  sw_training.record_opening_baseline_qualification_evidence(text,uuid,text,text,text,text,text,text),
  sw_training.record_qualification_award(text,uuid,text,text,text,text,text,text,bigint,bigint,text,text),
  sw_training.publish_qualification_award_to_bp06(text,text,text)
  TO sw_game_command;
GRANT USAGE ON SCHEMA sw_police TO sw_training_owner,sw_police_career_owner,sw_police_personnel_owner;
GRANT EXECUTE ON FUNCTION sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text)
  TO sw_training_owner;
GRANT EXECUTE ON FUNCTION sw_police.personnel_service_at_tick(uuid,bigint),
  sw_auth.is_player_person_bound(integer),
  sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)
  TO sw_police_career_owner;
GRANT SELECT ON sw_police.personnel,sw_police.career_episode,sw_police.career_rank_assignment,
  sw_police.rank_definition,sw_police.authorised_post,sw_police.position_definition,
  sw_police.unit_profile TO sw_police_career_owner;
GRANT SELECT ON sw_core.event_type TO sw_police_career_owner,sw_police_personnel_owner;
GRANT INSERT ON sw_core.simulation_event TO sw_police_career_owner,sw_police_personnel_owner;
GRANT SELECT,UPDATE ON sw_runtime.state TO sw_police_career_owner,sw_police_personnel_owner;
GRANT SELECT,INSERT ON sw_police.personnel_qualification_reference TO sw_police_personnel_owner;

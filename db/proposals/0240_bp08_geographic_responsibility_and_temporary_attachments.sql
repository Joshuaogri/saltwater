-- BP08 effective geographic responsibility and temporary unit attachments.
-- Depends on BP08 catalogue (0026), BP05 command roles (0123), BP02 resolver,
-- BP06 personnel/service, BP07 careers and BP37 runtime state.
-- Proposal only until the disposable acceptance chain passes; never writes Neon.
BEGIN;

CREATE TABLE sw_police.unit_geographic_responsibility (
  responsibility_id uuid PRIMARY KEY,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  canonical_area_ref text NOT NULL,
  boundary_version text NOT NULL CHECK(length(btrim(boundary_version)) BETWEEN 1 AND 80),
  responsibility_type text NOT NULL CHECK(responsibility_type IN ('primary','support')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN ('active','ended')),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
  source_ref text NOT NULL,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE,
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
  CHECK(canonical_area_ref LIKE 'bp02:bp02_district:%'
     OR canonical_area_ref LIKE 'bp02:bp02_neighbourhood:%')
);
CREATE INDEX unit_geographic_responsibility_area_idx
 ON sw_police.unit_geographic_responsibility(canonical_area_ref,effective_from_tick,effective_to_tick);

CREATE TABLE sw_police.unit_geographic_responsibility_event (
  responsibility_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  responsibility_id uuid NOT NULL REFERENCES sw_police.unit_geographic_responsibility(responsibility_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('assigned','ended')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL
);
CREATE TRIGGER unit_geographic_responsibility_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.unit_geographic_responsibility_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_history_mutation();

CREATE TABLE sw_police.unit_temporary_attachment (
  attachment_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  home_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  host_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  purpose text NOT NULL CHECK(length(btrim(purpose)) BETWEEN 3 AND 1000),
  scope_ref text NOT NULL CHECK(length(btrim(scope_ref)) BETWEEN 1 AND 200),
  supervisor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  planned_end_tick bigint NOT NULL CHECK(planned_end_tick>effective_from_tick),
  actual_end_tick bigint,
  lifecycle_state text NOT NULL CHECK(lifecycle_state IN ('active','suspended','ended','expired')),
  home_authority_ref text NOT NULL,
  host_authority_ref text NOT NULL,
  home_approved_by text NOT NULL,
  host_approved_by text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  CHECK(home_unit_id<>host_unit_id),
  CHECK(actual_end_tick IS NULL OR actual_end_tick>=effective_from_tick)
);
CREATE INDEX unit_temporary_attachment_active_idx
 ON sw_police.unit_temporary_attachment(personnel_id,effective_from_tick,planned_end_tick)
 WHERE lifecycle_state IN ('active','suspended');

CREATE TABLE sw_police.unit_temporary_attachment_event (
  attachment_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  attachment_id uuid NOT NULL REFERENCES sw_police.unit_temporary_attachment(attachment_id),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  event_kind text NOT NULL CHECK(event_kind IN ('created','extended','suspended','resumed','returned','expired')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL
);
CREATE TRIGGER unit_temporary_attachment_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.unit_temporary_attachment_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_unit_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('UNIT_COVERAGE_ASSIGNED','BP08 unit geographic responsibility assigned'),
 ('UNIT_COVERAGE_ENDED','BP08 unit geographic responsibility ended'),
 ('UNIT_ATTACHMENT_CREATED','BP08 temporary personnel attachment created'),
 ('UNIT_ATTACHMENT_EXTENDED','BP08 temporary personnel attachment extended'),
 ('UNIT_ATTACHMENT_CHANGED','BP08 temporary personnel attachment suspended or resumed'),
 ('UNIT_ATTACHMENT_RETURNED','BP08 temporary personnel attachment returned to home unit'),
 ('UNIT_ATTACHMENT_EXPIRED','BP08 temporary personnel attachment expired')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp08_command_authority_holds_unit(
 p_unit_id text,p_actor_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT CASE
  WHEN p_actor_ref ~ '^officer-person:[1-9][0-9]*$' THEN EXISTS (
   SELECT 1
   FROM sw_police.personnel_service_current p
   JOIN sw_police.unit_command_roles_at_tick(p_tick) r
     ON r.unit_id=p_unit_id
    AND (r.substantive_holder_personnel_id=p.personnel_id
      OR r.acting_command_holder_personnel_id=p.personnel_id)
   WHERE p.person_id=substring(p_actor_ref from length('officer-person:')+1)::integer
  )
  ELSE false
 END
$bp08$;

CREATE FUNCTION sw_police.bp08_command_authority_matches_unit(
 p_unit_id text,p_actor_ref text,p_authority_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT CASE
  WHEN p_actor_ref ~ '^officer-person:[1-9][0-9]*
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_unit_id,p_actor_ref,p_authority_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;


CREATE FUNCTION sw_police.end_unit_geographic_responsibility(
 p_responsibility_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_row sw_police.unit_geographic_responsibility%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_responsibility_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_police.personnel_service_engagement s
  JOIN sw_police.career_episode ce ON ce.personnel_id=s.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.unit_membership m ON m.personnel_id=s.personnel_id
   AND m.unit_id=p_host_unit_id AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
  WHERE s.personnel_id=p_supervisor_personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick
    AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
 ) THEN RAISE EXCEPTION 'attachment supervisor must be an active NPC primary member of the host unit'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_home_unit_id,p_home_approved_by,p_home_authority_ref,p_start_tick)
 OR NOT sw_police.bp08_command_authority_matches_unit(p_host_unit_id,p_host_approved_by,p_host_authority_ref,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(v_attachment.home_unit_id,p_actor_ref,p_authority_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_matches_unit(v_attachment.host_unit_id,p_actor_ref,p_authority_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.bp08_command_authority_matches_unit(text,text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

    THEN substring(p_actor_ref from length('officer-person:')+1)::integer
    ELSE NULL END
 )
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_unit_id,p_actor_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

 OR p_authority_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility end request'; END IF;
 SELECT * INTO v_row FROM sw_police.unit_geographic_responsibility
 WHERE responsibility_id=p_responsibility_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'geographic responsibility not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<=v_row.effective_from_tick THEN
  RAISE EXCEPTION 'coverage end requires running simulation and a later effective tick';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_row.unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 IF v_row.lifecycle_state='ended' AND v_row.effective_to_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_responsibility_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_geographic_responsibility_event e
    WHERE e.responsibility_id=p_responsibility_id AND e.event_kind='ended'
    ORDER BY e.responsibility_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_row.lifecycle_state<>'active' OR (v_row.effective_to_tick IS NOT NULL AND v_row.effective_to_tick<=p_effective_tick) THEN
  RAISE EXCEPTION 'geographic responsibility is not active at the requested end tick';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ENDED','police','bp08:coverage:end',1,1,p_effective_tick,0,
  p_idempotency_key,p_actor_ref,'bp08',p_source_ref,NULL,p_responsibility_id,'police_operational',5
 );
 UPDATE sw_police.unit_geographic_responsibility
 SET lifecycle_state='ended',effective_to_tick=p_effective_tick
 WHERE responsibility_id=p_responsibility_id;
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'ended',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_police.personnel_service_engagement s
  JOIN sw_police.career_episode ce ON ce.personnel_id=s.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.unit_membership m ON m.personnel_id=s.personnel_id
   AND m.unit_id=p_host_unit_id AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
  WHERE s.personnel_id=p_supervisor_personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick
    AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
 ) THEN RAISE EXCEPTION 'attachment supervisor must be an active NPC primary member of the host unit'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

    THEN substring(p_actor_ref from length('officer-person:')+1)::integer
    ELSE NULL END
 )
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_unit_id,p_actor_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;
 THEN EXISTS (
   SELECT 1
   FROM sw_police.personnel_service_current p
   JOIN sw_police.unit_command_roles_at_tick(p_tick) r
     ON r.unit_id=p_unit_id
    AND ((r.substantive_holder_personnel_id=p.personnel_id AND r.command_post_id=p_authority_ref)
      OR (r.acting_command_holder_personnel_id=p.personnel_id
          AND r.acting_command_authority_ref=p_authority_ref))
   WHERE p.person_id=substring(p_actor_ref from length('officer-person:')+1)::integer
  )
  ELSE false
 END
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_unit_id,p_actor_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;


CREATE FUNCTION sw_police.end_unit_geographic_responsibility(
 p_responsibility_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_row sw_police.unit_geographic_responsibility%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_responsibility_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_police.personnel_service_engagement s
  JOIN sw_police.career_episode ce ON ce.personnel_id=s.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.unit_membership m ON m.personnel_id=s.personnel_id
   AND m.unit_id=p_host_unit_id AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
  WHERE s.personnel_id=p_supervisor_personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick
    AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
 ) THEN RAISE EXCEPTION 'attachment supervisor must be an active NPC primary member of the host unit'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint)
 TO sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

    THEN substring(p_actor_ref from length('officer-person:')+1)::integer
    ELSE NULL END
 )
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_unit_id,p_actor_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

 OR p_authority_ref IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility end request'; END IF;
 SELECT * INTO v_row FROM sw_police.unit_geographic_responsibility
 WHERE responsibility_id=p_responsibility_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'geographic responsibility not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<=v_row.effective_from_tick THEN
  RAISE EXCEPTION 'coverage end requires running simulation and a later effective tick';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_row.unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 IF v_row.lifecycle_state='ended' AND v_row.effective_to_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_responsibility_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_geographic_responsibility_event e
    WHERE e.responsibility_id=p_responsibility_id AND e.event_kind='ended'
    ORDER BY e.responsibility_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_row.lifecycle_state<>'active' OR (v_row.effective_to_tick IS NOT NULL AND v_row.effective_to_tick<=p_effective_tick) THEN
  RAISE EXCEPTION 'geographic responsibility is not active at the requested end tick';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ENDED','police','bp08:coverage:end',1,1,p_effective_tick,0,
  p_idempotency_key,p_actor_ref,'bp08',p_source_ref,NULL,p_responsibility_id,'police_operational',5
 );
 UPDATE sw_police.unit_geographic_responsibility
 SET lifecycle_state='ended',effective_to_tick=p_effective_tick
 WHERE responsibility_id=p_responsibility_id;
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'ended',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT EXISTS (
  SELECT 1 FROM sw_police.personnel_service_engagement s
  JOIN sw_police.career_episode ce ON ce.personnel_id=s.personnel_id
   AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.unit_membership m ON m.personnel_id=s.personnel_id
   AND m.unit_id=p_host_unit_id AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
  WHERE s.personnel_id=p_supervisor_personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick
    AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
 ) THEN RAISE EXCEPTION 'attachment supervisor must be an active NPC primary member of the host unit'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

    THEN substring(p_actor_ref from length('officer-person:')+1)::integer
    ELSE NULL END
 )
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_responsibility_id uuid,p_unit_id text,p_area_ref text,p_boundary_version text,
 p_responsibility_type text,p_effective_from_tick bigint,p_actor_ref text,
 p_authority_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_responsibility_id IS NULL OR p_unit_id IS NULL OR p_area_ref IS NULL
 OR p_boundary_version IS NULL OR p_responsibility_type NOT IN ('primary','support')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR length(btrim(p_authority_ref)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area_ref,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'coverage assignment requires a running simulation and current effective tick';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area_ref);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
   WHERE u.unit_id=p_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'coverage unit must be an active canonical unit';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_unit_id,p_actor_ref,p_effective_from_tick) THEN
  RAISE EXCEPTION 'actor does not hold current BP05 command authority for this unit';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_geographic_responsibility
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.responsibility_id<>p_responsibility_id OR v_existing.unit_id<>p_unit_id
  OR v_existing.canonical_area_ref<>p_area_ref OR v_existing.boundary_version<>p_boundary_version
  OR v_existing.responsibility_type<>p_responsibility_type
  OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.actor_ref<>p_actor_ref OR v_existing.authority_ref<>p_authority_ref
  OR v_existing.reason<>p_reason OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'coverage idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.responsibility_id,v_existing.lifecycle_state,v_existing.source_event_id;
  RETURN;
 END IF;
 IF p_responsibility_type='primary' AND EXISTS (
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area_ref AND r.responsibility_type='primary'
    AND r.lifecycle_state='active'
    AND coalesce(r.effective_to_tick,9223372036854775807)>=p_effective_from_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_responsibility_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_geographic_responsibility(
  responsibility_id,unit_id,canonical_area_ref,boundary_version,responsibility_type,
  effective_from_tick,lifecycle_state,actor_ref,authority_ref,reason,source_ref,
  source_event_id,idempotency_key
 ) VALUES (
  p_responsibility_id,p_unit_id,p_area_ref,p_boundary_version,p_responsibility_type,
  p_effective_from_tick,'active',p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key
 );
 INSERT INTO sw_police.unit_geographic_responsibility_event(
  responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_responsibility_id,v_event,'assigned',p_effective_from_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_responsibility_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_attachment_id uuid,p_personnel_id uuid,p_home_unit_id text,p_host_unit_id text,
 p_purpose text,p_scope_ref text,p_supervisor_personnel_id uuid,
 p_start_tick bigint,p_end_tick bigint,p_home_approved_by text,p_host_approved_by text,
 p_home_authority_ref text,p_host_authority_ref text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_existing sw_police.unit_temporary_attachment%ROWTYPE;
BEGIN
 IF p_attachment_id IS NULL OR p_personnel_id IS NULL OR p_home_unit_id IS NULL OR p_host_unit_id IS NULL
 OR p_home_unit_id=p_host_unit_id OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope_ref IS NULL OR length(btrim(p_scope_ref)) NOT BETWEEN 1 AND 200
 OR p_supervisor_personnel_id IS NULL OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_end_tick<=p_start_tick
 OR p_home_approved_by IS NULL OR p_host_approved_by IS NULL
 OR p_home_authority_ref IS NULL OR p_host_authority_ref IS NULL
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_personnel_id::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_start_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'attachment requires a running simulation and current effective tick';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_home_unit_id AND lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_host_unit_id AND lifecycle_state='active') THEN
  RAISE EXCEPTION 'home and host must be active canonical units';
 END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
    AND s.effective_from_tick<=p_start_tick AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start_tick)
  WHERE m.personnel_id=p_personnel_id AND m.unit_id=p_home_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_home_unit_id
 ) THEN RAISE EXCEPTION 'person must hold an active NPC primary home-unit post at the attachment start tick'; END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_personnel_id AND a.lifecycle_state IN ('active','suspended')
    AND a.effective_from_tick<=p_end_tick AND a.planned_end_tick>=p_start_tick
 ) THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(p_home_unit_id,p_home_approved_by,p_start_tick)
 OR NOT sw_police.bp08_command_authority_holds_unit(p_host_unit_id,p_host_approved_by,p_start_tick) THEN
  RAISE EXCEPTION 'both home and host unit BP05 command approvals are required';
 END IF;
 SELECT * INTO v_existing FROM sw_police.unit_temporary_attachment WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.attachment_id<>p_attachment_id OR v_existing.personnel_id<>p_personnel_id
  OR v_existing.home_unit_id<>p_home_unit_id OR v_existing.host_unit_id<>p_host_unit_id
  OR v_existing.effective_from_tick<>p_start_tick OR v_existing.planned_end_tick<>p_end_tick
  OR v_existing.purpose<>p_purpose OR v_existing.scope_ref<>p_scope_ref THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with an earlier request';
  END IF;
  RETURN QUERY SELECT v_existing.attachment_id,v_existing.lifecycle_state,
    (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
     WHERE e.attachment_id=v_existing.attachment_id ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;

 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start_tick,0,p_idempotency_key,p_host_approved_by,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,
  supervisor_personnel_id,effective_from_tick,planned_end_tick,lifecycle_state,
  home_authority_ref,host_authority_ref,home_approved_by,host_approved_by,
  source_ref,idempotency_key
 ) VALUES (
  p_attachment_id,p_personnel_id,p_home_unit_id,p_host_unit_id,p_purpose,p_scope_ref,
  p_supervisor_personnel_id,p_start_tick,p_end_tick,'active',
  p_home_authority_ref,p_host_authority_ref,p_home_approved_by,p_host_approved_by,
  p_source_ref,p_idempotency_key
 );
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'created',p_start_tick,p_host_approved_by,
   p_host_authority_ref,p_purpose,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_attachment_id uuid,p_actor_ref text,p_authority_ref text,p_reason text,
 p_source_ref text,p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_attachment sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 IF p_attachment_id IS NULL OR p_actor_ref IS NULL OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_attachment FROM sw_police.unit_temporary_attachment
 WHERE attachment_id=p_attachment_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_attachment.effective_from_tick THEN
  RAISE EXCEPTION 'attachment return requires running simulation and valid chronology';
 END IF;
 IF NOT sw_police.bp08_command_authority_holds_unit(v_attachment.home_unit_id,p_actor_ref,p_effective_tick)
 AND NOT sw_police.bp08_command_authority_holds_unit(v_attachment.host_unit_id,p_actor_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'attachment return requires home or host command authority';
 END IF;
 IF v_attachment.lifecycle_state='ended' AND v_attachment.actual_end_tick=p_effective_tick THEN
  RETURN QUERY SELECT p_attachment_id,'ended'::text,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=p_attachment_id AND e.event_kind='returned' ORDER BY e.attachment_event_id DESC LIMIT 1);
  RETURN;
 END IF;
 IF v_attachment.lifecycle_state NOT IN ('active','suspended') THEN
  RAISE EXCEPTION 'only active or suspended attachment can be returned';
 END IF;
 v_event:=sw_runtime.submit_event_work(
  'UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp08',p_source_ref,
  NULL,p_attachment_id,'police_operational',5
 );
 UPDATE sw_police.unit_temporary_attachment
 SET lifecycle_state='ended',actual_end_tick=p_effective_tick
 WHERE attachment_id=p_attachment_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES (p_attachment_id,v_event,'returned',p_effective_tick,p_actor_ref,p_authority_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_attachment_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(
 responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY
 SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,
 sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,
 sw_police.unit_temporary_attachment_event
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.unit_geographic_responsibility IS
 'Effective-dated BP02 canonical district/neighbourhood responsibility. Exactly one primary lead is permitted for an area and overlapping tick interval; support is explicitly secondary. Geometry and boundary identity remain BP02-authoritative.';
COMMENT ON TABLE sw_police.unit_temporary_attachment IS
 'Temporary cross-unit NPC attachment with a continuing home unit, separate host unit, dual command approvals, supervisor, scope and immutable lifecycle events. Does not transfer a substantive BP05 post or increase establishment.';
COMMIT;

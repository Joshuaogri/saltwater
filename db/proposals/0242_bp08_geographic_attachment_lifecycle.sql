-- BP08 canonical geographic responsibility and attachment lifecycle.
-- This is the clean, single installable replacement for the superseded 0240 draft.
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
 CHECK(canonical_area_ref LIKE 'bp02:bp02_district:%' OR canonical_area_ref LIKE 'bp02:bp02_neighbourhood:%')
);
CREATE INDEX unit_geographic_responsibility_area_idx
 ON sw_police.unit_geographic_responsibility(canonical_area_ref,effective_from_tick,effective_to_tick);

CREATE TABLE sw_police.unit_geographic_responsibility_event (
 responsibility_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 responsibility_id uuid NOT NULL REFERENCES sw_police.unit_geographic_responsibility(responsibility_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('assigned','ended')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL, authority_ref text NOT NULL, reason text NOT NULL, source_ref text NOT NULL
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
 home_authority_ref text NOT NULL, host_authority_ref text NOT NULL,
 home_approved_by text NOT NULL, host_approved_by text NOT NULL,
 extension_count smallint NOT NULL DEFAULT 0 CHECK(extension_count BETWEEN 0 AND 1),
 request_fingerprint text NOT NULL,
 source_ref text NOT NULL, idempotency_key text NOT NULL UNIQUE,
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
 actor_ref text NOT NULL, authority_ref text NOT NULL, reason text NOT NULL, source_ref text NOT NULL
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
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT CASE WHEN p_actor_ref ~ '^officer-person:[1-9][0-9]*$' THEN EXISTS(
  SELECT 1 FROM sw_police.personnel_service_current p
  JOIN sw_police.unit_command_roles_at_tick(p_tick) r
   ON r.unit_id=p_unit_id AND
    (r.substantive_holder_personnel_id=p.personnel_id OR r.acting_command_holder_personnel_id=p.personnel_id)
  WHERE p.person_id=substring(p_actor_ref from length('officer-person:')+1)::integer
 ) ELSE false END
$bp08$;

CREATE FUNCTION sw_police.bp08_command_authority_matches_unit(
 p_unit_id text,p_actor_ref text,p_authority_ref text,p_tick bigint
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp08$
 SELECT CASE WHEN p_actor_ref ~ '^officer-person:[1-9][0-9]*$' THEN EXISTS(
  SELECT 1 FROM sw_police.personnel_service_current p
  JOIN sw_police.unit_command_roles_at_tick(p_tick) r ON r.unit_id=p_unit_id
   AND ((r.substantive_holder_personnel_id=p.personnel_id AND r.command_post_id=p_authority_ref)
     OR (r.acting_command_holder_personnel_id=p.personnel_id AND r.acting_command_authority_ref=p_authority_ref))
  WHERE p.person_id=substring(p_actor_ref from length('officer-person:')+1)::integer
 ) ELSE false END
$bp08$;

CREATE FUNCTION sw_police.assign_unit_geographic_responsibility(
 p_id uuid,p_unit text,p_area text,p_boundary text,p_kind text,p_tick bigint,
 p_actor text,p_authority text,p_reason text,p_source text,p_key text
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_old sw_police.unit_geographic_responsibility%ROWTYPE;
BEGIN
 IF p_id IS NULL OR p_unit IS NULL OR p_area IS NULL OR p_boundary IS NULL
 OR p_kind NOT IN ('primary','support') OR p_tick IS NULL OR p_tick<0
 OR p_actor IS NULL OR p_actor !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority IS NULL OR length(btrim(p_authority)) NOT BETWEEN 1 AND 200
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source IS NULL OR length(btrim(p_source)) NOT BETWEEN 1 AND 200
 OR p_key IS NULL OR p_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility request'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:COVERAGE:'||p_area,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_tick<v_runtime.world_tick
 THEN RAISE EXCEPTION 'coverage assignment requires running simulation and current tick'; END IF;
 PERFORM sw_runtime.resolve_bp02_location(p_area);
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile WHERE unit_id=p_unit AND lifecycle_state='active')
 THEN RAISE EXCEPTION 'coverage unit must be an active canonical unit'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_unit,p_actor,p_authority,p_tick)
 THEN RAISE EXCEPTION 'actor and authority reference do not match current BP05 unit command'; END IF;
 SELECT * INTO v_old FROM sw_police.unit_geographic_responsibility WHERE idempotency_key=p_key;
 IF FOUND THEN
  IF v_old.responsibility_id<>p_id OR v_old.unit_id<>p_unit OR v_old.canonical_area_ref<>p_area
   OR v_old.boundary_version<>p_boundary OR v_old.responsibility_type<>p_kind
   OR v_old.effective_from_tick<>p_tick OR v_old.actor_ref<>p_actor
   OR v_old.authority_ref<>p_authority OR v_old.reason<>p_reason OR v_old.source_ref<>p_source
  THEN RAISE EXCEPTION 'coverage idempotency key conflicts with previous request'; END IF;
  RETURN QUERY SELECT v_old.responsibility_id,v_old.lifecycle_state,v_old.source_event_id; RETURN;
 END IF;
 IF p_kind='primary' AND EXISTS(
  SELECT 1 FROM sw_police.unit_geographic_responsibility r
  WHERE r.canonical_area_ref=p_area AND r.responsibility_type='primary' AND r.lifecycle_state='active'
   AND coalesce(r.effective_to_tick,9223372036854775807)>p_tick
 ) THEN RAISE EXCEPTION 'a primary unit already owns this BP02 area at the requested tick'; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_COVERAGE_ASSIGNED','police','bp08:coverage:assign',1,1,
  p_tick,0,p_key,p_actor,'bp08',p_source,NULL,p_id,'police_operational',5);
 INSERT INTO sw_police.unit_geographic_responsibility VALUES
  (p_id,p_unit,p_area,p_boundary,p_kind,p_tick,NULL,'active',p_actor,p_authority,p_reason,p_source,v_event,p_key);
 INSERT INTO sw_police.unit_geographic_responsibility_event
  (responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref)
 VALUES(p_id,v_event,'assigned',p_tick,p_actor,p_authority,p_reason,p_source);
 RETURN QUERY SELECT p_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_geographic_responsibility(
 p_id uuid,p_actor text,p_authority text,p_reason text,p_source text,p_key text,p_tick bigint
) RETURNS TABLE(responsibility_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_row sw_police.unit_geographic_responsibility%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 SELECT * INTO v_row FROM sw_police.unit_geographic_responsibility WHERE unit_geographic_responsibility.responsibility_id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'geographic responsibility not found'; END IF;
 IF p_actor IS NULL OR p_authority IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source IS NULL OR p_key IS NULL OR p_tick IS NULL OR p_tick<0
 THEN RAISE EXCEPTION 'invalid BP08 geographic responsibility end request'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_tick<v_runtime.world_tick
 OR p_tick<=v_row.effective_from_tick THEN RAISE EXCEPTION 'coverage end requires running simulation and later effective tick'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(v_row.unit_id,p_actor,p_authority,p_tick)
 THEN RAISE EXCEPTION 'actor and authority reference do not match current BP05 unit command'; END IF;
 IF v_row.lifecycle_state='ended' AND v_row.effective_to_tick=p_tick THEN
  RETURN QUERY SELECT p_id,'ended'::text,(SELECT e.source_event_id FROM sw_police.unit_geographic_responsibility_event e
   WHERE e.responsibility_id=p_id AND e.event_kind='ended' ORDER BY e.responsibility_event_id DESC LIMIT 1); RETURN;
 END IF;
 IF v_row.lifecycle_state<>'active' THEN RAISE EXCEPTION 'geographic responsibility is not active'; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_COVERAGE_ENDED','police','bp08:coverage:end',1,1,
  p_tick,0,p_key,p_actor,'bp08',p_source,NULL,p_id,'police_operational',5);
 UPDATE sw_police.unit_geographic_responsibility r SET lifecycle_state='ended',effective_to_tick=p_tick
 WHERE r.responsibility_id=p_id;
 INSERT INTO sw_police.unit_geographic_responsibility_event
  (responsibility_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref)
 VALUES(p_id,v_event,'ended',p_tick,p_actor,p_authority,p_reason,p_source);
 RETURN QUERY SELECT p_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.create_unit_temporary_attachment(
 p_id uuid,p_person uuid,p_home text,p_host text,p_purpose text,p_scope text,p_supervisor uuid,
 p_start bigint,p_end bigint,p_home_actor text,p_host_actor text,p_home_authority text,
 p_host_authority text,p_source text,p_key text
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_event bigint; v_old sw_police.unit_temporary_attachment%ROWTYPE; v_fingerprint text;
BEGIN
 IF p_id IS NULL OR p_person IS NULL OR p_home IS NULL OR p_host IS NULL OR p_home=p_host
 OR p_purpose IS NULL OR length(btrim(p_purpose)) NOT BETWEEN 3 AND 1000
 OR p_scope IS NULL OR length(btrim(p_scope)) NOT BETWEEN 1 AND 200 OR p_supervisor IS NULL
 OR p_start IS NULL OR p_end IS NULL OR p_end<=p_start OR p_home_actor IS NULL OR p_host_actor IS NULL
 OR p_home_authority IS NULL OR p_host_authority IS NULL OR p_source IS NULL OR p_key IS NULL
 THEN RAISE EXCEPTION 'invalid BP08 temporary attachment request'; END IF;
 v_fingerprint:=md5(concat_ws('|',p_id::text,p_person::text,p_home,p_host,p_purpose,p_scope,
  p_supervisor::text,p_start,p_end,p_home_actor,p_host_actor,p_home_authority,p_host_authority,p_source,p_key));
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:ATTACHMENT:'||p_person::text,0));
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_start<v_runtime.world_tick
 THEN RAISE EXCEPTION 'attachment requires running simulation and current tick'; END IF;
 SELECT * INTO v_old FROM sw_police.unit_temporary_attachment
 WHERE idempotency_key=p_key FOR UPDATE;
 IF FOUND THEN
  IF v_old.request_fingerprint IS DISTINCT FROM v_fingerprint THEN
   RAISE EXCEPTION 'attachment idempotency key conflicts with previous request';
  END IF;
  RETURN QUERY SELECT v_old.attachment_id,v_old.lifecycle_state,
   (SELECT e.source_event_id FROM sw_police.unit_temporary_attachment_event e
    WHERE e.attachment_id=v_old.attachment_id AND e.event_kind='created'
    ORDER BY e.attachment_event_id LIMIT 1);
  RETURN;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u WHERE u.unit_id=p_home AND u.lifecycle_state='active')
 OR NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u WHERE u.unit_id=p_host AND u.lifecycle_state='active')
 THEN RAISE EXCEPTION 'home and host units must be active'; END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.unit_membership m
  JOIN sw_police.career_episode ce ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.personnel_service_engagement s ON s.personnel_id=m.personnel_id AND s.is_primary AND s.service_state='active'
   AND s.effective_from_tick<=p_start AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start)
  WHERE m.personnel_id=p_person AND m.unit_id=p_home AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start)
   AND sw_police.authorised_post_component_owner_at(m.post_id,p_start)=p_home
 ) THEN RAISE EXCEPTION 'person must have an active NPC primary home-unit post'; END IF;
 IF NOT EXISTS(
  SELECT 1 FROM sw_police.personnel_service_engagement s
  JOIN sw_police.career_episode ce ON ce.personnel_id=s.personnel_id AND ce.player_id IS NULL AND ce.career_status='active'
  JOIN sw_police.unit_membership m ON m.personnel_id=s.personnel_id AND m.unit_id=p_host AND m.membership_type='primary'
   AND m.effective_from_tick<=p_start AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_start)
   AND sw_police.authorised_post_component_owner_at(m.post_id,p_start)=p_host
  WHERE s.personnel_id=p_supervisor AND s.is_primary AND s.service_state='active'
   AND s.effective_from_tick<=p_start AND (s.effective_to_tick IS NULL OR s.effective_to_tick>=p_start)
 ) THEN RAISE EXCEPTION 'attachment supervisor must be an active NPC primary member of the host unit'; END IF;
 IF EXISTS(SELECT 1 FROM sw_police.unit_temporary_attachment a
  WHERE a.personnel_id=p_person AND a.lifecycle_state IN ('active','suspended')
   AND a.effective_from_tick<=p_end AND a.planned_end_tick>=p_start)
 THEN RAISE EXCEPTION 'person already has an overlapping temporary attachment'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_home,p_home_actor,p_home_authority,p_start)
 OR NOT sw_police.bp08_command_authority_matches_unit(p_host,p_host_actor,p_host_authority,p_start)
 THEN RAISE EXCEPTION 'both home and host BP05 command approvals are required'; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_ATTACHMENT_CREATED','police','bp08:attachment:create',1,1,
  p_start,0,p_key,p_host_actor,'bp08',p_source,NULL,p_id,'police_operational',5);
 INSERT INTO sw_police.unit_temporary_attachment(
  attachment_id,personnel_id,home_unit_id,host_unit_id,purpose,scope_ref,supervisor_personnel_id,
  effective_from_tick,planned_end_tick,lifecycle_state,home_authority_ref,host_authority_ref,
  home_approved_by,host_approved_by,request_fingerprint,source_ref,idempotency_key
 ) VALUES(p_id,p_person,p_home,p_host,p_purpose,p_scope,p_supervisor,p_start,p_end,'active',
  p_home_authority,p_host_authority,p_home_actor,p_host_actor,v_fingerprint,p_source,p_key);
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_id,v_event,'created',p_start,p_host_actor,p_host_authority,p_purpose,p_source);
 RETURN QUERY SELECT p_id,'active'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.extend_unit_temporary_attachment(
 p_id uuid,p_new_end bigint,p_actor text,p_authority text,p_reason text,p_source text,p_key text,p_tick bigint
) RETURNS TABLE(attachment_id uuid,planned_end_tick bigint,extension_count smallint,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_row sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 SELECT * INTO v_row FROM sw_police.unit_temporary_attachment WHERE unit_temporary_attachment.attachment_id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 IF p_new_end IS NULL OR p_actor IS NULL OR p_authority IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000 OR p_source IS NULL OR p_key IS NULL
 OR p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'invalid BP08 attachment extension'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_tick<v_runtime.world_tick
 OR p_new_end<=p_tick THEN RAISE EXCEPTION 'attachment extension requires running simulation and future expiry'; END IF;
 SELECT e.source_event_id INTO v_event
 FROM sw_police.unit_temporary_attachment_event e
 JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
 WHERE e.attachment_id=p_id AND e.event_kind='extended' AND w.idempotency_key=p_key
  AND e.actor_ref=p_actor AND e.authority_ref=p_authority AND e.reason=p_reason
  AND e.source_ref=p_source AND e.effective_tick=p_tick;
 IF FOUND THEN
  RETURN QUERY SELECT p_id,v_row.planned_end_tick,v_row.extension_count,v_event; RETURN;
 END IF;
 IF p_new_end<=v_row.planned_end_tick THEN RAISE EXCEPTION 'extension must move expiry later'; END IF;
 IF v_row.lifecycle_state<>'active' OR v_row.extension_count<>0 THEN
  RAISE EXCEPTION 'attachment can be extended once only while active'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(v_row.home_unit_id,p_actor,p_authority,p_tick)
 AND NOT sw_police.bp08_command_authority_matches_unit(v_row.host_unit_id,p_actor,p_authority,p_tick)
 THEN RAISE EXCEPTION 'attachment extension requires home or host command authority'; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_ATTACHMENT_EXTENDED','police','bp08:attachment:extend',1,1,
  p_tick,0,p_key,p_actor,'bp08',p_source,NULL,p_id,'police_operational',5);
 UPDATE sw_police.unit_temporary_attachment SET planned_end_tick=p_new_end,extension_count=1
 WHERE unit_temporary_attachment.attachment_id=p_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_id,v_event,'extended',p_tick,p_actor,p_authority,p_reason,p_source);
 RETURN QUERY SELECT p_id,p_new_end,1::smallint,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.end_unit_temporary_attachment(
 p_id uuid,p_actor text,p_authority text,p_reason text,p_source text,p_key text,p_tick bigint
) RETURNS TABLE(attachment_id uuid,lifecycle_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_row sw_police.unit_temporary_attachment%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event bigint;
BEGIN
 SELECT * INTO v_row FROM sw_police.unit_temporary_attachment a WHERE a.attachment_id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'attachment not found'; END IF;
 IF p_actor IS NULL OR p_authority IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source IS NULL OR p_key IS NULL OR p_tick IS NULL OR p_tick<0 THEN
  RAISE EXCEPTION 'invalid BP08 attachment return request'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present OR p_tick<v_runtime.world_tick
 OR p_tick<v_row.effective_from_tick THEN RAISE EXCEPTION 'attachment return requires running simulation and valid chronology'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(v_row.home_unit_id,p_actor,p_authority,p_tick)
 AND NOT sw_police.bp08_command_authority_matches_unit(v_row.host_unit_id,p_actor,p_authority,p_tick)
 THEN RAISE EXCEPTION 'attachment return requires home or host command authority'; END IF;
 SELECT e.source_event_id INTO v_event
 FROM sw_police.unit_temporary_attachment_event e
 JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
 WHERE e.attachment_id=p_id AND e.event_kind='returned' AND w.idempotency_key=p_key
  AND e.actor_ref=p_actor AND e.authority_ref=p_authority AND e.reason=p_reason
  AND e.source_ref=p_source AND e.effective_tick=p_tick;
 IF FOUND THEN RETURN QUERY SELECT p_id,'ended'::text,v_event; RETURN; END IF;
 IF v_row.lifecycle_state NOT IN ('active','suspended') THEN RAISE EXCEPTION 'attachment is not active'; END IF;
 v_event:=sw_runtime.submit_event_work('UNIT_ATTACHMENT_RETURNED','police','bp08:attachment:return',1,1,
  p_tick,0,p_key,p_actor,'bp08',p_source,NULL,p_id,'police_operational',5);
 UPDATE sw_police.unit_temporary_attachment a SET lifecycle_state='ended',actual_end_tick=p_tick WHERE a.attachment_id=p_id;
 INSERT INTO sw_police.unit_temporary_attachment_event(
  attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
 ) VALUES(p_id,v_event,'returned',p_tick,p_actor,p_authority,p_reason,p_source);
 RETURN QUERY SELECT p_id,'ended'::text,v_event;
END
$bp08$;

CREATE FUNCTION sw_police.unit_geographic_responsibility_at_tick(p_tick bigint)
RETURNS TABLE(responsibility_id uuid,unit_id text,canonical_area_ref text,boundary_version text,
 responsibility_type text,effective_from_tick bigint,effective_to_tick bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,sw_police
AS $bp08$
BEGIN
 IF p_tick IS NULL OR p_tick<0 THEN RAISE EXCEPTION 'BP08 geographic reader requires a non-negative tick'; END IF;
 RETURN QUERY SELECT r.responsibility_id,r.unit_id,r.canonical_area_ref,r.boundary_version,
  r.responsibility_type,r.effective_from_tick,r.effective_to_tick
 FROM sw_police.unit_geographic_responsibility r
 WHERE r.lifecycle_state='active' AND r.effective_from_tick<=p_tick
  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>p_tick)
 ORDER BY r.canonical_area_ref,r.responsibility_type,r.unit_id;
END
$bp08$;

CREATE FUNCTION sw_police.expire_due_unit_temporary_attachments(
 p_effective_tick bigint,p_source_ref text
) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_row sw_police.unit_temporary_attachment%ROWTYPE;
 v_event bigint; v_count integer:=0; v_key text;
BEGIN
 IF p_effective_tick IS NULL OR p_effective_tick<0 OR p_source_ref IS NULL
 OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'invalid BP08 attachment expiry batch'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<>v_runtime.world_tick THEN
  RAISE EXCEPTION 'BP08 attachment expiry requires the exact current BP37 simulation tick'; END IF;
 FOR v_row IN
  SELECT a.* FROM sw_police.unit_temporary_attachment a
  WHERE a.lifecycle_state IN ('active','suspended')
   AND a.planned_end_tick<=p_effective_tick
  ORDER BY a.planned_end_tick,a.attachment_id
  FOR UPDATE
 LOOP
  v_key:='bp08:attachment-expiry:'||v_row.attachment_id::text;
  IF EXISTS(
   SELECT 1 FROM sw_police.unit_temporary_attachment_event e
   JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
   WHERE e.attachment_id=v_row.attachment_id AND e.event_kind='expired'
    AND w.idempotency_key=v_key
  ) THEN CONTINUE; END IF;
  v_event:=sw_runtime.submit_event_work(
   'UNIT_ATTACHMENT_EXPIRED','police','bp08:attachment:expire',1,1,
   p_effective_tick,0,v_key,'system:bp37','bp37',p_source_ref,NULL,
   v_row.attachment_id,'police_operational',5
  );
  UPDATE sw_police.unit_temporary_attachment a
  SET lifecycle_state='expired',actual_end_tick=a.planned_end_tick
  WHERE a.attachment_id=v_row.attachment_id;
  INSERT INTO sw_police.unit_temporary_attachment_event(
   attachment_id,source_event_id,event_kind,effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES(v_row.attachment_id,v_event,'expired',p_effective_tick,
   'system:bp37','BP37:scheduled-attachment-expiry',
   'Approved temporary attachment reached its effective end tick',p_source_ref);
  v_count:=v_count+1;
 END LOOP;
 RETURN v_count;
END
$bp08$;

REVOKE ALL ON sw_police.unit_geographic_responsibility,sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,sw_police.unit_temporary_attachment_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_geographic_responsibility,sw_police.unit_geographic_responsibility_event,
 sw_police.unit_temporary_attachment,sw_police.unit_temporary_attachment_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.bp08_command_authority_holds_unit(text,text,bigint),
 sw_police.bp08_command_authority_matches_unit(text,text,text,bigint),
 sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.extend_unit_temporary_attachment(uuid,bigint,text,text,text,text,text,bigint),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.expire_due_unit_temporary_attachments(bigint,text),
 sw_police.unit_geographic_responsibility_at_tick(bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.unit_geographic_responsibility_at_tick(bigint)
 TO sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.assign_unit_geographic_responsibility(uuid,text,text,text,text,bigint,text,text,text,text,text),
 sw_police.end_unit_geographic_responsibility(uuid,text,text,text,text,text,bigint),
 sw_police.create_unit_temporary_attachment(uuid,uuid,text,text,text,text,uuid,bigint,bigint,text,text,text,text,text,text),
 sw_police.extend_unit_temporary_attachment(uuid,bigint,text,text,text,text,text,bigint),
 sw_police.end_unit_temporary_attachment(uuid,text,text,text,text,text,bigint),
 sw_police.expire_due_unit_temporary_attachments(bigint,text)
 TO sw_game_command;

COMMENT ON COLUMN sw_police.unit_temporary_attachment.extension_count IS 'At most one approved extension; BP37 remains the authority for mapping simulation-day policy to effective ticks.';
COMMIT;

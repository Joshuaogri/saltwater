-- BP08: controlled unit-level resource readiness attestations.
-- This is a fictional simulation readiness package, not an itemised real-world asset inventory.
BEGIN;

CREATE TABLE sw_police.unit_resource_readiness (
  resource_readiness_id uuid PRIMARY KEY,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  resource_package_ref text NOT NULL
    CHECK (resource_package_ref='SWPS-UNIT-BASELINE-OPERATIONAL-V1'),
  readiness_state text NOT NULL CHECK (readiness_state='verified_ready'),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick>=0),
  effective_to_tick bigint,
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT unit_resource_readiness_effective_ck
    CHECK (effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
  CONSTRAINT unit_resource_readiness_unit_tick_uq UNIQUE(unit_id,effective_from_tick)
);

ALTER TABLE sw_police.unit_resource_readiness OWNER TO sw_police_owner;

CREATE OR REPLACE VIEW sw_police.unit_readiness AS
WITH runtime AS (
  SELECT state.world_tick
  FROM sw_runtime.state
  WHERE state.singleton=1
), membership_summary AS (
  SELECT um.unit_id,
    count(DISTINCT um.personnel_id)::integer AS active_members,
    count(DISTINCT um.personnel_id) FILTER (WHERE rd.rank_order>=2)::integer AS supervisory_members
  FROM sw_police.unit_membership um
  JOIN runtime runtime_1 ON true
  JOIN sw_police.personnel_service_current service
    ON service.personnel_id=um.personnel_id
   AND service.service_state=ANY(ARRAY['active'::text,'probationary'::text])
  JOIN sw_police.personnel person
    ON person.personnel_id=um.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  JOIN sw_police.career_episode career
    ON career.personnel_id=um.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'::text
  LEFT JOIN LATERAL (
    SELECT cra.rank_code
    FROM sw_police.career_rank_assignment cra
    WHERE cra.personnel_id=um.personnel_id
      AND cra.effective_from_tick<=runtime_1.world_tick
      AND (cra.effective_to_tick IS NULL OR cra.effective_to_tick>=runtime_1.world_tick)
    ORDER BY cra.effective_from_tick DESC,cra.career_rank_assignment_id DESC
    LIMIT 1
  ) current_rank ON true
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=current_rank.rank_code
  WHERE um.membership_type=ANY(ARRAY['primary'::text,'attachment'::text,'temporary_task_group'::text])
    AND um.effective_from_tick<=runtime_1.world_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime_1.world_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime_1.world_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,runtime_1.world_tick)=um.unit_id
  GROUP BY um.unit_id
), capability_summary AS (
  SELECT readiness.unit_id,
    count(*)::integer AS declared_capability_count,
    count(*) FILTER (WHERE readiness.qualification_readiness='verified'::text)::integer AS verified_capability_count,
    CASE
      WHEN count(*)=0 THEN 'unknown'::text
      WHEN bool_and(readiness.qualification_readiness='verified'::text) THEN 'verified'::text
      WHEN bool_or(readiness.qualification_readiness='gap'::text) THEN 'gap'::text
      ELSE 'unknown'::text
    END AS capability_qualification_readiness
  FROM sw_police.unit_capability_qualification_readiness readiness
  GROUP BY readiness.unit_id
), resource_summary AS (
  SELECT resource.unit_id,
    bool_or(
      resource.readiness_state='verified_ready'
      AND resource.effective_from_tick<=runtime.world_tick
      AND (resource.effective_to_tick IS NULL OR resource.effective_to_tick>=runtime.world_tick)
    ) AS resources_ready
  FROM sw_police.unit_resource_readiness resource
  CROSS JOIN runtime
  GROUP BY resource.unit_id
)
SELECT
  u.unit_id,
  c.official_name,
  u.unit_type_code,
  u.functional_domain,
  u.dispatchable,
  u.minimum_crew_size,
  u.target_crew_size,
  u.maximum_crew_size,
  COALESCE(m.active_members,0) AS active_members,
  s.operational_status,
  u.lifecycle_state='active'::text
    AND u.dispatchable
    AND s.operational_status='available'::text
    AND COALESCE(m.active_members,0)>=u.minimum_crew_size
    AND COALESCE(m.supervisory_members,0)>=1 AS staffing_eligible,
  u.lifecycle_state='active'::text
    AND u.dispatchable
    AND s.operational_status='available'::text
    AND COALESCE(m.active_members,0)>=u.minimum_crew_size
    AND COALESCE(m.supervisory_members,0)>=1
    AND COALESCE(res.resources_ready,false)
    AND COALESCE(cap.capability_qualification_readiness,'unknown'::text)='verified'::text
    AS dispatch_eligible,
  CASE
    WHEN u.lifecycle_state<>'active'::text THEN 'unit_not_active'::text
    WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'::text
    WHEN s.operational_status<>'available'::text THEN 'unit_not_verified_available'::text
    WHEN COALESCE(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'::text
    WHEN COALESCE(m.supervisory_members,0)<1 THEN 'supervisor_not_present'::text
    WHEN COALESCE(cap.capability_qualification_readiness,'unknown'::text)='gap'::text THEN 'capability_qualification_gap'::text
    WHEN COALESCE(cap.capability_qualification_readiness,'unknown'::text)='unknown'::text THEN 'capability_qualification_policy_not_configured'::text
    WHEN NOT COALESCE(res.resources_ready,false) THEN 'resource_readiness_not_verified'::text
    ELSE 'dispatch_ready'::text
  END AS readiness_reason,
  COALESCE(res.resources_ready,false) AS resources_ready,
  COALESCE(m.supervisory_members,0) AS supervisory_members,
  NOT u.dispatchable OR COALESCE(m.supervisory_members,0)>=1 AS supervision_eligible,
  runtime.world_tick AS readiness_tick,
  COALESCE(cap.capability_qualification_readiness,'unknown'::text) AS capability_qualification_readiness,
  COALESCE(cap.declared_capability_count,0) AS declared_capability_count,
  COALESCE(cap.verified_capability_count,0) AS verified_capability_count
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
JOIN sw_police.unit_current_status s USING(unit_id)
CROSS JOIN runtime
LEFT JOIN membership_summary m USING(unit_id)
LEFT JOIN capability_summary cap USING(unit_id)
LEFT JOIN resource_summary res USING(unit_id);

ALTER VIEW sw_police.unit_readiness OWNER TO sw_police_owner;

CREATE FUNCTION sw_police.record_unit_resource_readiness(
  p_unit_id text,
  p_resource_package_ref text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_effective_from_tick bigint,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_auth
AS $function$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_readiness sw_police.unit_readiness%ROWTYPE;
  v_existing sw_police.unit_resource_readiness%ROWTYPE;
  v_person_id integer;
  v_actor sw_police.personnel%ROWTYPE;
  v_service sw_police.personnel_service_current%ROWTYPE;
  v_id uuid;
BEGIN
  IF length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_resource_package_ref IS DISTINCT FROM 'SWPS-UNIT-BASELINE-OPERATIONAL-V1'
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 160
     OR p_idempotency_key IS NULL
     OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}
    RAISE EXCEPTION 'invalid BP08 unit resource readiness attestation';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.bootstrap_open
     OR p_effective_from_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit resource readiness requires the running simulation at its current tick';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_resource_readiness
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.resource_package_ref<>p_resource_package_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'unit resource readiness idempotency key conflicts with different data';
    END IF;
    RETURN v_existing.resource_readiness_id;
  END IF;

  SELECT * INTO STRICT v_unit
  FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id
  FOR SHARE;
  IF NOT v_unit.dispatchable OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'resource readiness attestation is restricted to active dispatchable units';
  END IF;

  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'resource readiness requires the substantive unit command appointment';
  END IF;

  v_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player characters cannot issue NPC unit resource readiness attestations';
  END IF;

  SELECT * INTO STRICT v_actor
  FROM sw_police.personnel
  WHERE person_id=v_person_id
  FOR SHARE;
  IF v_actor.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_actor.dossier_state<>'serving'
     OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'resource readiness attestation actor must be a verified serving sworn NPC';
  END IF;

  SELECT * INTO v_service
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_actor.personnel_id;
  IF NOT FOUND OR v_service.service_state NOT IN ('active','probationary') THEN
    RAISE EXCEPTION 'resource readiness attestation actor must have active service';
  END IF;

  SELECT * INTO STRICT v_readiness
  FROM sw_police.unit_readiness
  WHERE unit_id=p_unit_id;
  IF NOT v_readiness.staffing_eligible
     OR v_readiness.operational_status<>'available'
     OR v_readiness.capability_qualification_readiness<>'verified' THEN
    RAISE EXCEPTION 'unit staffing, supervision, availability and capability qualification readiness must pass before resource attestation';
  END IF;

  v_id:=md5(p_idempotency_key || ':resource-readiness')::uuid;
  INSERT INTO sw_police.unit_resource_readiness(
    resource_readiness_id,unit_id,resource_package_ref,readiness_state,
    effective_from_tick,effective_to_tick,actor_ref,authority_ref,reason,
    source_ref,idempotency_key
  ) VALUES (
    v_id,p_unit_id,p_resource_package_ref,'verified_ready',
    p_effective_from_tick,NULL,p_actor_ref,p_authority_ref,p_reason,
    p_source_ref,p_idempotency_key
  );

  RETURN v_id;
END;
$function$;

ALTER FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  OWNER TO sw_police_owner;

REVOKE ALL ON sw_police.unit_resource_readiness FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON sw_police.unit_resource_readiness FROM sw_game_command;
GRANT SELECT ON sw_police.unit_resource_readiness TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  TO sw_game_command;

COMMIT;

     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 160
     OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$' THEN
    RAISE EXCEPTION 'invalid BP08 unit resource readiness attestation';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.bootstrap_open
     OR p_effective_from_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit resource readiness requires the running simulation at its current tick';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_resource_readiness
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.resource_package_ref<>p_resource_package_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'unit resource readiness idempotency key conflicts with different data';
    END IF;
    RETURN v_existing.resource_readiness_id;
  END IF;

  SELECT * INTO STRICT v_unit
  FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id
  FOR SHARE;
  IF NOT v_unit.dispatchable OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'resource readiness attestation is restricted to active dispatchable units';
  END IF;

  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'resource readiness requires the substantive unit command appointment';
  END IF;

  v_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player characters cannot issue NPC unit resource readiness attestations';
  END IF;

  SELECT * INTO STRICT v_actor
  FROM sw_police.personnel
  WHERE person_id=v_person_id
  FOR SHARE;
  IF v_actor.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_actor.dossier_state<>'serving'
     OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'resource readiness attestation actor must be a verified serving sworn NPC';
  END IF;

  SELECT * INTO v_service
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_actor.personnel_id;
  IF NOT FOUND OR v_service.service_state NOT IN ('active','probationary') THEN
    RAISE EXCEPTION 'resource readiness attestation actor must have active service';
  END IF;

  SELECT * INTO STRICT v_readiness
  FROM sw_police.unit_readiness
  WHERE unit_id=p_unit_id;
  IF NOT v_readiness.staffing_eligible
     OR v_readiness.operational_status<>'available'
     OR v_readiness.capability_qualification_readiness<>'verified' THEN
    RAISE EXCEPTION 'unit staffing, supervision, availability and capability qualification readiness must pass before resource attestation';
  END IF;

  v_id:=md5(p_idempotency_key || ':resource-readiness')::uuid;
  INSERT INTO sw_police.unit_resource_readiness(
    resource_readiness_id,unit_id,resource_package_ref,readiness_state,
    effective_from_tick,effective_to_tick,actor_ref,authority_ref,reason,
    source_ref,idempotency_key
  ) VALUES (
    v_id,p_unit_id,p_resource_package_ref,'verified_ready',
    p_effective_from_tick,NULL,p_actor_ref,p_authority_ref,p_reason,
    p_source_ref,p_idempotency_key
  );

  RETURN v_id;
END;
$function$;

ALTER FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  OWNER TO sw_police_owner;

REVOKE ALL ON sw_police.unit_resource_readiness FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON sw_police.unit_resource_readiness FROM sw_game_command;
GRANT SELECT ON sw_police.unit_resource_readiness TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  TO sw_game_command;

COMMIT;
 THEN
    RAISE EXCEPTION 'invalid BP08 unit resource readiness attestation';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.bootstrap_open
     OR p_effective_from_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit resource readiness requires the running simulation at its current tick';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_resource_readiness
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.resource_package_ref<>p_resource_package_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'unit resource readiness idempotency key conflicts with different data';
    END IF;
    RETURN v_existing.resource_readiness_id;
  END IF;

  SELECT * INTO STRICT v_unit
  FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id
  FOR SHARE;
  IF NOT v_unit.dispatchable OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'resource readiness attestation is restricted to active dispatchable units';
  END IF;

  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'resource readiness requires the substantive unit command appointment';
  END IF;

  v_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player characters cannot issue NPC unit resource readiness attestations';
  END IF;

  SELECT * INTO STRICT v_actor
  FROM sw_police.personnel
  WHERE person_id=v_person_id
  FOR SHARE;
  IF v_actor.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_actor.dossier_state<>'serving'
     OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'resource readiness attestation actor must be a verified serving sworn NPC';
  END IF;

  SELECT * INTO v_service
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_actor.personnel_id;
  IF NOT FOUND OR v_service.service_state NOT IN ('active','probationary') THEN
    RAISE EXCEPTION 'resource readiness attestation actor must have active service';
  END IF;

  SELECT * INTO STRICT v_readiness
  FROM sw_police.unit_readiness
  WHERE unit_id=p_unit_id;
  IF NOT v_readiness.staffing_eligible
     OR v_readiness.operational_status<>'available'
     OR v_readiness.capability_qualification_readiness<>'verified' THEN
    RAISE EXCEPTION 'unit staffing, supervision, availability and capability qualification readiness must pass before resource attestation';
  END IF;

  v_id:=md5(p_idempotency_key || ':resource-readiness')::uuid;
  INSERT INTO sw_police.unit_resource_readiness(
    resource_readiness_id,unit_id,resource_package_ref,readiness_state,
    effective_from_tick,effective_to_tick,actor_ref,authority_ref,reason,
    source_ref,idempotency_key
  ) VALUES (
    v_id,p_unit_id,p_resource_package_ref,'verified_ready',
    p_effective_from_tick,NULL,p_actor_ref,p_authority_ref,p_reason,
    p_source_ref,p_idempotency_key
  );

  RETURN v_id;
END;
$function$;

ALTER FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  OWNER TO sw_police_owner;

REVOKE ALL ON sw_police.unit_resource_readiness FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON sw_police.unit_resource_readiness FROM sw_game_command;
GRANT SELECT ON sw_police.unit_resource_readiness TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  TO sw_game_command;

COMMIT;

     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 160
     OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$' THEN
    RAISE EXCEPTION 'invalid BP08 unit resource readiness attestation';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.bootstrap_open
     OR p_effective_from_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit resource readiness requires the running simulation at its current tick';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_resource_readiness
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.resource_package_ref<>p_resource_package_ref
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.authority_ref<>p_authority_ref
       OR v_existing.reason<>p_reason
       OR v_existing.effective_from_tick<>p_effective_from_tick
       OR v_existing.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'unit resource readiness idempotency key conflicts with different data';
    END IF;
    RETURN v_existing.resource_readiness_id;
  END IF;

  SELECT * INTO STRICT v_unit
  FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id
  FOR SHARE;
  IF NOT v_unit.dispatchable OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'resource readiness attestation is restricted to active dispatchable units';
  END IF;

  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_effective_from_tick
  ) THEN
    RAISE EXCEPTION 'resource readiness requires the substantive unit command appointment';
  END IF;

  v_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player characters cannot issue NPC unit resource readiness attestations';
  END IF;

  SELECT * INTO STRICT v_actor
  FROM sw_police.personnel
  WHERE person_id=v_person_id
  FOR SHARE;
  IF v_actor.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_actor.dossier_state<>'serving'
     OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'resource readiness attestation actor must be a verified serving sworn NPC';
  END IF;

  SELECT * INTO v_service
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_actor.personnel_id;
  IF NOT FOUND OR v_service.service_state NOT IN ('active','probationary') THEN
    RAISE EXCEPTION 'resource readiness attestation actor must have active service';
  END IF;

  SELECT * INTO STRICT v_readiness
  FROM sw_police.unit_readiness
  WHERE unit_id=p_unit_id;
  IF NOT v_readiness.staffing_eligible
     OR v_readiness.operational_status<>'available'
     OR v_readiness.capability_qualification_readiness<>'verified' THEN
    RAISE EXCEPTION 'unit staffing, supervision, availability and capability qualification readiness must pass before resource attestation';
  END IF;

  v_id:=md5(p_idempotency_key || ':resource-readiness')::uuid;
  INSERT INTO sw_police.unit_resource_readiness(
    resource_readiness_id,unit_id,resource_package_ref,readiness_state,
    effective_from_tick,effective_to_tick,actor_ref,authority_ref,reason,
    source_ref,idempotency_key
  ) VALUES (
    v_id,p_unit_id,p_resource_package_ref,'verified_ready',
    p_effective_from_tick,NULL,p_actor_ref,p_authority_ref,p_reason,
    p_source_ref,p_idempotency_key
  );

  RETURN v_id;
END;
$function$;

ALTER FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  OWNER TO sw_police_owner;

REVOKE ALL ON sw_police.unit_resource_readiness FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON sw_police.unit_resource_readiness FROM sw_game_command;
GRANT SELECT ON sw_police.unit_resource_readiness TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)
  TO sw_game_command;

COMMIT;

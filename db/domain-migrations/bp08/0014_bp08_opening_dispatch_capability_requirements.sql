-- BP08 0014: opening unit availability and controlled training deployments.
-- Capability qualification requirements are created by the BP08 opening allocation
-- materialiser from the approved personnel qualification catalogue.

CREATE OR REPLACE VIEW sw_police.unit_capability_qualification_readiness AS
WITH runtime AS (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
),
active_requirements AS (
  SELECT r.*,runtime.world_tick
  FROM sw_police.unit_capability_qualification_requirement r
  CROSS JOIN runtime
  WHERE r.effective_from_tick<=runtime.world_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=runtime.world_tick)
),
requirement_evidence AS (
  SELECT r.unit_id,r.capability_code,r.qualification_ref,
         r.minimum_qualified_members,
         count(DISTINCT um.personnel_id)::integer AS qualified_member_count
  FROM active_requirements r
  LEFT JOIN sw_police.unit_membership um
    ON um.unit_id=r.unit_id
   AND um.membership_type IN ('primary','attachment','temporary_task_group')
   AND um.effective_from_tick<=r.world_tick
   AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=r.world_tick)
   AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=r.world_tick)
  LEFT JOIN sw_police.personnel_service_current service
    ON service.personnel_id=um.personnel_id
   AND service.service_state IN ('active','probationary')
  LEFT JOIN sw_police.personnel person
    ON person.personnel_id=um.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  LEFT JOIN sw_police.career_episode career
    ON career.personnel_id=um.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  LEFT JOIN LATERAL (
    SELECT q.qualification_record_id
    FROM sw_police.personnel_qualification_reference q
    WHERE q.personnel_id=um.personnel_id
      AND q.qualification_ref=r.qualification_ref
      AND q.verification_status='verified'
      AND q.effective_from_tick<=r.world_tick
      AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=r.world_tick)
    ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
    LIMIT 1
  ) evidence ON true
  WHERE um.personnel_id IS NULL
     OR (service.personnel_id IS NOT NULL AND person.personnel_id IS NOT NULL
         AND career.personnel_id IS NOT NULL AND evidence.qualification_record_id IS NOT NULL)
  GROUP BY r.unit_id,r.capability_code,r.qualification_ref,r.minimum_qualified_members
),
capability_summary AS (
  SELECT unit_id,capability_code,
         count(*)::integer AS requirement_count,
         count(*) FILTER(WHERE qualified_member_count>=minimum_qualified_members)::integer
           AS satisfied_requirement_count,
         sum(greatest(minimum_qualified_members-qualified_member_count,0))::integer
           AS qualified_member_shortfall
  FROM requirement_evidence
  GROUP BY unit_id,capability_code
)
SELECT u.unit_id,capability.capability_code,
       coalesce(s.requirement_count,0)::integer AS requirement_count,
       coalesce(s.satisfied_requirement_count,0)::integer AS satisfied_requirement_count,
       coalesce(s.qualified_member_shortfall,0)::integer AS qualified_member_shortfall,
       CASE
         WHEN s.requirement_count IS NULL THEN 'unknown'
         WHEN s.satisfied_requirement_count=s.requirement_count THEN 'verified'
         ELSE 'gap'
       END AS qualification_readiness,
       CASE
         WHEN s.requirement_count IS NULL THEN 'qualification_policy_not_configured'
         WHEN s.satisfied_requirement_count=s.requirement_count THEN 'all_requirements_satisfied'
         ELSE 'verified_qualified_members_below_policy_minimum'
       END AS readiness_reason,
       runtime.world_tick AS readiness_tick
FROM sw_police.unit_profile u
CROSS JOIN LATERAL unnest(u.capability_codes) AS capability(capability_code)
CROSS JOIN runtime
LEFT JOIN capability_summary s
  ON s.unit_id=u.unit_id AND s.capability_code=capability.capability_code;
ALTER VIEW sw_police.unit_capability_qualification_readiness OWNER TO sw_police_owner;
COMMENT ON VIEW sw_police.unit_capability_qualification_readiness IS
 'BP08 capability qualification readiness from effective unit membership and verified personnel qualification evidence.';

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
COMMENT ON VIEW sw_police.unit_readiness IS
 'BP08 unit readiness using recorded unit membership, staffing, supervision, capability qualification and resource attestations.';

CREATE OR REPLACE FUNCTION sw_police.record_unit_operational_status(
  p_unit_id text,
  p_status text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_effective_tick bigint,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_auth,sw_core
AS $function$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_readiness sw_police.unit_readiness%ROWTYPE;
  v_actor sw_police.personnel%ROWTYPE;
  v_service sw_police.personnel_service_current%ROWTYPE;
  v_event_type smallint;
  v_event_id bigint;
  v_status_event_id bigint;
  v_person_id integer;
  v_existing_event sw_core.simulation_event%ROWTYPE;
BEGIN
  IF length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_status NOT IN ('available','committed','deployed','unavailable','out_of_service','training','administrative')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 500
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 8 AND 160
     OR p_idempotency_key IS NULL
     OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$' THEN
    RAISE EXCEPTION 'invalid BP08 unit operational status event';
  END IF;

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_effective_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit status requires the running simulation or offline tick-zero opening baseline';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT-STATUS:'||p_idempotency_key,0));
  SELECT * INTO v_existing_event
  FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing_event.source_ref IS DISTINCT FROM p_source_ref
       OR v_existing_event.attributes->>'unit_id' IS DISTINCT FROM p_unit_id
       OR v_existing_event.attributes->>'status' IS DISTINCT FROM p_status
       OR v_existing_event.attributes->>'actor_ref' IS DISTINCT FROM p_actor_ref
       OR v_existing_event.attributes->>'authority_ref' IS DISTINCT FROM p_authority_ref
       OR v_existing_event.world_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'unit status idempotency key conflicts with different data';
    END IF;
    SELECT unit_status_event_id INTO v_status_event_id
    FROM sw_police.unit_status_event
    WHERE source_event_id=v_existing_event.event_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'unit status event idempotency record is incomplete';
    END IF;
    RETURN v_status_event_id;
  END IF;

  SELECT * INTO STRICT v_unit
  FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id
  FOR SHARE;
  IF v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'unit status requires an active canonical unit';
  END IF;

  IF p_status='available' THEN
    IF NOT v_unit.dispatchable THEN
      RAISE EXCEPTION 'only dispatchable units may be marked available';
    END IF;
    SELECT * INTO STRICT v_readiness
    FROM sw_police.unit_readiness
    WHERE unit_id=p_unit_id;
    IF v_readiness.readiness_tick<>p_effective_tick
       OR v_readiness.active_members<v_readiness.minimum_crew_size
       OR v_readiness.supervisory_members<1
       OR v_readiness.capability_qualification_readiness<>'verified' THEN
      RAISE EXCEPTION 'unit requires minimum crew, supervision and verified capability qualifications before availability';
    END IF;
  END IF;

  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick
  ) THEN
    RAISE EXCEPTION 'unit status change requires substantive unit command authority';
  END IF;

  v_person_id:=substring(p_actor_ref FROM length('officer-person:')+1)::integer;
  IF sw_auth.is_player_person_bound(v_person_id) THEN
    RAISE EXCEPTION 'player characters cannot issue NPC unit status changes';
  END IF;
  SELECT * INTO STRICT v_actor
  FROM sw_police.personnel
  WHERE person_id=v_person_id
  FOR SHARE;
  IF v_actor.personnel_category NOT IN ('sworn_officer','reserve')
     OR v_actor.dossier_state<>'serving'
     OR v_actor.identity_link_state<>'verified' THEN
    RAISE EXCEPTION 'unit status actor must be a verified serving sworn NPC';
  END IF;
  SELECT * INTO v_service
  FROM sw_police.personnel_service_current
  WHERE personnel_id=v_actor.personnel_id;
  IF NOT FOUND OR v_service.service_state NOT IN ('active','probationary') THEN
    RAISE EXCEPTION 'unit status actor must have active service';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='UNIT_STATUS_CHANGED';
  v_event_id:=nextval('sw_core.simulation_event_event_id_seq');
  INSERT INTO sw_core.simulation_event(
    event_id,event_type_id,occurred_at,world_tick,idempotency_key,
    subject_kind,source_ref,attributes
  ) VALUES (
    v_event_id,v_event_type,clock_timestamp(),v_runtime.world_tick,p_idempotency_key,
    'unit',p_source_ref,
    jsonb_build_object(
      'unit_id',p_unit_id,'status',p_status,'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,'reason',p_reason,
      'effective_tick',p_effective_tick,'source_ref',p_source_ref
    )
  );

  v_status_event_id:=nextval('sw_police.unit_status_event_unit_status_event_id_seq');
  INSERT INTO sw_police.unit_status_event(
    unit_status_event_id,unit_id,status,effective_tick,source_event_id,
    actor_ref,reason,location_ref,source_ref
  ) VALUES (
    v_status_event_id,p_unit_id,p_status,p_effective_tick,v_event_id,
    p_actor_ref,p_reason,NULL,p_source_ref
  );
  RETURN v_status_event_id;
END;
$function$;

ALTER FUNCTION sw_police.record_unit_operational_status(text,text,text,text,text,bigint,text,text)
  OWNER TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.record_unit_operational_status(text,text,text,text,text,bigint,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_operational_status(text,text,text,text,text,bigint,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.record_unit_operational_status(text,text,text,text,text,bigint,text,text) IS
 'Controlled, idempotent BP08 unit status writer. Available status requires an active dispatchable unit with minimum staffed crew, a supervisor and verified capability qualifications.';


CREATE OR REPLACE FUNCTION sw_police.propose_unit_deployment_order(
  p_deployment_id uuid,p_unit_id text,p_deployment_type text,p_task_ref text,
  p_location_ref text,p_objective text,p_priority smallint,p_membership_ids uuid[],
  p_required_capabilities text[],p_actor_ref text,p_authority_ref text,
  p_start_tick bigint,p_planned_end_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(deployment_id uuid,status text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_geo,sw_runtime,sw_core,sw_auth
AS $bp08_deployment$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_unit sw_police.unit_profile%ROWTYPE;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_event_type smallint;
  v_event bigint;
  v_count integer;
  v_fingerprint text;
  v_geo jsonb;
BEGIN
  IF p_deployment_id IS NULL OR length(btrim(coalesce(p_unit_id,''))) NOT BETWEEN 3 AND 80
     OR p_deployment_type NOT IN ('shift','planned_operation','public_event',
       'specialist_assistance','reinforcement','training_exercise')
     OR length(btrim(coalesce(p_objective,''))) NOT BETWEEN 3 AND 1000
     OR (p_task_ref IS NOT NULL AND length(btrim(p_task_ref)) NOT BETWEEN 1 AND 200)
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_membership_ids IS NULL OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_required_capabilities IS NULL
     OR cardinality(p_required_capabilities)<>(SELECT count(DISTINCT x) FROM unnest(p_required_capabilities) x)
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR p_start_tick IS NULL OR p_start_tick<0
     OR (p_planned_end_tick IS NOT NULL AND p_planned_end_tick<=p_start_tick)
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,179}$'
  THEN
    RAISE EXCEPTION 'invalid BP08 non-incident deployment order; beat, incident, case-support and emergency orders require their separate owner integrations';
  END IF;

  v_fingerprint:=md5(concat_ws('|',p_deployment_id::text,p_unit_id,p_deployment_type,
    coalesce(p_task_ref,''),coalesce(p_location_ref,''),p_objective,p_priority,
    p_membership_ids::text,p_required_capabilities::text,p_actor_ref,p_authority_ref,
    p_start_tick,coalesce(p_planned_end_tick::text,''),p_source_ref));

  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:DEPLOYMENT:'||p_idempotency_key,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('BP08:UNIT:'||p_unit_id,0));

  SELECT * INTO STRICT v_runtime
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT ((v_runtime.state=2 AND v_runtime.player_present AND NOT v_runtime.bootstrap_open)
       OR (v_runtime.state=0 AND NOT v_runtime.player_present AND NOT v_runtime.bootstrap_open AND v_runtime.world_tick=0))
     OR p_start_tick<>v_runtime.world_tick THEN
    RAISE EXCEPTION 'unit deployment requires the running simulation or offline tick-zero opening baseline';
  END IF;

  SELECT * INTO v_existing
  FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing.bp08_request_fingerprint IS DISTINCT FROM v_fingerprint
       OR v_existing.deployment_id<>p_deployment_id THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with a different request';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),
      v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_unit FROM sw_police.unit_profile
  WHERE unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_unit.lifecycle_state<>'active' THEN
    RAISE EXCEPTION 'deployment requires an active canonical unit';
  END IF;
  IF NOT sw_police.bp08_command_authority_matches_unit(
    p_unit_id,p_actor_ref,p_authority_ref,p_start_tick
  ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  IF p_deployment_type='beat' THEN
    RAISE EXCEPTION 'beat deployment is unavailable until BP02 geographic responsibility is installed';
  END IF;
  IF p_location_ref IS NOT NULL THEN
    v_geo:=sw_geo.resolve_bp02_location_record(p_location_ref);
    IF v_geo IS NULL THEN
      RAISE EXCEPTION 'deployment location is not a canonical BP02 location';
    END IF;
  END IF;

  IF cardinality(p_required_capabilities)>0
     AND NOT (p_required_capabilities <@ v_unit.capability_codes) THEN
    RAISE EXCEPTION 'requested capability is outside the unit mandate';
  END IF;

  IF v_unit.dispatchable AND p_deployment_type<>'training_exercise' AND NOT EXISTS (
    SELECT 1 FROM sw_police.unit_readiness readiness
    WHERE readiness.unit_id=p_unit_id
      AND readiness.readiness_tick=p_start_tick
      AND readiness.dispatch_eligible=true
      AND readiness.resources_ready=true
  ) THEN
    RAISE EXCEPTION 'dispatchable unit is not fully ready for personnel, supervision, resources and qualifications';
  END IF;

  SELECT count(DISTINCT m.personnel_id)::integer INTO v_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel crew ON crew.personnel_id=m.personnel_id
    AND NOT sw_auth.is_player_person_bound(crew.person_id)
  JOIN sw_police.career_episode ce
    ON ce.personnel_id=m.personnel_id AND ce.player_id IS NULL
   AND ce.career_status='active'
  JOIN LATERAL sw_police.personnel_service_at_tick(m.personnel_id,p_start_tick) service
    ON service.service_state='active'
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id AND m.membership_type='primary'
    AND m.effective_from_tick<=p_start_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_start_tick)=p_unit_id;

  IF v_count<>cardinality(p_membership_ids) OR v_count<v_unit.minimum_crew_size THEN
    RAISE EXCEPTION 'deployment crew must be active NPC primary members and meet the unit minimum crew size';
  END IF;

  IF cardinality(p_required_capabilities)>0 AND EXISTS (
    SELECT 1
    FROM unnest(p_required_capabilities) cap(code)
    WHERE NOT EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
    )
    OR EXISTS (
      SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
      WHERE req.unit_id=p_unit_id AND req.capability_code=cap.code
        AND req.effective_from_tick<=p_start_tick
        AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_start_tick)
        AND (
          SELECT count(DISTINCT m.personnel_id)
          FROM sw_police.unit_membership m
          JOIN sw_police.personnel_qualification_reference q
            ON q.personnel_id=m.personnel_id
           AND q.qualification_ref=req.qualification_ref
           AND q.verification_status='verified'
           AND q.effective_from_tick<=p_start_tick
           AND (q.valid_to_tick IS NULL OR q.valid_to_tick>=p_start_tick)
          WHERE m.membership_id=ANY(p_membership_ids)
            AND m.unit_id=p_unit_id
            AND m.effective_from_tick<=p_start_tick
            AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_start_tick)
            AND (m.actual_end_tick IS NULL OR m.actual_end_tick>p_start_tick)
        )<req.minimum_qualified_members
    )
  ) THEN
    RAISE EXCEPTION 'required capability qualification policy or verified crew evidence is missing';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id
      AND d.status IN ('proposed','awaiting_approval','authorised','issued',
        'acknowledged','mobilising','active','paused')
  ) THEN
    RAISE EXCEPTION 'unit already has an active deployment order';
  END IF;

  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_PROPOSED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'police_unit',p_source_ref,
    jsonb_build_object(
      'operation','bp08_unit_deployment_proposed','deployment_id',p_deployment_id,
      'unit_id',p_unit_id,'deployment_type',p_deployment_type,'task_ref',p_task_ref,
      'location_ref',p_location_ref,'objective',p_objective,'priority',p_priority,
      'membership_ids',to_jsonb(p_membership_ids),'required_capabilities',to_jsonb(p_required_capabilities),
      'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,
      'start_tick',p_start_tick,'planned_end_tick',p_planned_end_tick
    ),p_idempotency_key
  ) RETURNING event_id INTO v_event;

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,planned_end_tick,
    status,priority,source_event_id,idempotency_key,source_ref,bp08_request_fingerprint
  ) VALUES (
    p_deployment_id,p_unit_id,p_deployment_type,p_task_ref,p_location_ref,
    'SALTWATER_CITY_STATE',p_objective,
    (SELECT personnel_id FROM sw_police.personnel
     WHERE person_id=substring(p_actor_ref FROM length('officer-person:')+1)::integer),
    p_authority_ref,p_start_tick,p_planned_end_tick,'proposed',p_priority,
    v_event,p_idempotency_key,p_source_ref,v_fingerprint
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,effective_tick,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,v_event,'proposed',NULL,'proposed',p_start_tick,
    p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT p_deployment_id,m.membership_id,p_start_tick,'task_crew',p_source_ref
  FROM sw_police.unit_membership m WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT p_deployment_id,'proposed'::text,v_count,v_event;
END
$bp08_deployment$;

ALTER FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) OWNER TO sw_police_owner;
REVOKE ALL ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.propose_unit_deployment_order(
  uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text
) IS 'Controlled BP08 non-incident deployment proposal. Operational shift deployments require dispatch readiness; training exercises may proceed for active units without dispatch readiness. Requires substantive BP05 command authority and active NPC primary unit memberships.';

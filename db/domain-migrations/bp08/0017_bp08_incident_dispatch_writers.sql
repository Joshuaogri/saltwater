-- BP08 incident-dispatch writer recovery for BP11.
-- BP08 owns deployment and resource reservation records; BP12 remains incident master.
BEGIN;
SET LOCAL ROLE sw_police_owner;

ALTER TABLE sw_police.unit_deployment
  ADD COLUMN task_capability_code text;
ALTER TABLE sw_police.unit_deployment
  ADD CONSTRAINT unit_deployment_task_capability_code_check
  CHECK(task_capability_code IS NULL OR task_capability_code ~ '^[a-z][a-z0-9_]{1,63}$');

CREATE OR REPLACE VIEW sw_police.unit_readiness AS
WITH runtime AS (
  SELECT world_tick FROM sw_runtime.state WHERE singleton=1
),
membership_summary AS (
  SELECT um.unit_id,
         count(DISTINCT um.personnel_id)::integer AS active_members,
         count(DISTINCT um.personnel_id) FILTER(WHERE rd.rank_order>=2)::integer
           AS supervisory_members
  FROM sw_police.unit_membership um
  JOIN runtime ON true
  JOIN sw_police.personnel_service_current service
    ON service.personnel_id=um.personnel_id
   AND service.service_state IN ('active','probationary')
  JOIN sw_police.personnel person
    ON person.personnel_id=um.personnel_id
   AND NOT sw_auth.is_player_person_bound(person.person_id)
  JOIN sw_police.career_episode career
    ON career.personnel_id=um.personnel_id
   AND career.player_id IS NULL
   AND career.career_status='active'
  LEFT JOIN LATERAL (
    SELECT cra.rank_code
    FROM sw_police.career_rank_assignment cra
    WHERE cra.personnel_id=um.personnel_id
      AND cra.effective_from_tick<=runtime.world_tick
      AND (cra.effective_to_tick IS NULL OR cra.effective_to_tick>=runtime.world_tick)
    ORDER BY cra.effective_from_tick DESC,cra.career_rank_assignment_id DESC
    LIMIT 1
  ) current_rank ON true
  LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=current_rank.rank_code
  WHERE um.membership_type IN ('primary','attachment','temporary_task_group')
    AND um.effective_from_tick<=runtime.world_tick
    AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=runtime.world_tick)
    AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=runtime.world_tick)
    AND sw_police.authorised_post_component_owner_at(um.post_id,runtime.world_tick)=um.unit_id
  GROUP BY um.unit_id
),
capability_summary AS (
  SELECT unit_id,
         count(*)::integer AS declared_capability_count,
         count(*) FILTER(WHERE qualification_readiness='verified')::integer AS verified_capability_count,
         CASE
           WHEN count(*)=0 THEN 'unknown'
           WHEN bool_and(qualification_readiness='verified') THEN 'verified'
           WHEN bool_or(qualification_readiness='gap') THEN 'gap'
           ELSE 'unknown'
         END AS capability_qualification_readiness
  FROM sw_police.unit_capability_qualification_readiness
  GROUP BY unit_id
)
SELECT u.unit_id,c.official_name,u.unit_type_code,u.functional_domain,u.dispatchable,
       u.minimum_crew_size,u.target_crew_size,u.maximum_crew_size,
       coalesce(m.active_members,0)::integer AS active_members,
       s.operational_status,
       (u.lifecycle_state='active' AND u.dispatchable
        AND s.operational_status='available'
        AND coalesce(m.active_members,0)>=u.minimum_crew_size
        AND coalesce(m.supervisory_members,0)>=1) AS staffing_eligible,
       (u.lifecycle_state='active' AND u.dispatchable
        AND s.operational_status='available'
        AND coalesce(m.active_members,0)>=u.minimum_crew_size
        AND coalesce(m.supervisory_members,0)>=1
        AND coalesce(resource.resources_ready,false)
        AND coalesce(cap.capability_qualification_readiness,'unknown')='verified') AS dispatch_eligible,
       CASE
         WHEN u.lifecycle_state<>'active' THEN 'unit_not_active'
         WHEN NOT u.dispatchable THEN 'not_a_dispatch_unit'
         WHEN s.operational_status<>'available' THEN 'unit_not_verified_available'
         WHEN coalesce(m.active_members,0)<u.minimum_crew_size THEN 'below_minimum_crew'
         WHEN coalesce(m.supervisory_members,0)<1 THEN 'supervisor_not_present'
         WHEN coalesce(cap.capability_qualification_readiness,'unknown')='gap' THEN 'capability_qualification_gap'
         WHEN coalesce(cap.capability_qualification_readiness,'unknown')='unknown' THEN 'capability_qualification_policy_not_configured'
         WHEN NOT coalesce(resource.resources_ready,false) THEN 'resource_readiness_gap'
         ELSE 'ready'
       END AS readiness_reason,
       coalesce(resource.resources_ready,false) AS resources_ready,
       coalesce(m.supervisory_members,0)::integer AS supervisory_members,
       (NOT u.dispatchable OR coalesce(m.supervisory_members,0)>=1) AS supervision_eligible,
       runtime.world_tick AS readiness_tick,
       coalesce(cap.capability_qualification_readiness,'unknown') AS capability_qualification_readiness,
       coalesce(cap.declared_capability_count,0)::integer AS declared_capability_count,
       coalesce(cap.verified_capability_count,0)::integer AS verified_capability_count
FROM sw_police.unit_profile u
JOIN sw_police.current_organisation_component c ON c.component_id=u.unit_id
JOIN sw_police.unit_current_status s USING(unit_id)
CROSS JOIN runtime
LEFT JOIN membership_summary m USING(unit_id)
LEFT JOIN capability_summary cap USING(unit_id)
LEFT JOIN sw_police.unit_resource_readiness_projection resource USING(unit_id);

COMMENT ON VIEW sw_police.unit_readiness
 IS 'BP08 unit readiness read model; BP09 unit_resource_readiness_projection is the authoritative resource readiness source.';


-- BP11: reserve a unit's serviceable vehicle to one authorised deployment at a time.
-- Disposable CI only until separately approved for production.
CREATE TABLE sw_police.unit_deployment_resource (
  deployment_resource_id uuid PRIMARY KEY,
  deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  assigned_tick bigint NOT NULL CHECK(assigned_tick>=0),
  released_tick bigint,
  role_code text NOT NULL CHECK(role_code IN ('primary_vehicle','support_vehicle')),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  source_ref text NOT NULL,
  CHECK(released_tick IS NULL OR released_tick>=assigned_tick)
);

CREATE UNIQUE INDEX unit_deployment_resource_one_active_asset
  ON sw_police.unit_deployment_resource(asset_id)
  WHERE released_tick IS NULL;

CREATE INDEX unit_deployment_resource_deployment_idx
  ON sw_police.unit_deployment_resource(deployment_id,assigned_tick);

CREATE TABLE sw_police.unit_deployment_resource_event (
  resource_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  deployment_resource_id uuid NOT NULL
    REFERENCES sw_police.unit_deployment_resource(deployment_resource_id),
  event_kind text NOT NULL CHECK(event_kind IN ('assigned','released')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  UNIQUE(deployment_resource_id,event_kind)
);

CREATE FUNCTION sw_police.reject_deployment_resource_event_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core AS $bp11$
BEGIN
  RAISE EXCEPTION 'unit_deployment_resource_event is append-only';
END
$bp11$;

CREATE TRIGGER unit_deployment_resource_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.unit_deployment_resource_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_deployment_resource_event_mutation();

CREATE FUNCTION sw_police.assign_unit_deployment_vehicle(
  p_deployment_id uuid,
  p_asset_id text,
  p_role_code text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_resource_id uuid,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth AS $bp11$
DECLARE
  v_deployment sw_police.unit_deployment%ROWTYPE;
  v_asset sw_police.resource_asset%ROWTYPE;
  v_prior sw_police.unit_deployment_resource%ROWTYPE;
  v_allocation sw_police.resource_allocation%ROWTYPE;
  v_event_id bigint;
  v_assignment_id uuid;
  v_tick bigint;
BEGIN
  IF p_deployment_id IS NULL OR p_asset_id IS NULL OR length(trim(p_asset_id))=0
     OR p_role_code NOT IN ('primary_vehicle','support_vehicle')
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid deployment vehicle assignment';
  END IF;

  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_tick IS NULL OR p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'vehicle assignment tick is behind the world clock';
  END IF;

  SELECT * INTO v_prior FROM sw_police.unit_deployment_resource
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.deployment_id<>p_deployment_id OR v_prior.asset_id<>p_asset_id
       OR v_prior.role_code<>p_role_code OR v_prior.actor_ref<>p_actor_ref
       OR v_prior.authority_ref<>p_authority_ref OR v_prior.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'deployment vehicle idempotency key conflicts with prior assignment';
    END IF;
    SELECT e.source_event_id INTO v_event_id
    FROM sw_police.unit_deployment_resource_event e
    WHERE e.deployment_resource_id=v_prior.deployment_resource_id
      AND e.event_kind='assigned';
    RETURN QUERY SELECT v_prior.deployment_resource_id,v_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'authorised' THEN
    RAISE EXCEPTION 'vehicle can only be assigned to an authorised deployment';
  END IF;
  IF p_actor_ref LIKE 'officer-person:%' THEN
    IF NOT sw_police.bp08_command_authority_matches_unit(v_deployment.unit_id,p_actor_ref,p_authority_ref,p_effective_tick) THEN
      RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
    END IF;
  ELSIF p_authority_ref IS DISTINCT FROM 'npc-director-authority:'||substring(p_actor_ref from length('npc-director:')+1) THEN
    RAISE EXCEPTION 'trusted NPC Director actor and authority references do not match';
  END IF;

  SELECT * INTO v_asset FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id FOR UPDATE;
  IF NOT FOUND OR v_asset.serviceability_state<>'serviceable'
     OR v_asset.lifecycle_state<>'allocated' THEN
    RAISE EXCEPTION 'deployment vehicle is not allocated and serviceable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.resource_model rm
    WHERE rm.resource_model_id=v_asset.resource_model_id
      AND rm.category_code='vehicle'
  ) THEN
    RAISE EXCEPTION 'deployment resource is not a vehicle';
  END IF;

  SELECT * INTO v_allocation FROM sw_police.resource_allocation ra
  WHERE ra.asset_id=p_asset_id AND ra.unit_id=v_deployment.unit_id
    AND ra.status='active' AND ra.effective_to_tick IS NULL
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'deployment vehicle is not actively allocated to the deploying unit';
  END IF;

  v_assignment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_RESOURCE_ASSIGNED','police','bp11:deployment:vehicle',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment_resource(
    deployment_resource_id,deployment_id,asset_id,assigned_tick,role_code,
    actor_ref,authority_ref,idempotency_key,source_ref
  ) VALUES (
    v_assignment_id,p_deployment_id,p_asset_id,p_effective_tick,p_role_code,
    p_actor_ref,p_authority_ref,p_idempotency_key,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_resource_event(
    deployment_resource_id,event_kind,effective_tick,source_event_id,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_assignment_id,'assigned',p_effective_tick,v_event_id,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref
  );

  RETURN QUERY SELECT v_assignment_id,v_event_id;
END
$bp11$;

-- A terminal deployment event releases every reserved vehicle atomically.
-- The vehicle remains in its unit pool; only the deployment reservation ends.
CREATE FUNCTION sw_police.release_deployment_vehicles_on_terminal_event()
RETURNS trigger LANGUAGE plpgsql AS $bp11$
BEGIN
  IF NEW.resulting_status IN ('completed','cancelled','stood_down','rejected','reassigned','expired') THEN
    WITH released AS (
      UPDATE sw_police.unit_deployment_resource r
      SET released_tick=NEW.effective_tick
      WHERE r.deployment_id=NEW.deployment_id AND r.released_tick IS NULL
      RETURNING r.deployment_resource_id,r.actor_ref,r.authority_ref,r.source_ref
    )
    INSERT INTO sw_police.unit_deployment_resource_event(
      deployment_resource_id,event_kind,effective_tick,source_event_id,
      actor_ref,authority_ref,reason,source_ref
    )
    SELECT r.deployment_resource_id,'released',NEW.effective_tick,
      NEW.source_event_id,NEW.actor_ref,coalesce(NEW.authority_ref,r.authority_ref),
      NEW.reason,r.source_ref
    FROM released r;
  END IF;
  RETURN NEW;
END
$bp11$;

CREATE TRIGGER unit_deployment_vehicle_release
AFTER INSERT ON sw_police.unit_deployment_event
FOR EACH ROW EXECUTE FUNCTION sw_police.release_deployment_vehicles_on_terminal_event();

-- BP11 explicit task capability and selected-crew qualification enforcement.
-- Additive; qualification policies and NPC outcomes remain BP05/BP32 governed.
CREATE OR REPLACE FUNCTION sw_police.create_authorised_unit_deployment(
  p_unit_id text,
  p_capability_code text,
  p_incident_id integer,
  p_membership_ids uuid[],
  p_objective text,
  p_priority integer,
  p_actor_ref text,
  p_authority_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,unit_id text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth AS $bp11$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident record;
  v_readiness sw_police.unit_readiness%ROWTYPE;
  v_profile sw_police.unit_profile%ROWTYPE;
  v_deployment_id uuid;
  v_event_id bigint;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_member_count integer;
BEGIN
  IF p_unit_id IS NULL OR length(trim(p_unit_id))=0
     OR p_capability_code IS NULL OR p_capability_code !~ '^[a-z][a-z0-9_]{1,63}$'
     OR p_incident_id IS NULL OR p_incident_id<1
     OR p_membership_ids IS NULL
     OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_objective IS NULL OR length(trim(p_objective))=0 OR length(p_objective)>1000
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid authorised deployment definition';
  END IF;

  -- BP12 owns incident records. Do not fabricate or shadow them.
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_incident' AND c.relname='incident'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_incident' AND c.relname='incident_location'
     )
     OR (SELECT count(*) FROM information_schema.columns
         WHERE table_schema='sw_incident' AND table_name='incident'
           AND column_name IN ('incident_id','incident_ref','status'))<>3
     OR (SELECT count(*) FROM information_schema.columns
         WHERE table_schema='sw_incident' AND table_name='incident_location'
           AND column_name IN ('incident_id','location_ref','effective_tick','incident_location_id'))<>4 THEN
    RETURN QUERY SELECT NULL::uuid,'rejected'::text,p_unit_id,0,NULL::bigint;
    RETURN;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'deployment creation requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'deployment effective tick is behind world clock';
  END IF;

  SELECT * INTO v_existing FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.task_capability_code IS DISTINCT FROM p_capability_code
       OR v_existing.task_ref<>(
        SELECT incident_ref FROM sw_incident.incident WHERE incident_id=p_incident_id)
       OR v_existing.objective<>p_objective OR v_existing.priority<>p_priority
       OR v_existing.issuing_personnel_id IS DISTINCT FROM
          (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
            (SELECT personnel_id FROM sw_police.personnel_service_current
             WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
           ELSE NULL END)
       OR NOT EXISTS (
          SELECT 1 FROM sw_police.unit_deployment_event e
          WHERE e.deployment_id=v_existing.deployment_id
            AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref
       ) THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,v_existing.unit_id,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT incident_id,incident_ref,status INTO v_incident
  FROM sw_incident.incident WHERE incident_id=p_incident_id;
  IF NOT FOUND OR v_incident.status NOT IN ('ASSESSED','ALLOCATED') THEN
    RAISE EXCEPTION 'incident must be assessed or allocated before deployment';
  END IF;

  SELECT up.* INTO v_profile FROM sw_police.unit_profile AS up
  WHERE up.unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_profile.lifecycle_state<>'active' OR NOT v_profile.dispatchable THEN
    RAISE EXCEPTION 'unit is not an active dispatch unit';
  END IF;
  IF NOT (p_capability_code=ANY(v_profile.capability_codes)) THEN
    RAISE EXCEPTION 'requested task capability is not declared by the selected unit';
  END IF;

  SELECT ur.* INTO v_readiness FROM sw_police.unit_readiness AS ur
  WHERE ur.unit_id=p_unit_id;
  IF NOT FOUND OR v_readiness.dispatch_eligible IS DISTINCT FROM true
     OR v_readiness.operational_status<>'available'
     OR v_readiness.resources_ready IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'unit is not dispatch eligible: %',coalesce(v_readiness.readiness_reason,'readiness_unknown');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement r
    WHERE r.unit_id=p_unit_id AND r.capability_code=p_capability_code
      AND r.effective_from_tick<=p_effective_tick
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_effective_tick)
  ) THEN
    RAISE EXCEPTION 'task capability qualification policy is unknown at deployment tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused')
  ) THEN RAISE EXCEPTION 'unit already has an active deployment'; END IF;

  -- Crew must hold a live membership in this unit at the deployment's
  -- effective tick. A future, expired, planned-ended, or re-owned post
  -- membership must never pass merely because actual_end_tick is still NULL.
  SELECT count(*)::integer INTO v_member_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id
    AND m.effective_from_tick<=p_effective_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_effective_tick)=p_unit_id
    AND p.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1
      FROM sw_police.unit_deployment_member dm
      JOIN sw_police.unit_deployment prior
        ON prior.deployment_id=dm.deployment_id
      WHERE dm.membership_id=m.membership_id
        AND dm.released_tick IS NULL
        AND prior.status IN
          ('authorised','issued','acknowledged','mobilising','active','paused')
    );
  IF v_member_count<>cardinality(p_membership_ids)
     OR v_member_count<v_profile.minimum_crew_size THEN
    RAISE EXCEPTION 'crew membership is invalid or below minimum staffing';
  END IF;

  -- Every selected officer must hold every active qualification requirement
  -- for the explicitly requested task capability at the deployment tick.
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
    WHERE req.unit_id=p_unit_id AND req.capability_code=p_capability_code
      AND req.effective_from_tick<=p_effective_tick
      AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_effective_tick)
      AND EXISTS (
        SELECT 1 FROM sw_police.unit_membership selected
        WHERE selected.membership_id=ANY(p_membership_ids)
          AND NOT EXISTS (
            SELECT 1 FROM (
              SELECT q.verification_status,q.valid_to_tick
              FROM sw_police.personnel_qualification_reference q
              WHERE q.personnel_id=selected.personnel_id
                AND q.qualification_ref=req.qualification_ref
                AND q.effective_from_tick<=p_effective_tick
              ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
              LIMIT 1
            ) latest
            WHERE latest.verification_status='verified'
              AND (latest.valid_to_tick IS NULL OR latest.valid_to_tick>=p_effective_tick)
          )
      )
  ) THEN
    RAISE EXCEPTION 'selected crew lacks current verified task capability qualification';
  END IF;

  IF p_actor_ref LIKE 'officer-person:%'
     AND NOT sw_police.bp08_command_authority_matches_unit(
       p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick
     ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  v_deployment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    p_effective_tick,p_priority,p_idempotency_key,p_actor_ref,'bp08',
    p_source_ref,NULL,v_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,status,priority,
    source_event_id,idempotency_key,source_ref,task_capability_code
  ) VALUES (
    v_deployment_id,p_unit_id,'incident',v_incident.incident_ref,
    (SELECT location_ref FROM sw_incident.incident_location
     WHERE incident_id=p_incident_id AND location_role='primary'
     ORDER BY effective_tick DESC,incident_location_id DESC LIMIT 1),
    'SALTWATER_CITY_STATE',p_objective,
    (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
       (SELECT personnel_id FROM sw_police.personnel_service_current
        WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
     ELSE NULL END),
    p_authority_ref,p_effective_tick,'authorised',p_priority,v_event_id,
    p_idempotency_key,p_source_ref,p_capability_code
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_deployment_id,v_event_id,'authorised',NULL,'authorised',
    p_effective_tick,p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT v_deployment_id,m.membership_id,p_effective_tick,'incident_response',p_source_ref
  FROM sw_police.unit_membership m
  WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT v_deployment_id,'authorised'::text,p_unit_id,v_member_count,v_event_id;
END
$bp11$;

-- BP11: keep BP08 unit availability and deployment crew reservations
-- synchronised with the authoritative deployment lifecycle.
-- Disposable CI only until separately approved for production.
CREATE OR REPLACE FUNCTION sw_police.transition_unit_deployment(
  p_deployment_id uuid,
  p_expected_status text,
  p_resulting_status text,
  p_event_kind text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid, status text, event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth AS $bp11$
DECLARE
  deployment_row sw_police.unit_deployment%ROWTYPE;
  prior_event_id bigint;
  new_event_id bigint;
  event_code text;
  current_tick bigint;
  linked_incident_id integer;
  prior_unit_status text;
  prior_unit_location text;
  resulting_unit_status text;
BEGIN
  IF p_deployment_id IS NULL
     OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_event_kind NOT IN ('issued','acknowledged','mobilising','started',
          'reassigned','stood_down','completed','cancelled','rejected')
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(p_source_ref) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid dispatch transition request';
  END IF;

  SELECT * INTO deployment_row
  FROM sw_police.unit_deployment
  WHERE unit_deployment.deployment_id=p_deployment_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment not found'; END IF;

  IF deployment_row.deployment_type='incident' AND (
    NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='sw_incident' AND c.relname='incident'
    )
    OR (SELECT count(*) FROM information_schema.columns
        WHERE table_schema='sw_incident' AND table_name='incident'
          AND column_name IN ('incident_id','incident_ref','status'))<>3
    OR to_regprocedure(
      'sw_incident.record_operational_timeline_event(integer,text,text,text,text,text,text,text,text,text,text)'
    ) IS NULL
  ) THEN
    RAISE EXCEPTION 'BP12 incident owner is not installed; dispatch transition is unavailable';
  END IF;

  SELECT e.source_event_id INTO prior_event_id
  FROM sw_police.unit_deployment_event e
  JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
  WHERE w.idempotency_key=p_idempotency_key
    AND e.deployment_id=p_deployment_id
    AND e.resulting_status=p_resulting_status
    AND e.event_kind=p_event_kind
    AND e.reason=p_reason
    AND e.source_ref=p_source_ref
    AND e.actor_ref=p_actor_ref;
  IF prior_event_id IS NOT NULL THEN
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,prior_event_id;
    RETURN;
  END IF;

  IF deployment_row.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',
      p_expected_status,deployment_row.status;
  END IF;
  IF NOT (
    (p_expected_status='authorised' AND p_resulting_status='issued' AND p_event_kind='issued')
    OR (p_expected_status='issued' AND p_resulting_status='acknowledged' AND p_event_kind='acknowledged')
    OR (p_expected_status='issued' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status='acknowledged' AND p_resulting_status='mobilising' AND p_event_kind='mobilising')
    OR (p_expected_status='acknowledged' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='cancelled' AND p_event_kind='cancelled')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='reassigned' AND p_event_kind='reassigned')
    OR (p_expected_status='mobilising' AND p_resulting_status='active' AND p_event_kind='started')
    OR (p_expected_status='active' AND p_resulting_status='completed' AND p_event_kind='completed')
    OR (p_expected_status='active' AND p_resulting_status='stood_down' AND p_event_kind='stood_down')
  ) THEN RAISE EXCEPTION 'invalid dispatch status transition'; END IF;

  SELECT world_tick INTO current_tick
  FROM sw_runtime.state WHERE singleton=1;
  IF current_tick IS NULL OR p_effective_tick<current_tick
     OR p_effective_tick<deployment_row.start_tick THEN
    RAISE EXCEPTION 'dispatch effective tick is behind the world clock or deployment start';
  END IF;

  event_code := CASE p_event_kind
    WHEN 'issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN 'acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN 'rejected' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'mobilising' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'started' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN 'reassigned' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'stood_down' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN 'cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
  END;

  -- Unit-level lock serialises concurrent deployment transitions for one unit.
  PERFORM 1
  FROM sw_police.unit_profile
  WHERE unit_id=deployment_row.unit_id
  FOR UPDATE;

  new_event_id := sw_runtime.submit_event_work(
    event_code, 'police', 'bp08:deployment:transition', 1, 1,
    p_effective_tick, 0, p_idempotency_key, p_actor_ref, 'bp08',
    p_source_ref, NULL, p_deployment_id, 'police_operational', 5
  );

  UPDATE sw_police.unit_deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','rejected','reassigned')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE unit_deployment.deployment_id=p_deployment_id;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,new_event_id,p_event_kind,p_expected_status,p_resulting_status,
    p_effective_tick,p_actor_ref,deployment_row.authority_ref,p_reason,p_source_ref
  );

  SELECT operational_status INTO prior_unit_status
  FROM sw_police.unit_current_status
  WHERE unit_id=deployment_row.unit_id;

  -- Preserve the last recorded physical position. A deployment's location_ref
  -- is the task destination, not proof that the unit arrived there. Never
  -- overwrite a known or unknown unit position during cancel/reassign/stand-down.
  SELECT location_ref INTO prior_unit_location
  FROM sw_police.unit_status_event
  WHERE unit_id=deployment_row.unit_id
  ORDER BY effective_tick DESC,unit_status_event_id DESC
  LIMIT 1;

  -- Recompute commitment from the canonical deployment rows after this
  -- deployment has transitioned. Mobilising/active/paused takes precedence
  -- over authorised/issued/acknowledged. Proposed and awaiting-approval
  -- work does not commit the unit.
  SELECT CASE
    WHEN bool_or(d.status IN ('mobilising','active','paused')) THEN 'deployed'
    WHEN count(*)>0 THEN 'committed'
    ELSE NULL
  END
  INTO resulting_unit_status
  FROM sw_police.unit_deployment d
  WHERE d.unit_id=deployment_row.unit_id
    AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused');

  IF resulting_unit_status IS NULL
     AND prior_unit_status IN ('committed','deployed') THEN
    resulting_unit_status := 'available';
  END IF;

  -- Preserve independently imposed unavailable/out-of-service/training/
  -- administrative states. Only deployment-controlled states are replaced.
  IF resulting_unit_status IS NOT NULL
     AND prior_unit_status IN ('available','committed','deployed')
     AND prior_unit_status IS DISTINCT FROM resulting_unit_status THEN
    INSERT INTO sw_police.unit_status_event(
      unit_id,status,effective_tick,source_event_id,actor_ref,reason,
      location_ref,source_ref
    ) VALUES (
      deployment_row.unit_id,resulting_unit_status,p_effective_tick,new_event_id,
      p_actor_ref,p_reason,prior_unit_location,p_source_ref
    );
  END IF;

  IF p_resulting_status IN ('completed','cancelled','stood_down','rejected','reassigned') THEN
    UPDATE sw_police.unit_deployment_member AS dm
    SET released_tick=p_effective_tick
    WHERE dm.deployment_id=p_deployment_id AND dm.released_tick IS NULL;
  END IF;

  IF p_event_kind='acknowledged' AND deployment_row.deployment_type='incident' THEN
    SELECT i.incident_id INTO linked_incident_id
    FROM sw_incident.incident i
    WHERE i.incident_ref=deployment_row.task_ref;
    IF linked_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    PERFORM sw_incident.record_operational_timeline_event(
      linked_incident_id,'DISPATCH_ACKNOWLEDGED',p_actor_ref,
      deployment_row.authority_ref,p_source_ref,
      'deployment:'||p_deployment_id::text,deployment_row.unit_id,
      p_deployment_id::text,NULL,p_reason,
      'bp12:dispatch-ack:'||md5(p_idempotency_key)
    );
  END IF;

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,new_event_id;
END
$bp11$;


CREATE FUNCTION sw_police.bp11_dispatch_crew_candidates_at_tick(
  p_unit_id text,p_tick bigint,p_limit integer
) RETURNS TABLE(membership_id uuid,rank_order smallint,rank_group text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_auth
AS $bp11_crew$
BEGIN
 IF p_unit_id IS NULL OR length(trim(p_unit_id))=0 OR p_tick IS NULL OR p_tick<0
    OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 10 THEN
  RAISE EXCEPTION 'invalid BP11 dispatch crew candidate request';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_runtime.state WHERE singleton=1 AND world_tick=p_tick) THEN RETURN; END IF;
 RETURN QUERY
 SELECT m.membership_id,rd.rank_order,rd.rank_group
 FROM sw_police.unit_membership m
 JOIN sw_police.personnel_service_current service USING(personnel_id)
 JOIN sw_police.career_episode career
   ON career.personnel_id=m.personnel_id AND career.career_status='active' AND career.player_id IS NULL
 LEFT JOIN LATERAL (
   SELECT cra.rank_code FROM sw_police.career_rank_assignment cra
   WHERE cra.personnel_id=m.personnel_id AND cra.career_id=career.career_id
     AND cra.effective_from_tick<=p_tick
     AND (cra.effective_to_tick IS NULL OR cra.effective_to_tick>=p_tick)
   ORDER BY cra.effective_from_tick DESC,cra.career_rank_assignment_id DESC LIMIT 1
 ) current_rank ON true
 LEFT JOIN sw_police.rank_definition rd ON rd.rank_code=current_rank.rank_code
 WHERE m.unit_id=p_unit_id
   AND m.membership_type IN ('primary','attachment','temporary_task_group')
   AND m.effective_from_tick<=p_tick
   AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_tick)
   AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_tick)
   AND sw_police.authorised_post_component_owner_at(m.post_id,p_tick)=m.unit_id
   AND service.service_state IN ('active','probationary')
   AND NOT sw_auth.is_player_person_bound(service.person_id)
   AND NOT EXISTS (
     SELECT 1 FROM sw_police.unit_deployment_member dm
     JOIN sw_police.unit_deployment d ON d.deployment_id=dm.deployment_id
     WHERE dm.membership_id=m.membership_id AND dm.released_tick IS NULL
       AND d.status IN ('authorised','issued','acknowledged','mobilising','active','paused')
   )
 ORDER BY CASE WHEN rd.rank_order>=2 AND rd.rank_group IN ('supervisory','management','executive') THEN 0 ELSE 1 END,
          rd.rank_order DESC NULLS LAST,m.membership_id
 LIMIT p_limit;
END
$bp11_crew$;
REVOKE ALL ON FUNCTION sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)
 FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)
 TO sw_game_command;
GRANT SELECT ON sw_police.unit_profile,sw_police.unit_membership,
 sw_police.unit_deployment,sw_police.unit_deployment_event,
 sw_police.unit_deployment_member,sw_police.unit_status_event,
 sw_police.patrol_coverage_plan,sw_police.resource_allocation,
 sw_police.resource_model,sw_police.unit_deployment_resource,
 sw_police.unit_deployment_resource_event TO sw_game_command;

REVOKE ALL ON TABLE sw_police.unit_deployment_resource,
 sw_police.unit_deployment_resource_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.unit_deployment_resource,
 sw_police.unit_deployment_resource_event TO sw_game_readonly,sw_game_command;

REVOKE ALL ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.transition_unit_deployment(
 uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.transition_unit_deployment(
 uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.assign_unit_deployment_vehicle(
 uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.assign_unit_deployment_vehicle(
 uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON FUNCTION sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)
 IS 'Returns eligible NPC crew membership IDs and rank bands to BP11 without exposing personnel or career tables.';
COMMENT ON TABLE sw_police.unit_deployment_resource
 IS 'BP08-owned vehicle/resource reservations attached to a deployment; BP09 remains the authority for asset readiness.';
COMMENT ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) IS 'Creates an incident deployment only when BP12 incident master and location interfaces exist; otherwise returns a rejected result without creating a deployment.';
COMMIT;

     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid deployment vehicle assignment';
  END IF;

  SELECT world_tick INTO v_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_tick IS NULL OR p_effective_tick<v_tick THEN
    RAISE EXCEPTION 'vehicle assignment tick is behind the world clock';
  END IF;

  SELECT * INTO v_prior FROM sw_police.unit_deployment_resource
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_prior.deployment_id<>p_deployment_id OR v_prior.asset_id<>p_asset_id
       OR v_prior.role_code<>p_role_code OR v_prior.actor_ref<>p_actor_ref
       OR v_prior.authority_ref<>p_authority_ref OR v_prior.source_ref<>p_source_ref THEN
      RAISE EXCEPTION 'deployment vehicle idempotency key conflicts with prior assignment';
    END IF;
    SELECT e.source_event_id INTO v_event_id
    FROM sw_police.unit_deployment_resource_event e
    WHERE e.deployment_resource_id=v_prior.deployment_resource_id
      AND e.event_kind='assigned';
    RETURN QUERY SELECT v_prior.deployment_resource_id,v_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_deployment FROM sw_police.unit_deployment
  WHERE deployment_id=p_deployment_id FOR UPDATE;
  IF NOT FOUND OR v_deployment.status<>'authorised' THEN
    RAISE EXCEPTION 'vehicle can only be assigned to an authorised deployment';
  END IF;

  SELECT * INTO v_asset FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id FOR UPDATE;
  IF NOT FOUND OR v_asset.serviceability_state<>'serviceable'
     OR v_asset.lifecycle_state<>'allocated' THEN
    RAISE EXCEPTION 'deployment vehicle is not allocated and serviceable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.resource_model rm
    WHERE rm.resource_model_id=v_asset.resource_model_id
      AND rm.category_code='vehicle'
  ) THEN
    RAISE EXCEPTION 'deployment resource is not a vehicle';
  END IF;

  SELECT * INTO v_allocation FROM sw_police.resource_allocation ra
  WHERE ra.asset_id=p_asset_id AND ra.unit_id=v_deployment.unit_id
    AND ra.status='active' AND ra.effective_to_tick IS NULL
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'deployment vehicle is not actively allocated to the deploying unit';
  END IF;

  v_assignment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_RESOURCE_ASSIGNED','police','bp11:deployment:vehicle',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment_resource(
    deployment_resource_id,deployment_id,asset_id,assigned_tick,role_code,
    actor_ref,authority_ref,idempotency_key,source_ref
  ) VALUES (
    v_assignment_id,p_deployment_id,p_asset_id,p_effective_tick,p_role_code,
    p_actor_ref,p_authority_ref,p_idempotency_key,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_resource_event(
    deployment_resource_id,event_kind,effective_tick,source_event_id,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_assignment_id,'assigned',p_effective_tick,v_event_id,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref
  );

  RETURN QUERY SELECT v_assignment_id,v_event_id;
END
$bp11$;

-- A terminal deployment event releases every reserved vehicle atomically.
-- The vehicle remains in its unit pool; only the deployment reservation ends.
CREATE FUNCTION sw_police.release_deployment_vehicles_on_terminal_event()
RETURNS trigger LANGUAGE plpgsql AS $bp11$
BEGIN
  IF NEW.resulting_status IN ('completed','cancelled','stood_down','rejected','reassigned','expired') THEN
    WITH released AS (
      UPDATE sw_police.unit_deployment_resource r
      SET released_tick=NEW.effective_tick
      WHERE r.deployment_id=NEW.deployment_id AND r.released_tick IS NULL
      RETURNING r.deployment_resource_id,r.actor_ref,r.authority_ref,r.source_ref
    )
    INSERT INTO sw_police.unit_deployment_resource_event(
      deployment_resource_id,event_kind,effective_tick,source_event_id,
      actor_ref,authority_ref,reason,source_ref
    )
    SELECT r.deployment_resource_id,'released',NEW.effective_tick,
      NEW.source_event_id,NEW.actor_ref,coalesce(NEW.authority_ref,r.authority_ref),
      NEW.reason,r.source_ref
    FROM released r;
  END IF;
  RETURN NEW;
END
$bp11$;

CREATE TRIGGER unit_deployment_vehicle_release
AFTER INSERT ON sw_police.unit_deployment_event
FOR EACH ROW EXECUTE FUNCTION sw_police.release_deployment_vehicles_on_terminal_event();

-- BP11 explicit task capability and selected-crew qualification enforcement.
-- Additive; qualification policies and NPC outcomes remain BP05/BP32 governed.
CREATE OR REPLACE FUNCTION sw_police.create_authorised_unit_deployment(
  p_unit_id text,
  p_capability_code text,
  p_incident_id integer,
  p_membership_ids uuid[],
  p_objective text,
  p_priority integer,
  p_actor_ref text,
  p_authority_ref text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid,status text,unit_id text,assigned_members integer,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth AS $bp11$
DECLARE
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident record;
  v_readiness sw_police.unit_readiness%ROWTYPE;
  v_profile sw_police.unit_profile%ROWTYPE;
  v_deployment_id uuid;
  v_event_id bigint;
  v_existing sw_police.unit_deployment%ROWTYPE;
  v_member_count integer;
BEGIN
  IF p_unit_id IS NULL OR length(trim(p_unit_id))=0
     OR p_capability_code IS NULL OR p_capability_code !~ '^[a-z][a-z0-9_]{1,63}$'
     OR p_incident_id IS NULL OR p_incident_id<1
     OR p_membership_ids IS NULL
     OR cardinality(p_membership_ids)=0
     OR cardinality(p_membership_ids)<>(SELECT count(DISTINCT x) FROM unnest(p_membership_ids) x)
     OR p_objective IS NULL OR length(trim(p_objective))=0 OR length(p_objective)>1000
     OR p_priority IS NULL OR p_priority NOT BETWEEN 1 AND 5
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})$'
     OR p_authority_ref IS NULL OR length(trim(p_authority_ref))=0 OR length(p_authority_ref)>200
     OR p_source_ref IS NULL OR length(trim(p_source_ref))=0 OR length(p_source_ref)>200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid authorised deployment definition';
  END IF;

  -- BP12 owns incident records. Do not fabricate or shadow them.
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_incident' AND c.relname='incident'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
       WHERE n.nspname='sw_incident' AND c.relname='incident_location'
     )
     OR (SELECT count(*) FROM information_schema.columns
         WHERE table_schema='sw_incident' AND table_name='incident'
           AND column_name IN ('incident_id','incident_ref','status'))<>3
     OR (SELECT count(*) FROM information_schema.columns
         WHERE table_schema='sw_incident' AND table_name='incident_location'
           AND column_name IN ('incident_id','location_ref','effective_tick','incident_location_id'))<>4 THEN
    RETURN QUERY SELECT NULL::uuid,'rejected'::text,p_unit_id,0,NULL::bigint;
    RETURN;
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'deployment creation requires running player-present simulation';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'deployment effective tick is behind world clock';
  END IF;

  SELECT * INTO v_existing FROM sw_police.unit_deployment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.unit_id<>p_unit_id
       OR v_existing.task_capability_code IS DISTINCT FROM p_capability_code
       OR v_existing.task_ref<>(
        SELECT incident_ref FROM sw_incident.incident WHERE incident_id=p_incident_id)
       OR v_existing.objective<>p_objective OR v_existing.priority<>p_priority
       OR v_existing.issuing_personnel_id IS DISTINCT FROM
          (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
            (SELECT personnel_id FROM sw_police.personnel_service_current
             WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
           ELSE NULL END)
       OR NOT EXISTS (
          SELECT 1 FROM sw_police.unit_deployment_event e
          WHERE e.deployment_id=v_existing.deployment_id
            AND e.event_kind='authorised' AND e.actor_ref=p_actor_ref
       ) THEN
      RAISE EXCEPTION 'deployment idempotency key conflicts with prior definition';
    END IF;
    RETURN QUERY SELECT v_existing.deployment_id,v_existing.status,v_existing.unit_id,
      (SELECT count(*)::integer FROM sw_police.unit_deployment_member m
       WHERE m.deployment_id=v_existing.deployment_id),v_existing.source_event_id;
    RETURN;
  END IF;

  SELECT * INTO v_incident FROM sw_incident.incident
  WHERE incident_id=p_incident_id FOR UPDATE;
  IF NOT FOUND OR v_incident.status NOT IN ('ASSESSED','ALLOCATED') THEN
    RAISE EXCEPTION 'incident must be assessed or allocated before deployment';
  END IF;

  SELECT up.* INTO v_profile FROM sw_police.unit_profile AS up
  WHERE up.unit_id=p_unit_id FOR SHARE;
  IF NOT FOUND OR v_profile.lifecycle_state<>'active' OR NOT v_profile.dispatchable THEN
    RAISE EXCEPTION 'unit is not an active dispatch unit';
  END IF;
  IF NOT (p_capability_code=ANY(v_profile.capability_codes)) THEN
    RAISE EXCEPTION 'requested task capability is not declared by the selected unit';
  END IF;

  SELECT ur.* INTO v_readiness FROM sw_police.unit_readiness AS ur
  WHERE ur.unit_id=p_unit_id;
  IF NOT FOUND OR v_readiness.dispatch_eligible IS DISTINCT FROM true
     OR v_readiness.operational_status<>'available'
     OR v_readiness.resources_ready IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'unit is not dispatch eligible: %',coalesce(v_readiness.readiness_reason,'readiness_unknown');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement r
    WHERE r.unit_id=p_unit_id AND r.capability_code=p_capability_code
      AND r.effective_from_tick<=p_effective_tick
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_effective_tick)
  ) THEN
    RAISE EXCEPTION 'task capability qualification policy is unknown at deployment tick';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.unit_deployment d
    WHERE d.unit_id=p_unit_id AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused')
  ) THEN RAISE EXCEPTION 'unit already has an active deployment'; END IF;

  -- Crew must hold a live membership in this unit at the deployment's
  -- effective tick. A future, expired, planned-ended, or re-owned post
  -- membership must never pass merely because actual_end_tick is still NULL.
  SELECT count(*)::integer INTO v_member_count
  FROM sw_police.unit_membership m
  JOIN sw_police.personnel_service_current p USING(personnel_id)
  WHERE m.membership_id=ANY(p_membership_ids)
    AND m.unit_id=p_unit_id
    AND m.effective_from_tick<=p_effective_tick
    AND (m.planned_end_tick IS NULL OR m.planned_end_tick>=p_effective_tick)
    AND (m.actual_end_tick IS NULL OR m.actual_end_tick>=p_effective_tick)
    AND sw_police.authorised_post_component_owner_at(m.post_id,p_effective_tick)=p_unit_id
    AND p.service_state IN ('active','probationary')
    AND NOT EXISTS (
      SELECT 1
      FROM sw_police.unit_deployment_member dm
      JOIN sw_police.unit_deployment prior
        ON prior.deployment_id=dm.deployment_id
      WHERE dm.membership_id=m.membership_id
        AND dm.released_tick IS NULL
        AND prior.status IN
          ('authorised','issued','acknowledged','mobilising','active','paused')
    );
  IF v_member_count<>cardinality(p_membership_ids)
     OR v_member_count<v_profile.minimum_crew_size THEN
    RAISE EXCEPTION 'crew membership is invalid or below minimum staffing';
  END IF;

  -- Every selected officer must hold every active qualification requirement
  -- for the explicitly requested task capability at the deployment tick.
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_capability_qualification_requirement req
    WHERE req.unit_id=p_unit_id AND req.capability_code=p_capability_code
      AND req.effective_from_tick<=p_effective_tick
      AND (req.effective_to_tick IS NULL OR req.effective_to_tick>=p_effective_tick)
      AND EXISTS (
        SELECT 1 FROM sw_police.unit_membership selected
        WHERE selected.membership_id=ANY(p_membership_ids)
          AND NOT EXISTS (
            SELECT 1 FROM (
              SELECT q.verification_status,q.valid_to_tick
              FROM sw_police.personnel_qualification_reference q
              WHERE q.personnel_id=selected.personnel_id
                AND q.qualification_ref=req.qualification_ref
                AND q.effective_from_tick<=p_effective_tick
              ORDER BY q.effective_from_tick DESC,q.qualification_record_id DESC
              LIMIT 1
            ) latest
            WHERE latest.verification_status='verified'
              AND (latest.valid_to_tick IS NULL OR latest.valid_to_tick>=p_effective_tick)
          )
      )
  ) THEN
    RAISE EXCEPTION 'selected crew lacks current verified task capability qualification';
  END IF;

  IF p_actor_ref LIKE 'officer-person:%'
     AND NOT sw_police.bp08_command_authority_matches_unit(
       p_unit_id,p_actor_ref,p_authority_ref,p_effective_tick
     ) THEN
    RAISE EXCEPTION 'actor does not hold substantive BP05 command authority for this unit';
  END IF;

  v_deployment_id:=gen_random_uuid();
  v_event_id:=sw_runtime.submit_event_work(
    'UNIT_DEPLOYMENT_AUTHORISED','police','bp08:deployment:create',1,1,
    p_effective_tick,p_priority,p_idempotency_key,p_actor_ref,'bp08',
    p_source_ref,NULL,v_deployment_id,'police_operational',5
  );

  INSERT INTO sw_police.unit_deployment(
    deployment_id,unit_id,deployment_type,task_ref,location_ref,geographic_scope,
    objective,issuing_personnel_id,authority_ref,start_tick,status,priority,
    source_event_id,idempotency_key,source_ref,task_capability_code
  ) VALUES (
    v_deployment_id,p_unit_id,'incident',v_incident.incident_ref,
    (SELECT location_ref FROM sw_incident.incident_location
     WHERE incident_id=p_incident_id AND location_role='primary'
     ORDER BY effective_tick DESC,incident_location_id DESC LIMIT 1),
    'SALTWATER_CITY_STATE',p_objective,
    (CASE WHEN p_actor_ref LIKE 'officer-person:%' THEN
       (SELECT personnel_id FROM sw_police.personnel_service_current
        WHERE person_id=substring(p_actor_ref from 16)::integer LIMIT 1)
     ELSE NULL END),
    p_authority_ref,p_effective_tick,'authorised',p_priority,v_event_id,
    p_idempotency_key,p_source_ref,p_capability_code
  );

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    v_deployment_id,v_event_id,'authorised',NULL,'authorised',
    p_effective_tick,p_actor_ref,p_authority_ref,p_objective,p_source_ref
  );

  INSERT INTO sw_police.unit_deployment_member(
    deployment_id,membership_id,assigned_tick,role_code,source_ref
  )
  SELECT v_deployment_id,m.membership_id,p_effective_tick,'incident_response',p_source_ref
  FROM sw_police.unit_membership m
  WHERE m.membership_id=ANY(p_membership_ids);

  RETURN QUERY SELECT v_deployment_id,'authorised'::text,p_unit_id,v_member_count,v_event_id;
END
$bp11$;

-- BP11: keep BP08 unit availability and deployment crew reservations
-- synchronised with the authoritative deployment lifecycle.
-- Disposable CI only until separately approved for production.
CREATE OR REPLACE FUNCTION sw_police.transition_unit_deployment(
  p_deployment_id uuid,
  p_expected_status text,
  p_resulting_status text,
  p_event_kind text,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(deployment_id uuid, status text, event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,sw_police,sw_runtime,sw_core,sw_auth AS $bp11$
DECLARE
  deployment_row sw_police.unit_deployment%ROWTYPE;
  prior_event_id bigint;
  new_event_id bigint;
  event_code text;
  current_tick bigint;
  linked_incident_id integer;
  prior_unit_status text;
  prior_unit_location text;
  resulting_unit_status text;
BEGIN
  IF p_deployment_id IS NULL
     OR p_expected_status IS NULL OR p_resulting_status IS NULL
     OR p_event_kind NOT IN ('issued','acknowledged','mobilising','started',
          'reassigned','stood_down','completed','cancelled','rejected')
     OR p_actor_ref IS NULL OR length(p_actor_ref) NOT BETWEEN 1 AND 200
     OR p_reason IS NULL OR length(trim(p_reason))=0 OR length(p_reason)>500
     OR p_source_ref IS NULL OR length(p_source_ref) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid dispatch transition request';
  END IF;

  SELECT * INTO deployment_row
  FROM sw_police.unit_deployment
  WHERE unit_deployment.deployment_id=p_deployment_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'deployment not found'; END IF;

  IF deployment_row.deployment_type='incident' AND (
    NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='sw_incident' AND c.relname='incident'
    )
    OR (SELECT count(*) FROM information_schema.columns
        WHERE table_schema='sw_incident' AND table_name='incident'
          AND column_name IN ('incident_id','incident_ref','status'))<>3
    OR to_regprocedure(
      'sw_incident.record_operational_timeline_event(integer,text,text,text,text,text,text,text,text,text,text)'
    ) IS NULL
  ) THEN
    RAISE EXCEPTION 'BP12 incident owner is not installed; dispatch transition is unavailable';
  END IF;

  SELECT e.source_event_id INTO prior_event_id
  FROM sw_police.unit_deployment_event e
  JOIN sw_runtime.event_work w ON w.event_id=e.source_event_id
  WHERE w.idempotency_key=p_idempotency_key
    AND e.deployment_id=p_deployment_id
    AND e.resulting_status=p_resulting_status
    AND e.event_kind=p_event_kind
    AND e.reason=p_reason
    AND e.source_ref=p_source_ref
    AND e.actor_ref=p_actor_ref;
  IF prior_event_id IS NOT NULL THEN
    RETURN QUERY SELECT p_deployment_id,p_resulting_status,prior_event_id;
    RETURN;
  END IF;

  IF deployment_row.status<>p_expected_status THEN
    RAISE EXCEPTION 'deployment status conflict: expected %, found %',
      p_expected_status,deployment_row.status;
  END IF;
  IF NOT (
    (p_expected_status='authorised' AND p_resulting_status='issued' AND p_event_kind='issued')
    OR (p_expected_status='issued' AND p_resulting_status='acknowledged' AND p_event_kind='acknowledged')
    OR (p_expected_status='issued' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status='acknowledged' AND p_resulting_status='mobilising' AND p_event_kind='mobilising')
    OR (p_expected_status='acknowledged' AND p_resulting_status='rejected' AND p_event_kind='rejected')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='cancelled' AND p_event_kind='cancelled')
    OR (p_expected_status IN ('issued','acknowledged','mobilising','active')
        AND p_resulting_status='reassigned' AND p_event_kind='reassigned')
    OR (p_expected_status='mobilising' AND p_resulting_status='active' AND p_event_kind='started')
    OR (p_expected_status='active' AND p_resulting_status='completed' AND p_event_kind='completed')
    OR (p_expected_status='active' AND p_resulting_status='stood_down' AND p_event_kind='stood_down')
  ) THEN RAISE EXCEPTION 'invalid dispatch status transition'; END IF;

  SELECT world_tick INTO current_tick
  FROM sw_runtime.state WHERE singleton=1;
  IF current_tick IS NULL OR p_effective_tick<current_tick
     OR p_effective_tick<deployment_row.start_tick THEN
    RAISE EXCEPTION 'dispatch effective tick is behind the world clock or deployment start';
  END IF;

  event_code := CASE p_event_kind
    WHEN 'issued' THEN 'UNIT_DEPLOYMENT_ISSUED'
    WHEN 'acknowledged' THEN 'UNIT_DEPLOYMENT_ACKNOWLEDGED'
    WHEN 'rejected' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'mobilising' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'started' THEN 'UNIT_DEPLOYMENT_STARTED'
    WHEN 'reassigned' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'stood_down' THEN 'UNIT_DEPLOYMENT_CHANGED'
    WHEN 'completed' THEN 'UNIT_DEPLOYMENT_COMPLETED'
    WHEN 'cancelled' THEN 'UNIT_DEPLOYMENT_CANCELLED'
  END;

  -- Unit-level lock serialises concurrent deployment transitions for one unit.
  PERFORM 1
  FROM sw_police.unit_profile
  WHERE unit_id=deployment_row.unit_id
  FOR UPDATE;

  new_event_id := sw_runtime.submit_event_work(
    event_code, 'police', 'bp08:deployment:transition', 1, 1,
    p_effective_tick, 0, p_idempotency_key, p_actor_ref, 'bp08',
    p_source_ref, NULL, p_deployment_id, 'police_operational', 5
  );

  UPDATE sw_police.unit_deployment
  SET status=p_resulting_status,
      actual_end_tick=CASE WHEN p_resulting_status IN
        ('completed','cancelled','stood_down','rejected','reassigned')
        THEN p_effective_tick ELSE actual_end_tick END
  WHERE unit_deployment.deployment_id=p_deployment_id;

  INSERT INTO sw_police.unit_deployment_event(
    deployment_id,source_event_id,event_kind,prior_status,resulting_status,
    effective_tick,actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_deployment_id,new_event_id,p_event_kind,p_expected_status,p_resulting_status,
    p_effective_tick,p_actor_ref,deployment_row.authority_ref,p_reason,p_source_ref
  );

  SELECT operational_status INTO prior_unit_status
  FROM sw_police.unit_current_status
  WHERE unit_id=deployment_row.unit_id;

  -- Preserve the last recorded physical position. A deployment's location_ref
  -- is the task destination, not proof that the unit arrived there. Never
  -- overwrite a known or unknown unit position during cancel/reassign/stand-down.
  SELECT location_ref INTO prior_unit_location
  FROM sw_police.unit_status_event
  WHERE unit_id=deployment_row.unit_id
  ORDER BY effective_tick DESC,unit_status_event_id DESC
  LIMIT 1;

  -- Recompute commitment from the canonical deployment rows after this
  -- deployment has transitioned. Mobilising/active/paused takes precedence
  -- over authorised/issued/acknowledged. Proposed and awaiting-approval
  -- work does not commit the unit.
  SELECT CASE
    WHEN bool_or(d.status IN ('mobilising','active','paused')) THEN 'deployed'
    WHEN count(*)>0 THEN 'committed'
    ELSE NULL
  END
  INTO resulting_unit_status
  FROM sw_police.unit_deployment d
  WHERE d.unit_id=deployment_row.unit_id
    AND d.status IN
      ('authorised','issued','acknowledged','mobilising','active','paused');

  IF resulting_unit_status IS NULL
     AND prior_unit_status IN ('committed','deployed') THEN
    resulting_unit_status := 'available';
  END IF;

  -- Preserve independently imposed unavailable/out-of-service/training/
  -- administrative states. Only deployment-controlled states are replaced.
  IF resulting_unit_status IS NOT NULL
     AND prior_unit_status IN ('available','committed','deployed')
     AND prior_unit_status IS DISTINCT FROM resulting_unit_status THEN
    INSERT INTO sw_police.unit_status_event(
      unit_id,status,effective_tick,source_event_id,actor_ref,reason,
      location_ref,source_ref
    ) VALUES (
      deployment_row.unit_id,resulting_unit_status,p_effective_tick,new_event_id,
      p_actor_ref,p_reason,prior_unit_location,p_source_ref
    );
  END IF;

  IF p_resulting_status IN ('completed','cancelled','stood_down','rejected','reassigned') THEN
    UPDATE sw_police.unit_deployment_member AS dm
    SET released_tick=p_effective_tick
    WHERE dm.deployment_id=p_deployment_id AND dm.released_tick IS NULL;
  END IF;

  IF p_event_kind='acknowledged' AND deployment_row.deployment_type='incident' THEN
    SELECT i.incident_id INTO linked_incident_id
    FROM sw_incident.incident i
    WHERE i.incident_ref=deployment_row.task_ref
    FOR UPDATE;
    IF linked_incident_id IS NULL THEN
      RAISE EXCEPTION 'incident deployment has no matching BP12 incident';
    END IF;
    PERFORM sw_incident.record_operational_timeline_event(
      linked_incident_id,'DISPATCH_ACKNOWLEDGED',p_actor_ref,
      deployment_row.authority_ref,p_source_ref,
      'deployment:'||p_deployment_id::text,deployment_row.unit_id,
      p_deployment_id::text,NULL,p_reason,
      'bp12:dispatch-ack:'||md5(p_idempotency_key)
    );
  END IF;

  RETURN QUERY SELECT p_deployment_id,p_resulting_status,new_event_id;
END
$bp11$;

REVOKE ALL ON TABLE sw_police.unit_deployment_resource,
 sw_police.unit_deployment_resource_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON TABLE sw_police.unit_deployment_resource,
 sw_police.unit_deployment_resource_event TO sw_game_readonly,sw_game_command;

REVOKE ALL ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.transition_unit_deployment(
 uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.transition_unit_deployment(
 uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

REVOKE ALL ON FUNCTION sw_police.assign_unit_deployment_vehicle(
 uuid,text,text,text,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.assign_unit_deployment_vehicle(
 uuid,text,text,text,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.unit_deployment_resource
 IS 'BP08-owned vehicle/resource reservations attached to a deployment; BP09 remains the authority for asset readiness.';
COMMENT ON FUNCTION sw_police.create_authorised_unit_deployment(
 text,text,integer,uuid[],text,integer,text,text,text,text,bigint
) IS 'Creates an incident deployment only when BP12 incident master and location interfaces exist; otherwise returns a rejected result without creating a deployment.';
COMMIT;

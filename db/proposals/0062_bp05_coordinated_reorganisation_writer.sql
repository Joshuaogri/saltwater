-- BP05 controlled coordinated ownership and functional-responsibility reorganisation.
-- Adds the first atomic writer over the append-only ownership/supersession ledgers.
BEGIN;

CREATE SCHEMA IF NOT EXISTS sw_crypto;
REVOKE ALL ON SCHEMA sw_crypto FROM PUBLIC,sw_game_readonly,sw_game_command;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA sw_crypto;
ALTER EXTENSION pgcrypto SET SCHEMA sw_crypto;

CREATE OR REPLACE FUNCTION sw_police.apply_coordinated_organisation_reorganisation(
  p_reorganisation_id text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_governance_decision_id text,
  p_reason text,
  p_manifest jsonb,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance,sw_crypto
AS $bp05$
DECLARE
  v_runtime_state smallint;
  v_player_present boolean;
  v_world_tick bigint;
  v_payload jsonb;
  v_existing sw_police.structure_change_event%ROWTYPE;
  v_structure_version_no integer;
  v_structure_version_id text;
  v_event_id bigint;
  v_item record;
  v_prior sw_police.police_function_coverage%ROWTYPE;
  v_new_position_owner text;
  v_new_post_owner text;
  v_seen text[];
  v_manifest_hash text;
BEGIN
  IF length(trim(coalesce(p_reorganisation_id,'')))<8
     OR length(trim(coalesce(p_actor_ref,'')))=0
     OR length(trim(coalesce(p_governance_decision_id,'')))=0
     OR length(trim(coalesce(p_reason,'')))=0
     OR length(trim(coalesce(p_source_ref,'')))=0
     OR length(trim(coalesce(p_idempotency_key,'')))<8
     OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'reorganisation identity, effective tick, actor, BP30 decision, reason, source and idempotency key are required';
  END IF;
  IF jsonb_typeof(p_manifest)<>'object'
     OR jsonb_typeof(coalesce(p_manifest->'positions','[]'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_manifest->'posts','[]'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_manifest->'functions','[]'::jsonb))<>'array' THEN
    RAISE EXCEPTION 'manifest must be an object with positions, posts and functions arrays';
  END IF;
  IF p_manifest->>'open_cases_preserved' IS DISTINCT FROM 'true'
     OR p_manifest->>'assignments_preserved' IS DISTINCT FROM 'true'
     OR p_manifest->>'resources_preserved' IS DISTINCT FROM 'true'
     OR p_manifest->>'historical_records_preserved' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'manifest must explicitly preserve cases, assignments, resources and historical records';
  END IF;
  IF jsonb_array_length(coalesce(p_manifest->'positions','[]'::jsonb))
     +jsonb_array_length(coalesce(p_manifest->'posts','[]'::jsonb))
     +jsonb_array_length(coalesce(p_manifest->'functions','[]'::jsonb))=0 THEN
    RAISE EXCEPTION 'reorganisation manifest must contain at least one ownership or function-responsibility change';
  END IF;

  v_payload:=jsonb_build_object(
    'reorganisation_id',p_reorganisation_id,
    'effective_tick',p_effective_tick,
    'actor_ref',p_actor_ref,
    'governance_decision_id',p_governance_decision_id,
    'reason',p_reason,
    'manifest',p_manifest,
    'source_ref',p_source_ref
  );

  PERFORM pg_advisory_xact_lock(hashtextextended('SWPS-COORDINATED-REORGANISATION',0));
  SELECT * INTO v_existing
  FROM sw_police.structure_change_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.request_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'reorganisation idempotency key was reused with different canonical request content';
    END IF;
    RETURN v_existing.structure_change_event_id;
  END IF;

  SELECT state,player_present,world_tick
    INTO v_runtime_state,v_player_present,v_world_tick
  FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime_state<>2 OR NOT v_player_present THEN
    RAISE EXCEPTION 'coordinated reorganisation requires a running simulation and present player';
  END IF;
  IF p_effective_tick<>v_world_tick THEN
    RAISE EXCEPTION 'reorganisation must be effective at the committed simulation tick';
  END IF;
  IF p_effective_tick<=(SELECT coalesce(max(effective_tick),0) FROM sw_police.structure_version) THEN
    RAISE EXCEPTION 'reorganisation must create a later structure version, not backdate or overlap an existing structure version';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_governance_decision_id,p_actor_ref,'organisation_reorganisation',
    'police_service','SWPS-DEP-001',p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP30 governance decision does not authorise this actor, action, police-service scope or effective tick';
  END IF;

  -- Validate all component destinations before any persistent write.
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'positions','[]'::jsonb))
      AS x(position_id text,from_component_id text,to_component_id text)
    UNION ALL
    SELECT NULL::text,x.from_component_id,x.to_component_id
    FROM jsonb_to_recordset(coalesce(p_manifest->'posts','[]'::jsonb))
      AS x(post_id text,from_component_id text,to_component_id text)
    UNION ALL
    SELECT NULL::text,NULL::text,x.accountable_owner_component_id
    FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
    UNION ALL
    SELECT NULL::text,NULL::text,x.operational_performer_component_id
    FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
    UNION ALL
    SELECT NULL::text,NULL::text,x.supervisor_component_id
    FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
  LOOP
    IF v_item.to_component_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick) c
      WHERE c.component_id=v_item.to_component_id AND c.activation_status='active'
    ) THEN
      RAISE EXCEPTION 'every destination component must exist and be active at the effective tick';
    END IF;
  END LOOP;

  -- Verify position catalogue transfers against the expected current owner.
  v_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'positions','[]'::jsonb))
      AS x(position_id text,from_component_id text,to_component_id text)
  LOOP
    IF v_item.position_id IS NULL OR v_item.from_component_id IS NULL
       OR v_item.to_component_id IS NULL OR v_item.from_component_id=v_item.to_component_id
       OR v_item.position_id=ANY(v_seen) THEN
      RAISE EXCEPTION 'position transfer items must be complete, unique and move between different components';
    END IF;
    v_seen:=array_append(v_seen,v_item.position_id);
    SELECT sw_police.position_component_owner_at(v_item.position_id,p_effective_tick)
      INTO v_new_position_owner;
    IF v_new_position_owner IS NULL OR v_new_position_owner<>v_item.from_component_id THEN
      RAISE EXCEPTION 'position % expected owner is stale; expected %, actual %',
        v_item.position_id,v_item.from_component_id,v_new_position_owner;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sw_police.position_definition WHERE position_id=v_item.position_id) THEN
      RAISE EXCEPTION 'unknown position definition %',v_item.position_id;
    END IF;
  END LOOP;

  -- Validate each post independently; position definitions are reusable catalogue
  -- entries and do not dictate the component that owns an individual post.
  v_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'posts','[]'::jsonb))
      AS x(post_id text,from_component_id text,to_component_id text)
  LOOP
    IF v_item.post_id IS NULL OR v_item.from_component_id IS NULL
       OR v_item.to_component_id IS NULL OR v_item.from_component_id=v_item.to_component_id
       OR v_item.post_id=ANY(v_seen) THEN
      RAISE EXCEPTION 'authorised-post transfer items must be complete, unique and move between different components';
    END IF;
    v_seen:=array_append(v_seen,v_item.post_id);
    SELECT sw_police.authorised_post_component_owner_at(v_item.post_id,p_effective_tick)
      INTO v_new_post_owner;
    IF v_new_post_owner IS NULL OR v_new_post_owner<>v_item.from_component_id THEN
      RAISE EXCEPTION 'post % expected owner is stale; expected %, actual %',
        v_item.post_id,v_item.from_component_id,v_new_post_owner;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sw_police.authorised_post
                   WHERE post_id=v_item.post_id AND post_status<>'abolished') THEN
      RAISE EXCEPTION 'unknown or abolished authorised post %',v_item.post_id;
    END IF;
  END LOOP;

  -- Validate coverage replacements and reject duplicate prior/replacement IDs.
  v_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
  LOOP
    IF v_item.prior_coverage_id IS NULL OR v_item.replacement_coverage_id IS NULL
       OR v_item.accountable_owner_component_id IS NULL
       OR v_item.operational_performer_component_id IS NULL
       OR v_item.supervisor_component_id IS NULL
       OR v_item.prior_coverage_id=ANY(v_seen) THEN
      RAISE EXCEPTION 'function coverage items must specify unique prior/replacement identities and all three responsible components';
    END IF;
    v_seen:=array_append(v_seen,v_item.prior_coverage_id);
    SELECT * INTO v_prior FROM sw_police.police_function_coverage
    WHERE coverage_id=v_item.prior_coverage_id FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (
      SELECT 1 FROM sw_police.police_function_coverage_at_tick(p_effective_tick) c
      WHERE c.coverage_id=v_item.prior_coverage_id
    ) THEN
      RAISE EXCEPTION 'prior function coverage % is not the active version at the effective tick',v_item.prior_coverage_id;
    END IF;
    IF EXISTS (SELECT 1 FROM sw_police.police_function_coverage
               WHERE coverage_id=v_item.replacement_coverage_id) THEN
      RAISE EXCEPTION 'replacement coverage identity % already exists',v_item.replacement_coverage_id;
    END IF;
  END LOOP;

  SELECT coalesce(max(version_no),0)+1 INTO v_structure_version_no
  FROM sw_police.structure_version;
  v_structure_version_id:='SWPS-ORG-V'||v_structure_version_no;
  v_manifest_hash:=encode(digest(convert_to(p_manifest::text,'UTF8'),'sha256'),'hex');

  INSERT INTO sw_police.structure_version(
    structure_version_id,version_no,effective_tick,change_reason,source_ref
  ) VALUES (
    v_structure_version_id,v_structure_version_no,p_effective_tick,p_reason,p_source_ref
  );

  INSERT INTO sw_police.structure_change_event(
    structure_version_id,change_kind,affected_component_id,
    effective_tick,actor_ref,authority_ref,reason,impact_manifest,source_ref,
    idempotency_key,request_payload
  ) VALUES (
    v_structure_version_id,'structure_reorganised',NULL,p_effective_tick,
    p_actor_ref,p_governance_decision_id,p_reason,p_manifest,p_source_ref,
    p_idempotency_key,v_payload
  ) RETURNING structure_change_event_id INTO v_event_id;

  INSERT INTO sw_police.organisation_reorganisation(
    reorganisation_id,structure_change_event_id,effective_tick,manifest_sha256,
    actor_ref,authority_ref,reason,source_ref
  ) VALUES (
    p_reorganisation_id,v_event_id,p_effective_tick,v_manifest_hash,
    p_actor_ref,p_governance_decision_id,p_reason,p_source_ref
  );

  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'positions','[]'::jsonb))
      AS x(position_id text,from_component_id text,to_component_id text)
  LOOP
    INSERT INTO sw_police.position_component_transfer(
      reorganisation_id,position_id,from_component_id,to_component_id,effective_tick,source_ref
    ) VALUES (
      p_reorganisation_id,v_item.position_id,v_item.from_component_id,
      v_item.to_component_id,p_effective_tick,p_source_ref
    );
  END LOOP;

  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'posts','[]'::jsonb))
      AS x(post_id text,from_component_id text,to_component_id text)
  LOOP
    INSERT INTO sw_police.authorised_post_component_transfer(
      reorganisation_id,post_id,from_component_id,to_component_id,effective_tick,source_ref
    ) VALUES (
      p_reorganisation_id,v_item.post_id,v_item.from_component_id,
      v_item.to_component_id,p_effective_tick,p_source_ref
    );
  END LOOP;

  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
  LOOP
    SELECT * INTO v_prior FROM sw_police.police_function_coverage
    WHERE coverage_id=v_item.prior_coverage_id;
    INSERT INTO sw_police.police_function_coverage(
      coverage_id,function_code,version_no,accountable_owner_component_id,
      operational_performer_component_id,supervisor_component_id,
      service_coverage,escalation_route,continuity_plan,
      effective_from_tick,effective_to_tick,source_ref
    ) VALUES (
      v_item.replacement_coverage_id,v_prior.function_code,v_prior.version_no+1,
      v_item.accountable_owner_component_id,v_item.operational_performer_component_id,
      v_item.supervisor_component_id,v_prior.service_coverage,v_prior.escalation_route,
      v_prior.continuity_plan,p_effective_tick,NULL,p_source_ref
    );
    INSERT INTO sw_police.police_function_support(
      coverage_id,support_component_id,support_role,source_ref
    )
    SELECT v_item.replacement_coverage_id,s.support_component_id,s.support_role,p_source_ref
    FROM sw_police.police_function_support s
    WHERE s.coverage_id=v_item.prior_coverage_id;

    INSERT INTO sw_police.police_function_coverage_supersession(
      prior_coverage_id,replacement_coverage_id,effective_tick,
      actor_ref,authority_ref,reason,source_ref
    ) VALUES (
      v_item.prior_coverage_id,v_item.replacement_coverage_id,p_effective_tick,
      p_actor_ref,p_governance_decision_id,p_reason,p_source_ref
    );
  END LOOP;

  RETURN v_event_id;
END
$bp05$;

REVOKE ALL ON FUNCTION sw_police.apply_coordinated_organisation_reorganisation(
  text,bigint,text,text,text,jsonb,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.apply_coordinated_organisation_reorganisation(
  text,bigint,text,text,text,jsonb,text,text
) TO sw_game_command;

COMMIT;

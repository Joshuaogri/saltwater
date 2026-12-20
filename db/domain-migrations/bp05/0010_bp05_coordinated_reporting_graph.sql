-- BP05 coordinated ownership, component hierarchy and reporting-link reorganisation.
-- Adds the first atomic writer over the append-only ownership/supersession ledgers.
-- BP05 coordinated component hierarchy and reporting-link migration.
BEGIN;

CREATE TABLE sw_police.organisation_reorganisation_item (
  item_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  item_sequence integer NOT NULL CHECK(item_sequence>0),
  item_type text NOT NULL CHECK(item_type IN (
    'position_owner','authorised_post_owner','function_coverage',
    'component_parent','component_reporting','post_reporting'
  )),
  source_item_id text NOT NULL,
  replacement_item_id text,
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  item_payload jsonb NOT NULL CHECK(jsonb_typeof(item_payload)='object'),
  UNIQUE(reorganisation_id,item_sequence),
  UNIQUE(reorganisation_id,item_type,source_item_id)
);

CREATE TABLE sw_police.reorganisation_component_parent_change (
  change_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  from_parent_component_id text REFERENCES sw_police.organisation_component(component_id),
  to_parent_component_id text NOT NULL REFERENCES sw_police.organisation_component(component_id),
  prior_component_version integer NOT NULL CHECK(prior_component_version>0),
  resulting_component_version integer NOT NULL CHECK(resulting_component_version>prior_component_version),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  UNIQUE(reorganisation_id,component_id)
);

CREATE TABLE sw_police.reorganisation_reporting_relationship_change (
  change_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  prior_relationship_id text NOT NULL REFERENCES sw_police.reporting_relationship(relationship_id),
  replacement_relationship_id text NOT NULL UNIQUE REFERENCES sw_police.reporting_relationship(relationship_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  UNIQUE(reorganisation_id,prior_relationship_id)
);

DROP INDEX IF EXISTS sw_police.position_one_current_line_supervisor;

CREATE TABLE sw_police.position_reporting_relationship_termination (
  termination_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  relationship_id text NOT NULL UNIQUE REFERENCES sw_police.position_reporting_relationship(relationship_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);

CREATE TABLE sw_police.reorganisation_post_reporting_change (
  change_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reorganisation_id text NOT NULL REFERENCES sw_police.organisation_reorganisation(reorganisation_id),
  prior_relationship_id text NOT NULL REFERENCES sw_police.position_reporting_relationship(relationship_id),
  replacement_relationship_id text NOT NULL UNIQUE REFERENCES sw_police.position_reporting_relationship(relationship_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  source_ref text NOT NULL,
  UNIQUE(reorganisation_id,prior_relationship_id)
);

CREATE FUNCTION sw_police.reject_reorganisation_item_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp05$
BEGIN
  RAISE EXCEPTION '% is append-only; record a new reorganisation item',TG_TABLE_NAME;
END
$bp05$;

CREATE TRIGGER organisation_reorganisation_item_immutable
BEFORE UPDATE OR DELETE ON sw_police.organisation_reorganisation_item
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();
CREATE TRIGGER reorganisation_component_parent_change_immutable
BEFORE UPDATE OR DELETE ON sw_police.reorganisation_component_parent_change
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();
CREATE TRIGGER reorganisation_reporting_relationship_change_immutable
BEFORE UPDATE OR DELETE ON sw_police.reorganisation_reporting_relationship_change
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();
CREATE TRIGGER position_reporting_relationship_termination_immutable
BEFORE UPDATE OR DELETE ON sw_police.position_reporting_relationship_termination
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();
CREATE TRIGGER position_reporting_relationship_termination_no_truncate
BEFORE TRUNCATE ON sw_police.position_reporting_relationship_termination
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();
CREATE TRIGGER reorganisation_post_reporting_change_immutable
BEFORE UPDATE OR DELETE ON sw_police.reorganisation_post_reporting_change
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_reorganisation_item_mutation();

REVOKE ALL ON sw_police.organisation_reorganisation_item,
  sw_police.reorganisation_component_parent_change,
  sw_police.reorganisation_reporting_relationship_change,
  sw_police.position_reporting_relationship_termination,
  sw_police.reorganisation_post_reporting_change
FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.organisation_reorganisation_item,
  sw_police.reorganisation_component_parent_change,
  sw_police.reorganisation_reporting_relationship_change,
  sw_police.position_reporting_relationship_termination,
  sw_police.reorganisation_post_reporting_change
TO sw_game_readonly;

CREATE OR REPLACE FUNCTION sw_police.position_reporting_at_tick(p_tick bigint)
RETURNS SETOF sw_police.position_reporting_relationship
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path=pg_catalog,sw_police
AS $bp05$
  SELECT r.* FROM sw_police.position_reporting_relationship r
  WHERE p_tick>=0 AND r.effective_from_tick<=p_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_tick)
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.position_reporting_relationship_termination t
      WHERE t.relationship_id=r.relationship_id AND t.effective_tick<=p_tick
    )
  ORDER BY r.relationship_id
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.reject_post_reporting_conflict()
RETURNS trigger LANGUAGE plpgsql
AS $bp05$
DECLARE v_cycle boolean;
BEGIN
  IF NEW.relationship_type='direct_line_management' THEN
    WITH RECURSIVE chain(post_id,path,cycle_found) AS (
      SELECT NEW.supervisor_post_id,ARRAY[NEW.supervisor_post_id]::text[],false
      UNION ALL
      SELECT r.supervisor_post_id,c.path||r.supervisor_post_id,
             r.supervisor_post_id=NEW.subordinate_post_id
      FROM chain c
      JOIN sw_police.position_reporting_relationship r
        ON r.subordinate_post_id=c.post_id
       AND r.relationship_type='direct_line_management'
       AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
       AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
       AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
       AND NOT EXISTS (
         SELECT 1 FROM sw_police.position_reporting_relationship_termination t
         WHERE t.relationship_id=r.relationship_id AND t.effective_tick<=NEW.effective_from_tick
       )
      WHERE NOT c.cycle_found AND NOT r.supervisor_post_id=ANY(c.path)
    )
    SELECT coalesce(bool_or(cycle_found OR post_id=NEW.subordinate_post_id),false)
      INTO v_cycle FROM chain;
    IF v_cycle THEN RAISE EXCEPTION 'post reporting relationship would create a circular line-management chain'; END IF;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.position_reporting_relationship r
    WHERE r.subordinate_post_id=NEW.subordinate_post_id
      AND r.relationship_type=NEW.relationship_type
      AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.position_reporting_relationship_termination t
        WHERE t.relationship_id=r.relationship_id AND t.effective_tick<=NEW.effective_from_tick
      )
  ) THEN RAISE EXCEPTION 'overlapping post reporting relationship is not permitted'; END IF;
  RETURN NEW;
END
$bp05$;

GRANT EXECUTE ON FUNCTION sw_police.position_reporting_at_tick(bigint) TO sw_game_readonly,sw_game_command;


CREATE EXTENSION IF NOT EXISTS pgcrypto;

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
SET search_path=pg_catalog,sw_police,sw_runtime,sw_governance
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
  v_component record;
  v_prior_component record;
  v_prior_relationship record;
  v_prior_post_relationship record;
  v_component_seen text[];
  v_relationship_seen text[];
  v_post_relationship_seen text[];
  v_item_sequence integer:=0;
  v_result_component_version integer;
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
     OR jsonb_typeof(coalesce(p_manifest->'functions','[]'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_manifest->'component_parents','[]'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_manifest->'reporting_relationships','[]'::jsonb))<>'array'
     OR jsonb_typeof(coalesce(p_manifest->'post_reporting_relationships','[]'::jsonb))<>'array' THEN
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
     +jsonb_array_length(coalesce(p_manifest->'functions','[]'::jsonb))
     +jsonb_array_length(coalesce(p_manifest->'component_parents','[]'::jsonb))
     +jsonb_array_length(coalesce(p_manifest->'reporting_relationships','[]'::jsonb))
     +jsonb_array_length(coalesce(p_manifest->'post_reporting_relationships','[]'::jsonb))=0 THEN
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

  -- Validate component-parent transfers against the historical component snapshot.
  v_component_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'component_parents','[]'::jsonb))
      AS x(component_id text,from_parent_component_id text,to_parent_component_id text)
  LOOP
    IF v_item.component_id IS NULL OR v_item.to_parent_component_id IS NULL
       OR v_item.component_id=ANY(v_component_seen)
       OR v_item.component_id=v_item.to_parent_component_id THEN
      RAISE EXCEPTION 'component-parent changes must be unique, complete and non-self-referential';
    END IF;
    v_component_seen:=array_append(v_component_seen,v_item.component_id);
    SELECT * INTO v_prior_component
    FROM sw_police.organisation_component_at_tick(p_effective_tick)
    WHERE component_id=v_item.component_id;
    IF NOT FOUND OR v_prior_component.activation_status<>'active'
       OR v_prior_component.parent_component_id IS DISTINCT FROM v_item.from_parent_component_id THEN
      RAISE EXCEPTION 'component % is inactive, missing or has a stale expected parent',v_item.component_id;
    END IF;
    IF v_prior_component.parent_component_id IS NULL THEN
      RAISE EXCEPTION 'the police-service root cannot be reparented';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick) p
      WHERE p.component_id=v_item.to_parent_component_id AND p.activation_status='active'
    ) THEN RAISE EXCEPTION 'new parent component must exist and be active'; END IF;
    IF (SELECT count(*) FROM sw_police.organisation_reporting_at_tick(p_effective_tick) r
        WHERE r.from_component_id=v_item.component_id
          AND r.relationship_type IN ('administrative','command'))<>1 THEN
      RAISE EXCEPTION 'component % must have exactly one active parent reporting link before reparenting',v_item.component_id;
    END IF;
  END LOOP;

  -- Validate the complete proposed component-parent graph, not isolated moves.
  IF EXISTS (
    WITH RECURSIVE edges AS (
      SELECT c.component_id,
        coalesce((SELECT x.to_parent_component_id
          FROM jsonb_to_recordset(coalesce(p_manifest->'component_parents','[]'::jsonb))
            AS x(component_id text,from_parent_component_id text,to_parent_component_id text)
          WHERE x.component_id=c.component_id),c.parent_component_id) AS parent_component_id
      FROM sw_police.organisation_component_at_tick(p_effective_tick) c
    ), walk(start_id,node_id,path,cycle_found) AS (
      SELECT e.component_id,e.parent_component_id,
        ARRAY[e.component_id,e.parent_component_id]::text[],
        e.component_id=e.parent_component_id
      FROM edges e WHERE e.parent_component_id IS NOT NULL
      UNION ALL
      SELECT w.start_id,e.parent_component_id,w.path||e.parent_component_id,
        e.parent_component_id=ANY(w.path)
      FROM walk w JOIN edges e ON e.component_id=w.node_id
      WHERE NOT w.cycle_found AND e.parent_component_id IS NOT NULL
    )
    SELECT 1 FROM walk WHERE cycle_found
  ) THEN RAISE EXCEPTION 'proposed component-parent graph contains a hierarchy cycle'; END IF;

  -- Validate explicit component-to-component reporting-link replacements.
  v_relationship_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'reporting_relationships','[]'::jsonb))
      AS x(prior_relationship_id text,replacement_relationship_id text,
           from_component_id text,to_component_id text,relationship_type text,relationship_scope text)
  LOOP
    IF v_item.prior_relationship_id IS NULL OR v_item.replacement_relationship_id IS NULL
       OR v_item.from_component_id IS NULL OR v_item.to_component_id IS NULL
       OR v_item.relationship_type IS NULL OR v_item.relationship_scope IS NULL
       OR v_item.prior_relationship_id=ANY(v_relationship_seen)
       OR v_item.from_component_id=v_item.to_component_id THEN
      RAISE EXCEPTION 'component reporting replacements must be complete, unique and non-self-referential';
    END IF;
    v_relationship_seen:=array_append(v_relationship_seen,v_item.prior_relationship_id);
    SELECT r.* INTO v_prior_relationship
    FROM sw_police.organisation_reporting_at_tick(p_effective_tick) r
    WHERE r.relationship_id=v_item.prior_relationship_id;
    IF NOT FOUND OR v_prior_relationship.from_component_id<>v_item.from_component_id
       OR EXISTS (SELECT 1 FROM sw_police.reporting_relationship
                  WHERE relationship_id=v_item.replacement_relationship_id) THEN
      RAISE EXCEPTION 'component reporting replacement has a stale prior link or reused replacement identity';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
                   WHERE component_id=v_item.from_component_id AND activation_status='active')
       OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
                   WHERE component_id=v_item.to_component_id AND activation_status='active') THEN
      RAISE EXCEPTION 'component reporting endpoints must be active';
    END IF;
    IF v_item.relationship_type NOT IN ('administrative','command','operational','functional_support',
      'direct_line_management','operational_command','professional_supervision','administrative_support',
      'functional_coordination','temporary_attachment','incident_command','acting_succession','independent_oversight')
      OR v_item.relationship_scope NOT IN ('SALTWATER_CITY_STATE','SERVICE_WIDE','COMPONENT','INCIDENT','TASK') THEN
      RAISE EXCEPTION 'component reporting relationship type or scope is invalid';
    END IF;
  END LOOP;

  -- Validate post-to-post reporting replacements against stable post identities.
  v_post_relationship_seen:=ARRAY[]::text[];
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'post_reporting_relationships','[]'::jsonb))
      AS x(prior_relationship_id text,replacement_relationship_id text,
           subordinate_post_id text,supervisor_post_id text,relationship_type text,relationship_scope text)
  LOOP
    IF v_item.prior_relationship_id IS NULL OR v_item.replacement_relationship_id IS NULL
       OR v_item.subordinate_post_id IS NULL OR v_item.supervisor_post_id IS NULL
       OR v_item.relationship_type IS NULL OR v_item.relationship_scope IS NULL
       OR v_item.prior_relationship_id=ANY(v_post_relationship_seen)
       OR v_item.subordinate_post_id=v_item.supervisor_post_id THEN
      RAISE EXCEPTION 'post reporting replacements must be complete, unique and non-self-referential';
    END IF;
    v_post_relationship_seen:=array_append(v_post_relationship_seen,v_item.prior_relationship_id);
    SELECT r.* INTO v_prior_post_relationship
    FROM sw_police.position_reporting_at_tick(p_effective_tick) r
    WHERE r.relationship_id=v_item.prior_relationship_id;
    IF NOT FOUND OR v_prior_post_relationship.subordinate_post_id<>v_item.subordinate_post_id
       OR EXISTS (SELECT 1 FROM sw_police.position_reporting_relationship
                  WHERE relationship_id=v_item.replacement_relationship_id) THEN
      RAISE EXCEPTION 'post reporting replacement has a stale prior link or reused replacement identity';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM sw_police.authorised_post WHERE post_id=v_item.subordinate_post_id AND post_status<>'abolished')
       OR NOT EXISTS (SELECT 1 FROM sw_police.authorised_post WHERE post_id=v_item.supervisor_post_id AND post_status<>'abolished') THEN
      RAISE EXCEPTION 'post reporting endpoints must be existing, non-abolished posts';
    END IF;
    IF v_item.relationship_type NOT IN ('direct_line_management','professional_supervision','administrative_support',
      'operational_command','functional_coordination','temporary_attachment','incident_command','acting_succession','independent_oversight')
      OR v_item.relationship_scope NOT IN ('SALTWATER_CITY_STATE','SERVICE_WIDE','COMPONENT','INCIDENT','TASK') THEN
      RAISE EXCEPTION 'post reporting relationship type or scope is invalid';
    END IF;
  END LOOP;

  SELECT coalesce(max(version_no),0)+1 INTO v_structure_version_no
  FROM sw_police.structure_version;
  v_structure_version_id:='SWPS-ORG-V'||v_structure_version_no;
  v_manifest_hash:=encode(public.digest(convert_to(p_manifest::text,'UTF8'),'sha256'),'hex');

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

  -- Apply component parent changes as new immutable component versions and reporting links.
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'component_parents','[]'::jsonb))
      AS x(component_id text,from_parent_component_id text,to_parent_component_id text)
  LOOP
    SELECT * INTO v_prior_component
    FROM sw_police.organisation_component_at_tick(p_effective_tick)
    WHERE component_id=v_item.component_id;
    v_result_component_version:=v_prior_component.version_no+1;
    INSERT INTO sw_police.organisation_component_version(
      component_id,version_no,structure_version_id,parent_component_id,
      official_name,abbreviation,mission,functional_remit,geographic_scope,
      activation_status,effective_from_tick,source_ref
    ) VALUES (
      v_item.component_id,v_result_component_version,v_structure_version_id,
      v_item.to_parent_component_id,v_prior_component.official_name,
      v_prior_component.abbreviation,v_prior_component.mission,
      v_prior_component.functional_remit,v_prior_component.geographic_scope,
      v_prior_component.activation_status,p_effective_tick,p_source_ref
    );
    INSERT INTO sw_police.reorganisation_component_parent_change(
      reorganisation_id,component_id,from_parent_component_id,to_parent_component_id,
      prior_component_version,resulting_component_version,effective_tick,source_ref
    ) VALUES (
      p_reorganisation_id,v_item.component_id,v_item.from_parent_component_id,
      v_item.to_parent_component_id,v_prior_component.version_no,
      v_result_component_version,p_effective_tick,p_source_ref
    );
    SELECT r.* INTO v_prior_relationship
    FROM sw_police.organisation_reporting_at_tick(p_effective_tick) r
    WHERE r.from_component_id=v_item.component_id
      AND r.to_component_id=v_item.from_parent_component_id
      AND r.relationship_type IN ('administrative','command')
    ORDER BY r.effective_from_tick DESC,r.relationship_id LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'component % has no active parent reporting link to terminate',v_item.component_id; END IF;
    INSERT INTO sw_police.reporting_relationship_termination(
      relationship_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
    ) VALUES (
      v_prior_relationship.relationship_id,p_effective_tick,p_actor_ref,p_governance_decision_id,
      'Superseded by coordinated reorganisation: '||p_reason,p_source_ref,
      p_idempotency_key||':parent-end:'||v_item.component_id
    );
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,
      effective_from_tick,source_ref,supersedes_relationship_id,effective_to_tick,
      relationship_scope,authority_ref,actor_ref,reason
    ) VALUES (
      p_reorganisation_id||':PARENT:'||v_item.component_id,
      v_item.component_id,v_item.to_parent_component_id,
      CASE WHEN (SELECT component_type FROM sw_police.organisation_component
                 WHERE component_id=v_item.component_id)='command' THEN 'command' ELSE 'administrative' END,
      p_effective_tick,p_source_ref,v_prior_relationship.relationship_id,NULL,
      'SALTWATER_CITY_STATE',p_governance_decision_id,p_actor_ref,p_reason
    );
    v_item_sequence:=v_item_sequence+1;
    INSERT INTO sw_police.organisation_reorganisation_item(
      reorganisation_id,item_sequence,item_type,source_item_id,replacement_item_id,effective_tick,item_payload
    ) VALUES (p_reorganisation_id,v_item_sequence,'component_parent',v_item.component_id,
      p_reorganisation_id||':PARENT:'||v_item.component_id,p_effective_tick,
      jsonb_build_object('from_parent',v_item.from_parent_component_id,'to_parent',v_item.to_parent_component_id,
                         'prior_component_version',v_prior_component.version_no,
                         'resulting_component_version',v_result_component_version));
  END LOOP;

  -- Replace explicit component reporting links; termination is the historical end marker.
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'reporting_relationships','[]'::jsonb))
      AS x(prior_relationship_id text,replacement_relationship_id text,
           from_component_id text,to_component_id text,relationship_type text,relationship_scope text)
  LOOP
    INSERT INTO sw_police.reporting_relationship_termination(
      relationship_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
    ) VALUES (v_item.prior_relationship_id,p_effective_tick,p_actor_ref,p_governance_decision_id,
      'Superseded by coordinated reorganisation: '||p_reason,p_source_ref,
      p_idempotency_key||':report-end:'||v_item.prior_relationship_id);
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,effective_from_tick,
      source_ref,supersedes_relationship_id,effective_to_tick,relationship_scope,authority_ref,actor_ref,reason
    ) VALUES (
      v_item.replacement_relationship_id,v_item.from_component_id,v_item.to_component_id,
      v_item.relationship_type,p_effective_tick,p_source_ref,v_item.prior_relationship_id,
      NULL,v_item.relationship_scope,p_governance_decision_id,p_actor_ref,p_reason
    );
    INSERT INTO sw_police.reorganisation_reporting_relationship_change(
      reorganisation_id,prior_relationship_id,replacement_relationship_id,effective_tick,source_ref
    ) VALUES (p_reorganisation_id,v_item.prior_relationship_id,v_item.replacement_relationship_id,
      p_effective_tick,p_source_ref);
    v_item_sequence:=v_item_sequence+1;
    INSERT INTO sw_police.organisation_reorganisation_item(
      reorganisation_id,item_sequence,item_type,source_item_id,replacement_item_id,effective_tick,item_payload
    ) VALUES (p_reorganisation_id,v_item_sequence,'component_reporting',v_item.prior_relationship_id,
      v_item.replacement_relationship_id,p_effective_tick,
      jsonb_build_object('from_component_id',v_item.from_component_id,'to_component_id',v_item.to_component_id,
                         'relationship_type',v_item.relationship_type,'relationship_scope',v_item.relationship_scope));
  END LOOP;

  -- Replace post-to-post reporting links without changing either authorised post identity.
  FOR v_item IN
    SELECT * FROM jsonb_to_recordset(coalesce(p_manifest->'post_reporting_relationships','[]'::jsonb))
      AS x(prior_relationship_id text,replacement_relationship_id text,
           subordinate_post_id text,supervisor_post_id text,relationship_type text,relationship_scope text)
  LOOP
    INSERT INTO sw_police.position_reporting_relationship_termination(
      relationship_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
    ) VALUES (v_item.prior_relationship_id,p_effective_tick,p_actor_ref,p_governance_decision_id,
      'Superseded by coordinated reorganisation: '||p_reason,p_source_ref,
      p_idempotency_key||':post-report-end:'||v_item.prior_relationship_id);
    INSERT INTO sw_police.position_reporting_relationship(
      relationship_id,subordinate_post_id,supervisor_post_id,relationship_type,effective_from_tick,
      effective_to_tick,relationship_scope,authority_ref,actor_ref,reason,source_ref
    ) VALUES (
      v_item.replacement_relationship_id,v_item.subordinate_post_id,v_item.supervisor_post_id,
      v_item.relationship_type,p_effective_tick,NULL,v_item.relationship_scope,
      p_governance_decision_id,p_actor_ref,p_reason,p_source_ref
    );
    INSERT INTO sw_police.reorganisation_post_reporting_change(
      reorganisation_id,prior_relationship_id,replacement_relationship_id,effective_tick,source_ref
    ) VALUES (p_reorganisation_id,v_item.prior_relationship_id,v_item.replacement_relationship_id,
      p_effective_tick,p_source_ref);
    v_item_sequence:=v_item_sequence+1;
    INSERT INTO sw_police.organisation_reorganisation_item(
      reorganisation_id,item_sequence,item_type,source_item_id,replacement_item_id,effective_tick,item_payload
    ) VALUES (p_reorganisation_id,v_item_sequence,'post_reporting',v_item.prior_relationship_id,
      v_item.replacement_relationship_id,p_effective_tick,
      jsonb_build_object('subordinate_post_id',v_item.subordinate_post_id,'supervisor_post_id',v_item.supervisor_post_id,
                         'relationship_type',v_item.relationship_type,'relationship_scope',v_item.relationship_scope));
  END LOOP;

  -- Record the original ownership/function manifest items in the common ordered batch ledger.
  FOR v_item IN
    SELECT 'position_owner'::text AS item_type,x.position_id AS source_id,NULL::text AS replacement_id,to_jsonb(x) AS payload
    FROM jsonb_to_recordset(coalesce(p_manifest->'positions','[]'::jsonb))
      AS x(position_id text,from_component_id text,to_component_id text)
    UNION ALL
    SELECT 'authorised_post_owner',x.post_id,NULL,to_jsonb(x)
    FROM jsonb_to_recordset(coalesce(p_manifest->'posts','[]'::jsonb))
      AS x(post_id text,from_component_id text,to_component_id text)
    UNION ALL
    SELECT 'function_coverage',x.prior_coverage_id,x.replacement_coverage_id,to_jsonb(x)
    FROM jsonb_to_recordset(coalesce(p_manifest->'functions','[]'::jsonb))
      AS x(prior_coverage_id text,replacement_coverage_id text,
           accountable_owner_component_id text,operational_performer_component_id text,
           supervisor_component_id text)
  LOOP
    v_item_sequence:=v_item_sequence+1;
    INSERT INTO sw_police.organisation_reorganisation_item(
      reorganisation_id,item_sequence,item_type,source_item_id,replacement_item_id,effective_tick,item_payload
    ) VALUES (p_reorganisation_id,v_item_sequence,v_item.item_type,v_item.source_id,
      v_item.replacement_id,p_effective_tick,v_item.payload);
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

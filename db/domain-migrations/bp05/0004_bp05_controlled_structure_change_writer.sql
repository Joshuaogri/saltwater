-- BP05 controlled, append-only component changes and effective reporting links.
-- Structural changes are single-component commands. Reparent/suspend/close are
-- deliberately blocked while live child components, positions, posts or critical
-- function ownership require a separate migration plan.
BEGIN;

ALTER TABLE sw_police.structure_change_event
  ADD COLUMN idempotency_key text,
  ADD COLUMN request_payload jsonb;
CREATE UNIQUE INDEX structure_change_event_idempotency_uq
  ON sw_police.structure_change_event(idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE TABLE sw_police.reporting_relationship_termination (
  relationship_termination_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  relationship_id text NOT NULL UNIQUE
    REFERENCES sw_police.reporting_relationship(relationship_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_ref text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(length(trim(actor_ref))>0 AND length(trim(authority_ref))>0
    AND length(trim(reason))>0 AND length(trim(source_ref))>0)
);
CREATE TRIGGER reporting_relationship_termination_immutable
BEFORE UPDATE OR DELETE ON sw_police.reporting_relationship_termination
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_structure_change_mutation();
CREATE TRIGGER reporting_relationship_termination_no_truncate
BEFORE TRUNCATE ON sw_police.reporting_relationship_termination
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_structure_change_mutation();

CREATE OR REPLACE FUNCTION sw_police.organisation_reporting_at_tick(p_tick bigint)
RETURNS SETOF sw_police.reporting_relationship
LANGUAGE sql STABLE
AS $bp05$
  SELECT r.*
  FROM sw_police.reporting_relationship r
  WHERE p_tick>=0
    AND r.effective_from_tick<=p_tick
    AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=p_tick)
    AND NOT EXISTS (
      SELECT 1 FROM sw_police.reporting_relationship_termination t
      WHERE t.relationship_id=r.relationship_id
        AND t.effective_tick<=p_tick
    )
  ORDER BY r.relationship_id
$bp05$;

CREATE OR REPLACE FUNCTION sw_police.reject_reporting_relationship_conflict()
RETURNS trigger
LANGUAGE plpgsql
AS $bp05$
DECLARE
  v_cycle boolean;
BEGIN
  IF NEW.relationship_type IN ('administrative','command','direct_line_management') THEN
    WITH RECURSIVE ancestors(component_id,path,cycle_found) AS (
      SELECT NEW.to_component_id,ARRAY[NEW.to_component_id]::text[],false
      UNION ALL
      SELECT r.to_component_id,a.path||r.to_component_id,
             r.to_component_id=NEW.from_component_id
      FROM ancestors a
      JOIN sw_police.reporting_relationship r
        ON r.from_component_id=a.component_id
       AND r.relationship_type IN ('administrative','command','direct_line_management')
       AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
       AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
       AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
       AND NOT EXISTS (
         SELECT 1 FROM sw_police.reporting_relationship_termination t
         WHERE t.relationship_id=r.relationship_id
           AND t.effective_tick<=NEW.effective_from_tick
       )
      WHERE NOT a.cycle_found
        AND NOT r.to_component_id=ANY(a.path)
    )
    SELECT coalesce(bool_or(cycle_found OR component_id=NEW.from_component_id),false)
      INTO v_cycle FROM ancestors;
    IF v_cycle THEN
      RAISE EXCEPTION 'reporting relationship would create a circular command hierarchy';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_police.reporting_relationship r
    WHERE r.from_component_id=NEW.from_component_id
      AND r.to_component_id=NEW.to_component_id
      AND r.relationship_type=NEW.relationship_type
      AND (TG_OP<>'UPDATE' OR r.relationship_id<>NEW.relationship_id)
      AND r.effective_from_tick<=coalesce(NEW.effective_to_tick,9223372036854775807)
      AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=NEW.effective_from_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.reporting_relationship_termination t
        WHERE t.relationship_id=r.relationship_id
          AND t.effective_tick<=NEW.effective_from_tick
      )
  ) THEN
    RAISE EXCEPTION 'overlapping duplicate reporting relationship is not permitted';
  END IF;
  RETURN NEW;
END
$bp05$;

CREATE FUNCTION sw_police.apply_organisation_component_change(
  p_component_id text,
  p_change_kind text,
  p_effective_tick bigint,
  p_new_parent_component_id text,
  p_new_official_name text,
  p_new_abbreviation text,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_impact_manifest jsonb,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
AS $bp05$
DECLARE
  v_current record;
  v_parent record;
  v_version_no integer;
  v_structure_version_id text;
  v_result_version integer;
  v_event_id bigint;
  v_old_relationship record;
  v_new_parent text;
  v_new_name text;
  v_new_abbreviation text;
  v_new_status text;
  v_payload jsonb;
  v_existing sw_police.structure_change_event%ROWTYPE;
  v_cycle boolean;
BEGIN
  IF p_change_kind NOT IN
     ('component_renamed','component_reparented','component_suspended',
      'component_reactivated','component_closed') THEN
    RAISE EXCEPTION 'unsupported single-component change kind %',p_change_kind;
  END IF;
  IF p_effective_tick<0 OR length(trim(coalesce(p_actor_ref,'')))=0
     OR length(trim(coalesce(p_authority_ref,'')))=0
     OR length(trim(coalesce(p_reason,'')))=0
     OR length(trim(coalesce(p_source_ref,'')))=0
     OR length(trim(coalesce(p_idempotency_key,'')))<8 THEN
    RAISE EXCEPTION 'effective tick, actor, authority, reason, source and idempotency key are required';
  END IF;
  IF jsonb_typeof(p_impact_manifest)<>'object'
     OR p_impact_manifest->>'open_cases_preserved' IS DISTINCT FROM 'true'
     OR p_impact_manifest->>'assignments_preserved' IS DISTINCT FROM 'true'
     OR p_impact_manifest->>'resources_preserved' IS DISTINCT FROM 'true'
     OR p_impact_manifest->>'historical_records_preserved' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'impact manifest must explicitly confirm preservation of cases, assignments, resources and historical records';
  END IF;

  v_payload:=jsonb_build_object(
    'component_id',p_component_id,'change_kind',p_change_kind,
    'effective_tick',p_effective_tick,'new_parent',p_new_parent_component_id,
    'new_name',p_new_official_name,'new_abbreviation',p_new_abbreviation,
    'actor_ref',p_actor_ref,'authority_ref',p_authority_ref,'reason',p_reason,
    'impact_manifest',p_impact_manifest,'source_ref',p_source_ref
  );
  PERFORM pg_advisory_xact_lock(hashtextextended('SWPS-STRUCTURE-CHANGE',0));
  SELECT * INTO v_existing FROM sw_police.structure_change_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.request_payload IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'structure-change idempotency key was reused with different request content';
    END IF;
    RETURN v_existing.structure_change_event_id;
  END IF;

  SELECT * INTO v_current
  FROM sw_police.organisation_component_at_tick(p_effective_tick)
  WHERE component_id=p_component_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'component % does not exist at tick %',p_component_id,p_effective_tick;
  END IF;
  IF p_effective_tick<=v_current.effective_from_tick THEN
    RAISE EXCEPTION 'component changes must be effective after its current version';
  END IF;
  IF p_effective_tick<(SELECT coalesce(max(effective_tick),0) FROM sw_police.structure_version) THEN
    RAISE EXCEPTION 'structure changes cannot be backdated before an existing structure version';
  END IF;

  v_new_parent:=v_current.parent_component_id;
  v_new_name:=v_current.official_name;
  v_new_abbreviation:=v_current.abbreviation;
  v_new_status:=v_current.activation_status;

  IF p_change_kind='component_renamed' THEN
    IF length(trim(coalesce(p_new_official_name,'')))=0
       OR length(trim(coalesce(p_new_abbreviation,'')))=0 THEN
      RAISE EXCEPTION 'rename requires a non-empty official name and abbreviation';
    END IF;
    v_new_name:=trim(p_new_official_name);
    v_new_abbreviation:=trim(p_new_abbreviation);
  ELSIF p_change_kind='component_reparented' THEN
    IF v_current.activation_status<>'active' THEN
      RAISE EXCEPTION 'only an active component can be reparented';
    END IF;
    IF p_new_parent_component_id IS NULL OR p_new_parent_component_id=p_component_id
       OR p_new_parent_component_id=v_current.parent_component_id THEN
      RAISE EXCEPTION 'reparent requires a different, non-self parent component';
    END IF;
    IF EXISTS (SELECT 1 FROM sw_police.authorised_post WHERE component_id=p_component_id)
       OR EXISTS (SELECT 1 FROM sw_police.position_definition WHERE component_id=p_component_id)
       OR EXISTS (
         SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
         WHERE parent_component_id=p_component_id AND activation_status='active'
       ) THEN
      RAISE EXCEPTION 'reparenting requires a leaf component with no posts, positions or active child components; migrate those relationships first';
    END IF;
    SELECT * INTO v_parent
    FROM sw_police.organisation_component_at_tick(p_effective_tick)
    WHERE component_id=p_new_parent_component_id AND activation_status='active';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'new parent must be an active component at the change tick';
    END IF;
    WITH RECURSIVE ancestors(component_id,parent_component_id,path) AS (
      SELECT c.component_id,c.parent_component_id,ARRAY[c.component_id]::text[]
      FROM sw_police.organisation_component_at_tick(p_effective_tick) c
      WHERE c.component_id=p_new_parent_component_id
      UNION ALL
      SELECT p.component_id,p.parent_component_id,a.path||p.component_id
      FROM ancestors a
      JOIN sw_police.organisation_component_at_tick(p_effective_tick) p
        ON p.component_id=a.parent_component_id
      WHERE NOT p.component_id=ANY(a.path)
    )
    SELECT EXISTS(SELECT 1 FROM ancestors WHERE component_id=p_component_id)
      INTO v_cycle;
    IF v_cycle THEN RAISE EXCEPTION 'reparenting would create an organisational hierarchy cycle'; END IF;
    v_new_parent:=p_new_parent_component_id;
  ELSIF p_change_kind='component_suspended' THEN
    IF v_current.activation_status<>'active' THEN
      RAISE EXCEPTION 'only an active component can be suspended';
    END IF;
    IF EXISTS (
      SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
      WHERE parent_component_id=p_component_id AND activation_status='active'
    ) OR EXISTS (
      SELECT 1 FROM sw_police.authorised_post WHERE component_id=p_component_id AND post_status<>'abolished'
    ) OR EXISTS (
      SELECT 1 FROM sw_police.police_function_coverage c
      JOIN sw_police.police_function_definition f USING(function_code)
      WHERE f.critical
        AND (c.accountable_owner_component_id=p_component_id
          OR c.operational_performer_component_id=p_component_id
          OR c.supervisor_component_id=p_component_id)
        AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick)
    ) THEN
      RAISE EXCEPTION 'suspend child components, resolve authorised posts and transfer critical function responsibilities before suspending this component';
    END IF;
    v_new_status:='suspended';
  ELSIF p_change_kind='component_reactivated' THEN
    IF v_current.activation_status<>'suspended' THEN
      RAISE EXCEPTION 'only a suspended component can be reactivated';
    END IF;
    IF v_current.parent_component_id IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
         WHERE component_id=v_current.parent_component_id AND activation_status='active'
       ) THEN
      RAISE EXCEPTION 'component cannot reactivate while its parent is not active';
    END IF;
    v_new_status:='active';
  ELSIF p_change_kind='component_closed' THEN
    IF v_current.activation_status='closed' THEN
      RAISE EXCEPTION 'component is already closed';
    END IF;
    IF EXISTS (
      SELECT 1 FROM sw_police.organisation_component_at_tick(p_effective_tick)
      WHERE parent_component_id=p_component_id AND activation_status='active'
    ) OR EXISTS (
      SELECT 1 FROM sw_police.authorised_post WHERE component_id=p_component_id AND post_status<>'abolished'
    ) OR EXISTS (
      SELECT 1 FROM sw_police.position_definition WHERE component_id=p_component_id
    ) OR EXISTS (
      SELECT 1 FROM sw_police.police_function_coverage c
      JOIN sw_police.police_function_definition f USING(function_code)
      WHERE f.critical
        AND (c.accountable_owner_component_id=p_component_id
          OR c.operational_performer_component_id=p_component_id
          OR c.supervisor_component_id=p_component_id)
        AND (c.effective_to_tick IS NULL OR c.effective_to_tick>=p_effective_tick)
    ) THEN
      RAISE EXCEPTION 'close requires all child components, posts, positions and critical function responsibilities to be transferred first';
    END IF;
    v_new_status:='closed';
  END IF;

  SELECT coalesce(max(version_no),0)+1 INTO v_version_no
  FROM sw_police.structure_version;
  v_structure_version_id:='SWPS-ORG-V'||v_version_no;
  INSERT INTO sw_police.structure_version(
    structure_version_id,version_no,effective_tick,change_reason,source_ref
  ) VALUES (
    v_structure_version_id,v_version_no,p_effective_tick,p_reason,p_source_ref
  );

  SELECT coalesce(max(version_no),0)+1 INTO v_result_version
  FROM sw_police.organisation_component_version
  WHERE component_id=p_component_id;
  INSERT INTO sw_police.organisation_component_version(
    component_id,version_no,structure_version_id,parent_component_id,
    official_name,abbreviation,mission,functional_remit,geographic_scope,
    activation_status,effective_from_tick,source_ref
  ) VALUES (
    p_component_id,v_result_version,v_structure_version_id,v_new_parent,
    v_new_name,v_new_abbreviation,v_current.mission,v_current.functional_remit,
    v_current.geographic_scope,v_new_status,p_effective_tick,p_source_ref
  );

  IF p_change_kind IN ('component_reparented','component_closed') THEN
    FOR v_old_relationship IN
      SELECT r.relationship_id
      FROM sw_police.reporting_relationship r
      WHERE r.from_component_id=p_component_id
        AND r.relationship_type IN ('administrative','command')
        AND r.effective_from_tick<=p_effective_tick
        AND NOT EXISTS (
          SELECT 1 FROM sw_police.reporting_relationship_termination t
          WHERE t.relationship_id=r.relationship_id
            AND t.effective_tick<=p_effective_tick
        )
    LOOP
      INSERT INTO sw_police.reporting_relationship_termination(
        relationship_id,effective_tick,actor_ref,authority_ref,reason,source_ref,idempotency_key
      ) VALUES (
        v_old_relationship.relationship_id,p_effective_tick,p_actor_ref,p_authority_ref,
        'Superseded by controlled component change: '||p_reason,p_source_ref,
        p_idempotency_key||':end:'||v_old_relationship.relationship_id
      );
    END LOOP;
  END IF;

  IF p_change_kind='component_reparented' THEN
    INSERT INTO sw_police.reporting_relationship(
      relationship_id,from_component_id,to_component_id,relationship_type,
      effective_from_tick,source_ref,supersedes_relationship_id,
      effective_to_tick,relationship_scope,authority_ref,actor_ref,reason
    ) VALUES (
      'SWPS-REL-CHG-'||v_structure_version_id,p_component_id,v_new_parent,
      CASE WHEN (SELECT component_type FROM sw_police.organisation_component
                 WHERE component_id=p_component_id)='command' THEN 'command' ELSE 'administrative' END,
      p_effective_tick,p_source_ref,
      (SELECT r.relationship_id FROM sw_police.reporting_relationship r
       WHERE r.from_component_id=p_component_id
         AND r.relationship_type IN ('administrative','command')
         AND EXISTS (
           SELECT 1 FROM sw_police.reporting_relationship_termination t
           WHERE t.relationship_id=r.relationship_id
             AND t.effective_tick=p_effective_tick
             AND t.idempotency_key=p_idempotency_key||':end:'||r.relationship_id
         )
       ORDER BY r.effective_from_tick DESC LIMIT 1),
      NULL,'SALTWATER_CITY_STATE',p_authority_ref,p_actor_ref,p_reason
    );
  END IF;

  INSERT INTO sw_police.structure_change_event(
    structure_version_id,change_kind,affected_component_id,
    prior_component_version,resulting_component_version,effective_tick,
    actor_ref,authority_ref,reason,impact_manifest,source_ref,
    idempotency_key,request_payload
  ) VALUES (
    v_structure_version_id,p_change_kind,p_component_id,v_current.version_no,
    v_result_version,p_effective_tick,p_actor_ref,p_authority_ref,p_reason,
    p_impact_manifest,p_source_ref,p_idempotency_key,v_payload
  ) RETURNING structure_change_event_id INTO v_event_id;
  RETURN v_event_id;
END
$bp05$;

COMMIT;

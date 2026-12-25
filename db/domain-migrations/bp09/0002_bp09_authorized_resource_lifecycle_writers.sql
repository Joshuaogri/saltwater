-- BP09 lifecycle writers: trusted session, BP30 decision, BP37 tick lock and BP35 event in one transaction.
-- The migration runner owns the outer transaction. No resource records are seeded.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_auth.resource_writer_session_context(uuid,uuid,timestamp with time zone)') IS NULL
     OR to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamp with time zone)') IS NULL
     OR to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_runtime.lock_committed_world_tick(bigint)') IS NULL
     OR to_regclass('sw_core.simulation_event') IS NULL THEN
    RAISE EXCEPTION 'BP09 lifecycle writers require BP30, BP35, BP37 and BP42 owner contracts';
  END IF;
END
$preflight$;

CREATE FUNCTION sw_police.bp09_authorize_mutation(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_action text,
  p_scope_kind text,p_scope_ref text,p_expected_tick bigint
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_auth,sw_governance,sw_runtime
AS $bp09$
DECLARE ctx record; allowed boolean; v_tick bigint;
BEGIN
  v_tick:=sw_runtime.lock_committed_world_tick(p_expected_tick);
  SELECT * INTO ctx FROM sw_auth.resource_writer_session_context(
    p_session_id,p_principal_id,transaction_timestamp()
  );
  IF NOT FOUND OR ctx.principal_kind<>'officer' OR ctx.active_person_id IS NULL THEN
    RAISE EXCEPTION 'BP09 mutation requires an active verified officer session';
  END IF;
  SELECT
    COALESCE(bool_or(g.effect='allow'),false)
      AND NOT COALESCE(bool_or(g.effect='deny'),false)
    INTO allowed
  FROM sw_auth.matching_permission_grants(
    p_session_id,p_action,'police-resources:manage','police_workflow',transaction_timestamp()
  ) g;
  IF NOT COALESCE(allowed,false) THEN
    RAISE EXCEPTION 'BP09 resource-management permission denied';
  END IF;
  IF NOT sw_governance.decision_authorises(
    p_decision_id,'officer:'||ctx.active_person_id::text,p_action,
    p_scope_kind,p_scope_ref,v_tick
  ) THEN
    RAISE EXCEPTION 'BP09 mutation requires an effective approved BP30 decision';
  END IF;
  RETURN 'officer:'||ctx.active_person_id::text;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_emit_event(
  p_event_code text,p_world_tick bigint,p_actor_ref text,p_source_ref text,
  p_idempotency_key text,p_attributes jsonb
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09$
DECLARE v_type smallint; v_id bigint; prior sw_core.simulation_event%ROWTYPE; v_attributes jsonb;
BEGIN
  IF p_idempotency_key IS NULL OR length(btrim(p_idempotency_key)) NOT BETWEEN 1 AND 128
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR jsonb_typeof(p_attributes) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'BP09 event provenance, idempotency and attributes are required';
  END IF;
  SELECT event_type_id INTO STRICT v_type FROM sw_core.event_type WHERE event_code=p_event_code;
  v_attributes:=p_attributes||jsonb_build_object('actor_ref',p_actor_ref);
  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,idempotency_key,subject_kind,source_ref,attributes
  ) VALUES (
    v_type,transaction_timestamp(),p_world_tick,p_idempotency_key,'police_resource',p_source_ref,v_attributes
  ) ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
  RETURNING event_id INTO v_id;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  SELECT * INTO STRICT prior FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key;
  IF prior.event_type_id<>v_type OR prior.world_tick<>p_world_tick
     OR prior.source_ref<>p_source_ref OR prior.attributes<>v_attributes THEN
    RAISE EXCEPTION 'BP09 event idempotency key conflicts with a different event';
  END IF;
  RETURN prior.event_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_register_category(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_category_code text,p_category_name text,p_description text,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09$
DECLARE actor text; prior sw_police.resource_category%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_catalogue',p_category_code,p_expected_tick);
  SELECT * INTO prior FROM sw_police.resource_category WHERE category_code=p_category_code;
  IF FOUND THEN
    IF (prior.category_name,prior.description,prior.source_ref)
       IS DISTINCT FROM (p_category_name,p_description,p_source_ref) THEN
      RAISE EXCEPTION 'BP09 category code already exists with different content';
    END IF;
    RETURN prior.category_code;
  END IF;
  INSERT INTO sw_police.resource_category(category_code,category_name,description,source_ref)
  VALUES(p_category_code,p_category_name,p_description,p_source_ref);
  RETURN p_category_code;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_register_model(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_resource_model_id text,p_model_code text,p_category_code text,p_model_name text,
  p_description text,p_unit_of_measure text,p_serialized boolean,
  p_maintenance_required boolean,p_restricted_use boolean,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09$
DECLARE actor text; prior sw_police.resource_model%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_catalogue',p_resource_model_id,p_expected_tick);
  SELECT * INTO prior FROM sw_police.resource_model WHERE resource_model_id=p_resource_model_id;
  IF FOUND THEN
    IF (prior.model_code,prior.category_code,prior.model_name,prior.description,
        prior.unit_of_measure,prior.serialized,prior.maintenance_required,prior.restricted_use,prior.source_ref)
       IS DISTINCT FROM
       (p_model_code,p_category_code,p_model_name,p_description,p_unit_of_measure,
        p_serialized,p_maintenance_required,p_restricted_use,p_source_ref) THEN
      RAISE EXCEPTION 'BP09 resource model already exists with different content';
    END IF;
    RETURN prior.resource_model_id;
  END IF;
  INSERT INTO sw_police.resource_model(
    resource_model_id,model_code,category_code,model_name,description,unit_of_measure,
    serialized,maintenance_required,restricted_use,source_ref
  ) VALUES (
    p_resource_model_id,p_model_code,p_category_code,p_model_name,p_description,
    p_unit_of_measure,p_serialized,p_maintenance_required,p_restricted_use,p_source_ref
  );
  RETURN p_resource_model_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_set_unit_requirement(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_unit_id text,p_resource_model_id text,p_minimum_quantity integer,
  p_required_for_dispatch boolean,p_source_ref text
) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp09$
DECLARE actor text; prior sw_police.unit_resource_requirement%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','unit_resource_requirement',p_unit_id||':'||p_resource_model_id,p_expected_tick);
  SELECT * INTO prior FROM sw_police.unit_resource_requirement
   WHERE unit_id=p_unit_id AND resource_model_id=p_resource_model_id;
  IF FOUND THEN
    IF (prior.minimum_quantity,prior.required_for_dispatch,prior.source_ref)
       IS DISTINCT FROM (p_minimum_quantity,p_required_for_dispatch,p_source_ref) THEN
      RAISE EXCEPTION 'BP09 unit requirement already exists with different content';
    END IF;
    RETURN p_unit_id||':'||p_resource_model_id;
  END IF;
  INSERT INTO sw_police.unit_resource_requirement(
    unit_id,resource_model_id,minimum_quantity,required_for_dispatch,source_ref
  ) VALUES(p_unit_id,p_resource_model_id,p_minimum_quantity,p_required_for_dispatch,p_source_ref);
  RETURN p_unit_id||':'||p_resource_model_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_register_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_resource_model_id text,p_asset_tag text,p_owner_component_id text,
  p_location_ref text,p_condition_code text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09$
DECLARE actor text; event_id bigint; prior sw_police.resource_asset%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  SELECT * INTO prior FROM sw_police.resource_asset WHERE asset_id=p_asset_id;
  IF FOUND THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=p_asset_id
        AND e.attributes->>'resource_model_id'=p_resource_model_id
        AND e.attributes->>'asset_tag'=p_asset_tag
        AND e.attributes->>'owner_component_id'=p_owner_component_id
        AND e.attributes->>'location_ref'=p_location_ref
        AND e.attributes->>'condition_code'=p_condition_code
        AND e.attributes->>'actor_ref'=actor;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset registration idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_REGISTERED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,jsonb_build_object('asset_id',p_asset_id,'resource_model_id',p_resource_model_id,
      'asset_tag',p_asset_tag,'owner_component_id',p_owner_component_id,'location_ref',p_location_ref,
      'condition_code',p_condition_code,'lifecycle_state','registered','serviceability_state','unknown'));
  INSERT INTO sw_police.resource_asset(
    asset_id,resource_model_id,asset_tag,lifecycle_state,serviceability_state,condition_code,
    owner_component_id,location_ref,acquired_tick,source_ref
  ) VALUES(
    p_asset_id,p_resource_model_id,p_asset_tag,'registered','unknown',p_condition_code,
    p_owner_component_id,p_location_ref,p_expected_tick,p_source_ref
  );
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,resulting_lifecycle_state,resulting_serviceability_state,
    effective_tick,source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'registered','registered','unknown',p_expected_tick,event_id,actor,
    'Initial asset registration',p_source_ref);
  RETURN event_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_change_asset_state(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_lifecycle_state text,p_serviceability_state text,p_reason text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09$
DECLARE actor text; event_id bigint; prior sw_police.resource_asset%ROWTYPE; event_code text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  SELECT * INTO STRICT prior FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE idempotency_key=p_idempotency_key AND source_ref=p_source_ref
        AND world_tick=p_expected_tick AND attributes->>'asset_id'=p_asset_id
        AND attributes->>'resulting_lifecycle_state'=p_lifecycle_state
        AND attributes->>'resulting_serviceability_state'=p_serviceability_state
        AND attributes->>'actor_ref'=actor;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset-state idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  event_code:=CASE WHEN prior.lifecycle_state<>p_lifecycle_state
    THEN 'RESOURCE_ASSET_STATE_CHANGED' ELSE 'RESOURCE_ASSET_STATE_CHANGED' END;
  PERFORM set_config('sw_police.bp09_writer','on',true);
  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,
    jsonb_build_object('asset_id',p_asset_id,'prior_lifecycle_state',prior.lifecycle_state,
      'resulting_lifecycle_state',p_lifecycle_state,'prior_serviceability_state',prior.serviceability_state,
      'resulting_serviceability_state',p_serviceability_state,'reason',p_reason));
  UPDATE sw_police.resource_asset
    SET lifecycle_state=p_lifecycle_state,serviceability_state=p_serviceability_state
    WHERE asset_id=p_asset_id;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'lifecycle_changed',prior.lifecycle_state,p_lifecycle_state,
    prior.serviceability_state,p_serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_allocate_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_allocation_id text,p_asset_id text,p_unit_id text,p_allocation_type text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09$
DECLARE actor text; event_id bigint; asset sw_police.resource_asset%ROWTYPE; prior sw_police.resource_allocation%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_allocation',p_allocation_id,p_expected_tick);
  SELECT * INTO prior FROM sw_police.resource_allocation WHERE allocation_id=p_allocation_id;
  IF FOUND THEN
    IF (prior.asset_id,prior.unit_id,prior.allocation_type,prior.source_ref)
       IS DISTINCT FROM (p_asset_id,p_unit_id,p_allocation_type,p_source_ref) THEN
      RAISE EXCEPTION 'BP09 allocation ID already exists with different content';
    END IF;
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE idempotency_key=p_idempotency_key AND source_ref=p_source_ref
        AND world_tick=p_expected_tick AND attributes->>'allocation_id'=p_allocation_id
        AND attributes->>'asset_id'=p_asset_id AND attributes->>'actor_ref'=actor;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 allocation idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state NOT IN ('registered','available')
     OR asset.serviceability_state<>'serviceable' THEN
    RAISE EXCEPTION 'BP09 only registered/available serviceable assets may be allocated';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ALLOCATION_CREATED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,jsonb_build_object('allocation_id',p_allocation_id,'asset_id',p_asset_id,
      'unit_id',p_unit_id,'allocation_type',p_allocation_type));
  INSERT INTO sw_police.resource_allocation(
    allocation_id,asset_id,unit_id,allocation_type,status,effective_from_tick,source_ref,idempotency_key
  ) VALUES(p_allocation_id,p_asset_id,p_unit_id,p_allocation_type,'active',p_expected_tick,p_source_ref,p_idempotency_key);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset SET lifecycle_state='allocated' WHERE asset_id=p_asset_id;
  INSERT INTO sw_police.resource_allocation_event(
    allocation_id,event_kind,effective_tick,actor_ref,reason,source_ref,source_event_id
  ) VALUES(p_allocation_id,'allocated',p_expected_tick,actor,'Asset allocated to unit',p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'lifecycle_changed',asset.lifecycle_state,'allocated',
    asset.serviceability_state,asset.serviceability_state,p_expected_tick,event_id,actor,
    'Asset allocated to unit',p_source_ref);
  RETURN event_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_release_allocation(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_allocation_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09$
DECLARE actor text; event_id bigint; allocation sw_police.resource_allocation%ROWTYPE; asset sw_police.resource_asset%ROWTYPE;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_allocation',p_allocation_id,p_expected_tick);
  SELECT * INTO STRICT allocation FROM sw_police.resource_allocation WHERE allocation_id=p_allocation_id FOR UPDATE;
  IF allocation.status='released' THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE idempotency_key=p_idempotency_key AND source_ref=p_source_ref
        AND world_tick=p_expected_tick AND attributes->>'allocation_id'=p_allocation_id
        AND attributes->>'asset_id'=allocation.asset_id AND attributes->>'actor_ref'=actor;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 allocation-release idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=allocation.asset_id FOR UPDATE;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ALLOCATION_RELEASED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,jsonb_build_object('allocation_id',p_allocation_id,'asset_id',allocation.asset_id,
      'reason',p_reason));
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_allocation SET status='released',effective_to_tick=p_expected_tick
    WHERE allocation_id=p_allocation_id;
  UPDATE sw_police.resource_asset SET lifecycle_state='available' WHERE asset_id=allocation.asset_id;
  INSERT INTO sw_police.resource_allocation_event(
    allocation_id,event_kind,effective_tick,actor_ref,reason,source_ref,source_event_id
  ) VALUES(p_allocation_id,'released',p_expected_tick,actor,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(allocation.asset_id,'lifecycle_changed',asset.lifecycle_state,'available',
    asset.serviceability_state,asset.serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09$;

CREATE FUNCTION sw_police.bp09_guard_resource_state_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 resource state changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 resource source records cannot be deleted'; END IF;
  RETURN NEW;
END
$guard$;

CREATE TRIGGER resource_asset_writer_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset
FOR EACH ROW EXECUTE FUNCTION sw_police.bp09_guard_resource_state_change();
CREATE TRIGGER resource_allocation_writer_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_allocation
FOR EACH ROW EXECUTE FUNCTION sw_police.bp09_guard_resource_state_change();

-- Writer functions set a transaction-local guard before mutable state changes.
-- Public entry points are SECURITY DEFINER; internal helpers remain private.
REVOKE ALL ON FUNCTION sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint),
  sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb),
  sw_police.bp09_register_category(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_register_model(uuid,uuid,text,bigint,text,text,text,text,text,text,boolean,boolean,boolean,text),
  sw_police.bp09_set_unit_requirement(uuid,uuid,text,bigint,text,text,integer,boolean,text),
  sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text),
  sw_police.bp09_change_asset_state(uuid,uuid,text,bigint,text,text,text,text,text,text),
  sw_police.bp09_allocate_asset(uuid,uuid,text,bigint,text,text,text,text,text,text),
  sw_police.bp09_release_allocation(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_guard_resource_state_change()
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.bp09_register_category(uuid,uuid,text,bigint,text,text,text,text),
  sw_police.bp09_register_model(uuid,uuid,text,bigint,text,text,text,text,text,text,boolean,boolean,boolean,text),
  sw_police.bp09_set_unit_requirement(uuid,uuid,text,bigint,text,text,integer,boolean,text),
  sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text),
  sw_police.bp09_change_asset_state(uuid,uuid,text,bigint,text,text,text,text,text,text),
  sw_police.bp09_allocate_asset(uuid,uuid,text,bigint,text,text,text,text,text,text),
  sw_police.bp09_release_allocation(uuid,uuid,text,bigint,text,text,text,text)
TO sw_game_command;
REVOKE ALL ON sw_police.resource_category,sw_police.resource_model,sw_police.unit_resource_requirement,
  sw_police.resource_asset,sw_police.resource_asset_event,sw_police.resource_allocation,
  sw_police.resource_allocation_event FROM PUBLIC,sw_game_command,sw_game_readonly;

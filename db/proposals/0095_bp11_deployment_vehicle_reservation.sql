-- BP11: reserve a unit's serviceable vehicle to one authorised deployment at a time.
-- Disposable CI only until separately approved for production.
BEGIN;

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
RETURNS trigger LANGUAGE plpgsql AS $bp11$
BEGIN
  RAISE EXCEPTION 'unit_deployment_resource_event is append-only';
END
$bp11$;

CREATE TRIGGER unit_deployment_resource_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.unit_deployment_resource_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_deployment_resource_event_mutation();

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('UNIT_DEPLOYMENT_RESOURCE_ASSIGNED','Vehicle reserved to an authorised police deployment')
ON CONFLICT(event_code) DO NOTHING;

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
LANGUAGE plpgsql AS $bp11$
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
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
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

COMMIT;

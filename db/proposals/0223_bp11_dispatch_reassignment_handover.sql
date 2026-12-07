-- BP11: explicit old/new deployment linkage for a reasoned post-departure reassignment.
-- BP08 remains authoritative for each deployment; this table records only the handover link.
-- Actor attribution supports an authorised officer or the trusted NPC Director service principal.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('DISPATCH_REASSIGNMENT_LINKED','BP11 links a reassigned deployment to its acknowledged replacement')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.dispatch_reassignment_handover (
  handover_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  prior_deployment_id uuid NOT NULL UNIQUE
    REFERENCES sw_police.unit_deployment(deployment_id),
  replacement_deployment_id uuid NOT NULL UNIQUE
    REFERENCES sw_police.unit_deployment(deployment_id),
  incident_ref text NOT NULL REFERENCES sw_incident.incident(incident_ref),
  prior_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  replacement_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL CHECK(actor_ref ~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36}),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE
    CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(prior_deployment_id<>replacement_deployment_id),
  CHECK(prior_unit_id<>replacement_unit_id)
);

CREATE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $handover$
BEGIN
  RAISE EXCEPTION 'BP11 reassignment handovers are append-only';
END
$handover$;

CREATE TRIGGER dispatch_reassignment_handover_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_reassignment_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation();

CREATE FUNCTION sw_police.record_dispatch_reassignment_handover(
  p_prior_deployment_id uuid,
  p_replacement_deployment_id uuid,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,prior_deployment_id uuid,
                replacement_deployment_id uuid,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_core,sw_runtime
AS $handover$
DECLARE
  v_prior sw_police.unit_deployment%ROWTYPE;
  v_replacement sw_police.unit_deployment%ROWTYPE;
  v_existing sw_police.dispatch_reassignment_handover%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident_ref text;
  v_event_id bigint;
  v_handover_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 reassignment handover role denied';
  END IF;
  IF p_prior_deployment_id IS NULL OR p_replacement_deployment_id IS NULL
     OR p_prior_deployment_id=p_replacement_deployment_id
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^(officer-person:[1-9][0-9]*|npc-director:[0-9a-fA-F-]{36})
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 500
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP11 reassignment handover request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:REASSIGN:'||p_prior_deployment_id::text,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.dispatch_reassignment_handover h
  WHERE h.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.prior_deployment_id<>p_prior_deployment_id
       OR v_existing.replacement_deployment_id<>p_replacement_deployment_id
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 reassignment handover idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.handover_id,v_existing.prior_deployment_id,
      v_existing.replacement_deployment_id,true;
    RETURN;
  END IF;

  PERFORM d.deployment_id
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id IN (p_prior_deployment_id,p_replacement_deployment_id)
  ORDER BY d.deployment_id
  FOR UPDATE;
  SELECT * INTO v_prior FROM sw_police.unit_deployment
  WHERE deployment_id=p_prior_deployment_id;
  SELECT * INTO v_replacement FROM sw_police.unit_deployment
  WHERE deployment_id=p_replacement_deployment_id;
  IF v_prior.deployment_id IS NULL OR v_replacement.deployment_id IS NULL THEN
    RAISE EXCEPTION 'BP11 reassignment requires both old and replacement deployments';
  END IF;
  IF v_prior.deployment_type<>'incident'
     OR v_replacement.deployment_type<>'incident'
     OR v_prior.task_ref IS NULL
     OR v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref
     OR v_prior.unit_id=v_replacement.unit_id THEN
    RAISE EXCEPTION 'BP11 reassignment deployments must be distinct units for the same incident';
  END IF;
  IF v_prior.status<>'reassigned'
     OR v_replacement.status<>'acknowledged' THEN
    RAISE EXCEPTION 'BP11 reassignment requires a reassigned old deployment and acknowledged replacement';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_prior_deployment_id
      AND e.event_kind='reassigned'
      AND e.resulting_status='reassigned'
      AND e.actor_ref=p_actor_ref
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 old deployment has no matching reassignment event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_replacement_deployment_id
      AND e.event_kind='acknowledged'
      AND e.resulting_status='acknowledged'
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 replacement deployment has not acknowledged the new assignment';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 reassignment handover requires the current running player-present tick';
  END IF;

  v_incident_ref:=v_prior.task_ref;
  v_event_id:=sw_runtime.submit_event_work(
    'DISPATCH_REASSIGNMENT_LINKED','police','bp11:dispatch:reassignment-handover',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_replacement_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.dispatch_reassignment_handover(
    prior_deployment_id,replacement_deployment_id,incident_ref,
    prior_unit_id,replacement_unit_id,effective_tick,actor_ref,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_prior_deployment_id,p_replacement_deployment_id,v_incident_ref,
    v_prior.unit_id,v_replacement.unit_id,p_effective_tick,p_actor_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  ) RETURNING sw_police.dispatch_reassignment_handover.handover_id
    INTO v_handover_id;

  RETURN QUERY SELECT v_handover_id,p_prior_deployment_id,p_replacement_deployment_id,false;
END
$handover$;

REVOKE ALL ON TABLE sw_police.dispatch_reassignment_handover FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_reassignment_handover
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_reassignment_handover
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.dispatch_reassignment_handover IS
 'Append-only BP11 link between a reassigned prior unit deployment and the acknowledged replacement deployment for the same incident. BP08 remains authoritative for both deployment histories.';

COMMIT;
),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE
    CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(prior_deployment_id<>replacement_deployment_id),
  CHECK(prior_unit_id<>replacement_unit_id)
);

CREATE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $handover$
BEGIN
  RAISE EXCEPTION 'BP11 reassignment handovers are append-only';
END
$handover$;

CREATE TRIGGER dispatch_reassignment_handover_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_reassignment_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation();

CREATE FUNCTION sw_police.record_dispatch_reassignment_handover(
  p_prior_deployment_id uuid,
  p_replacement_deployment_id uuid,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,prior_deployment_id uuid,
                replacement_deployment_id uuid,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_core,sw_runtime
AS $handover$
DECLARE
  v_prior sw_police.unit_deployment%ROWTYPE;
  v_replacement sw_police.unit_deployment%ROWTYPE;
  v_existing sw_police.dispatch_reassignment_handover%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident_ref text;
  v_event_id bigint;
  v_handover_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 reassignment handover role denied';
  END IF;
  IF p_prior_deployment_id IS NULL OR p_replacement_deployment_id IS NULL
     OR p_prior_deployment_id=p_replacement_deployment_id
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 500
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP11 reassignment handover request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:REASSIGN:'||p_prior_deployment_id::text,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.dispatch_reassignment_handover h
  WHERE h.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.prior_deployment_id<>p_prior_deployment_id
       OR v_existing.replacement_deployment_id<>p_replacement_deployment_id
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 reassignment handover idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.handover_id,v_existing.prior_deployment_id,
      v_existing.replacement_deployment_id,true;
    RETURN;
  END IF;

  PERFORM d.deployment_id
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id IN (p_prior_deployment_id,p_replacement_deployment_id)
  ORDER BY d.deployment_id
  FOR UPDATE;
  SELECT * INTO v_prior FROM sw_police.unit_deployment
  WHERE deployment_id=p_prior_deployment_id;
  SELECT * INTO v_replacement FROM sw_police.unit_deployment
  WHERE deployment_id=p_replacement_deployment_id;
  IF v_prior.deployment_id IS NULL OR v_replacement.deployment_id IS NULL THEN
    RAISE EXCEPTION 'BP11 reassignment requires both old and replacement deployments';
  END IF;
  IF v_prior.deployment_type<>'incident'
     OR v_replacement.deployment_type<>'incident'
     OR v_prior.task_ref IS NULL
     OR v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref
     OR v_prior.unit_id=v_replacement.unit_id THEN
    RAISE EXCEPTION 'BP11 reassignment deployments must be distinct units for the same incident';
  END IF;
  IF v_prior.status<>'reassigned'
     OR v_replacement.status<>'acknowledged' THEN
    RAISE EXCEPTION 'BP11 reassignment requires a reassigned old deployment and acknowledged replacement';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_prior_deployment_id
      AND e.event_kind='reassigned'
      AND e.resulting_status='reassigned'
      AND e.actor_ref=p_actor_ref
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 old deployment has no matching reassignment event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_replacement_deployment_id
      AND e.event_kind='acknowledged'
      AND e.resulting_status='acknowledged'
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 replacement deployment has not acknowledged the new assignment';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 reassignment handover requires the current running player-present tick';
  END IF;

  v_incident_ref:=v_prior.task_ref;
  v_event_id:=sw_runtime.submit_event_work(
    'DISPATCH_REASSIGNMENT_LINKED','police','bp11:dispatch:reassignment-handover',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_replacement_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.dispatch_reassignment_handover(
    prior_deployment_id,replacement_deployment_id,incident_ref,
    prior_unit_id,replacement_unit_id,effective_tick,actor_ref,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_prior_deployment_id,p_replacement_deployment_id,v_incident_ref,
    v_prior.unit_id,v_replacement.unit_id,p_effective_tick,p_actor_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  ) RETURNING sw_police.dispatch_reassignment_handover.handover_id
    INTO v_handover_id;

  RETURN QUERY SELECT v_handover_id,p_prior_deployment_id,p_replacement_deployment_id,false;
END
$handover$;

REVOKE ALL ON TABLE sw_police.dispatch_reassignment_handover FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_reassignment_handover
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_reassignment_handover
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.dispatch_reassignment_handover IS
 'Append-only BP11 link between a reassigned prior unit deployment and the acknowledged replacement deployment for the same incident. BP08 remains authoritative for both deployment histories.';

COMMIT;

     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 500
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP11 reassignment handover request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:REASSIGN:'||p_prior_deployment_id::text,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.dispatch_reassignment_handover h
  WHERE h.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.prior_deployment_id<>p_prior_deployment_id
       OR v_existing.replacement_deployment_id<>p_replacement_deployment_id
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 reassignment handover idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.handover_id,v_existing.prior_deployment_id,
      v_existing.replacement_deployment_id,true;
    RETURN;
  END IF;

  PERFORM d.deployment_id
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id IN (p_prior_deployment_id,p_replacement_deployment_id)
  ORDER BY d.deployment_id
  FOR UPDATE;
  SELECT * INTO v_prior FROM sw_police.unit_deployment
  WHERE deployment_id=p_prior_deployment_id;
  SELECT * INTO v_replacement FROM sw_police.unit_deployment
  WHERE deployment_id=p_replacement_deployment_id;
  IF v_prior.deployment_id IS NULL OR v_replacement.deployment_id IS NULL THEN
    RAISE EXCEPTION 'BP11 reassignment requires both old and replacement deployments';
  END IF;
  IF v_prior.deployment_type<>'incident'
     OR v_replacement.deployment_type<>'incident'
     OR v_prior.task_ref IS NULL
     OR v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref
     OR v_prior.unit_id=v_replacement.unit_id THEN
    RAISE EXCEPTION 'BP11 reassignment deployments must be distinct units for the same incident';
  END IF;
  IF v_prior.status<>'reassigned'
     OR v_replacement.status<>'acknowledged' THEN
    RAISE EXCEPTION 'BP11 reassignment requires a reassigned old deployment and acknowledged replacement';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_prior_deployment_id
      AND e.event_kind='reassigned'
      AND e.resulting_status='reassigned'
      AND e.actor_ref=p_actor_ref
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 old deployment has no matching reassignment event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_replacement_deployment_id
      AND e.event_kind='acknowledged'
      AND e.resulting_status='acknowledged'
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 replacement deployment has not acknowledged the new assignment';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 reassignment handover requires the current running player-present tick';
  END IF;

  v_incident_ref:=v_prior.task_ref;
  v_event_id:=sw_runtime.submit_event_work(
    'DISPATCH_REASSIGNMENT_LINKED','police','bp11:dispatch:reassignment-handover',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_replacement_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.dispatch_reassignment_handover(
    prior_deployment_id,replacement_deployment_id,incident_ref,
    prior_unit_id,replacement_unit_id,effective_tick,actor_ref,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_prior_deployment_id,p_replacement_deployment_id,v_incident_ref,
    v_prior.unit_id,v_replacement.unit_id,p_effective_tick,p_actor_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  ) RETURNING sw_police.dispatch_reassignment_handover.handover_id
    INTO v_handover_id;

  RETURN QUERY SELECT v_handover_id,p_prior_deployment_id,p_replacement_deployment_id,false;
END
$handover$;

REVOKE ALL ON TABLE sw_police.dispatch_reassignment_handover FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_reassignment_handover
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_reassignment_handover
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.dispatch_reassignment_handover IS
 'Append-only BP11 link between a reassigned prior unit deployment and the acknowledged replacement deployment for the same incident. BP08 remains authoritative for both deployment histories.';

COMMIT;
),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 500),
  source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
  idempotency_key text NOT NULL UNIQUE
    CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(prior_deployment_id<>replacement_deployment_id),
  CHECK(prior_unit_id<>replacement_unit_id)
);

CREATE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $handover$
BEGIN
  RAISE EXCEPTION 'BP11 reassignment handovers are append-only';
END
$handover$;

CREATE TRIGGER dispatch_reassignment_handover_append_only
BEFORE UPDATE OR DELETE ON sw_police.dispatch_reassignment_handover
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_dispatch_reassignment_handover_mutation();

CREATE FUNCTION sw_police.record_dispatch_reassignment_handover(
  p_prior_deployment_id uuid,
  p_replacement_deployment_id uuid,
  p_actor_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text,
  p_effective_tick bigint
) RETURNS TABLE(handover_id uuid,prior_deployment_id uuid,
                replacement_deployment_id uuid,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_core,sw_runtime
AS $handover$
DECLARE
  v_prior sw_police.unit_deployment%ROWTYPE;
  v_replacement sw_police.unit_deployment%ROWTYPE;
  v_existing sw_police.dispatch_reassignment_handover%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_incident_ref text;
  v_event_id bigint;
  v_handover_id uuid;
BEGIN
  IF session_user NOT IN ('postgres','saltwater_test','sw_game_command') THEN
    RAISE EXCEPTION 'BP11 reassignment handover role denied';
  END IF;
  IF p_prior_deployment_id IS NULL OR p_replacement_deployment_id IS NULL
     OR p_prior_deployment_id=p_replacement_deployment_id
     OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 500
     OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
     OR p_idempotency_key IS NULL
       OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
     OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
    RAISE EXCEPTION 'invalid BP11 reassignment handover request';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended('BP11:REASSIGN:'||p_prior_deployment_id::text,0)
  );
  SELECT * INTO v_existing
  FROM sw_police.dispatch_reassignment_handover h
  WHERE h.idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.prior_deployment_id<>p_prior_deployment_id
       OR v_existing.replacement_deployment_id<>p_replacement_deployment_id
       OR v_existing.actor_ref<>p_actor_ref
       OR v_existing.reason<>p_reason
       OR v_existing.source_ref<>p_source_ref
       OR v_existing.effective_tick<>p_effective_tick THEN
      RAISE EXCEPTION 'BP11 reassignment handover idempotency conflict';
    END IF;
    RETURN QUERY SELECT v_existing.handover_id,v_existing.prior_deployment_id,
      v_existing.replacement_deployment_id,true;
    RETURN;
  END IF;

  PERFORM d.deployment_id
  FROM sw_police.unit_deployment d
  WHERE d.deployment_id IN (p_prior_deployment_id,p_replacement_deployment_id)
  ORDER BY d.deployment_id
  FOR UPDATE;
  SELECT * INTO v_prior FROM sw_police.unit_deployment
  WHERE deployment_id=p_prior_deployment_id;
  SELECT * INTO v_replacement FROM sw_police.unit_deployment
  WHERE deployment_id=p_replacement_deployment_id;
  IF v_prior.deployment_id IS NULL OR v_replacement.deployment_id IS NULL THEN
    RAISE EXCEPTION 'BP11 reassignment requires both old and replacement deployments';
  END IF;
  IF v_prior.deployment_type<>'incident'
     OR v_replacement.deployment_type<>'incident'
     OR v_prior.task_ref IS NULL
     OR v_prior.task_ref IS DISTINCT FROM v_replacement.task_ref
     OR v_prior.unit_id=v_replacement.unit_id THEN
    RAISE EXCEPTION 'BP11 reassignment deployments must be distinct units for the same incident';
  END IF;
  IF v_prior.status<>'reassigned'
     OR v_replacement.status<>'acknowledged' THEN
    RAISE EXCEPTION 'BP11 reassignment requires a reassigned old deployment and acknowledged replacement';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_prior_deployment_id
      AND e.event_kind='reassigned'
      AND e.resulting_status='reassigned'
      AND e.actor_ref=p_actor_ref
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 old deployment has no matching reassignment event';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.unit_deployment_event e
    WHERE e.deployment_id=p_replacement_deployment_id
      AND e.event_kind='acknowledged'
      AND e.resulting_status='acknowledged'
      AND e.effective_tick=p_effective_tick
  ) THEN
    RAISE EXCEPTION 'BP11 replacement deployment has not acknowledged the new assignment';
  END IF;

  SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
     OR v_runtime.world_tick<>p_effective_tick THEN
    RAISE EXCEPTION 'BP11 reassignment handover requires the current running player-present tick';
  END IF;

  v_incident_ref:=v_prior.task_ref;
  v_event_id:=sw_runtime.submit_event_work(
    'DISPATCH_REASSIGNMENT_LINKED','police','bp11:dispatch:reassignment-handover',1,1,
    p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp11',
    p_source_ref,NULL,p_replacement_deployment_id,'police_operational',5
  );
  INSERT INTO sw_police.dispatch_reassignment_handover(
    prior_deployment_id,replacement_deployment_id,incident_ref,
    prior_unit_id,replacement_unit_id,effective_tick,actor_ref,
    reason,source_ref,source_event_id,idempotency_key
  ) VALUES (
    p_prior_deployment_id,p_replacement_deployment_id,v_incident_ref,
    v_prior.unit_id,v_replacement.unit_id,p_effective_tick,p_actor_ref,
    p_reason,p_source_ref,v_event_id,p_idempotency_key
  ) RETURNING sw_police.dispatch_reassignment_handover.handover_id
    INTO v_handover_id;

  RETURN QUERY SELECT v_handover_id,p_prior_deployment_id,p_replacement_deployment_id,false;
END
$handover$;

REVOKE ALL ON TABLE sw_police.dispatch_reassignment_handover FROM PUBLIC;
REVOKE INSERT,UPDATE,DELETE ON TABLE sw_police.dispatch_reassignment_handover
  FROM sw_game_command,sw_game_readonly;
GRANT SELECT ON TABLE sw_police.dispatch_reassignment_handover
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_dispatch_reassignment_handover(
  uuid,uuid,text,text,text,text,bigint
) TO sw_game_command;

COMMENT ON TABLE sw_police.dispatch_reassignment_handover IS
 'Append-only BP11 link between a reassigned prior unit deployment and the acknowledged replacement deployment for the same incident. BP08 remains authoritative for both deployment histories.';

COMMIT;

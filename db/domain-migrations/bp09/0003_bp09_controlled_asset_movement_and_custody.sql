-- BP09 controlled asset movement and personnel custody lifecycle.
-- Uses the current BP30/BP37/BP42/BP35 owner contracts; no gameplay data is seeded.
DO $preflight$
BEGIN
  IF to_regclass('sw_police.personnel') IS NULL
     OR to_regclass('sw_police.unit_membership') IS NULL
     OR to_regclass('sw_police.personnel_service_current') IS NULL
     OR to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 custody requires BP06 personnel, BP08 membership and BP09 authorized writer interfaces';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_custody (
  custody_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
  custodian_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id) ON DELETE RESTRICT,
  issued_tick bigint NOT NULL CHECK(issued_tick>=0),
  issued_by_ref text NOT NULL,
  issue_decision_id text NOT NULL,
  issue_reason text NOT NULL,
  issue_source_ref text NOT NULL,
  return_location_ref text NOT NULL,
  issue_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  returned_tick bigint,
  returned_by_ref text,
  return_decision_id text,
  return_reason text,
  return_source_ref text,
  return_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK (
    (returned_tick IS NULL AND returned_by_ref IS NULL AND return_decision_id IS NULL
      AND return_reason IS NULL AND return_source_ref IS NULL AND return_event_id IS NULL)
    OR
    (returned_tick IS NOT NULL AND returned_by_ref IS NOT NULL AND return_decision_id IS NOT NULL
      AND return_reason IS NOT NULL AND return_source_ref IS NOT NULL AND return_event_id IS NOT NULL
      AND returned_tick>=issued_tick)
  )
);
CREATE UNIQUE INDEX resource_asset_one_open_custody
  ON sw_police.resource_asset_custody(asset_id) WHERE returned_tick IS NULL;
CREATE INDEX resource_custody_person_history_idx
  ON sw_police.resource_asset_custody(custodian_personnel_id,issued_tick DESC);

CREATE TABLE sw_police.resource_asset_custody_event (
  custody_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  custody_id text NOT NULL REFERENCES sw_police.resource_asset_custody(custody_id) ON DELETE RESTRICT,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('issued','returned')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  authority_decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_custody_event_history_idx
  ON sw_police.resource_asset_custody_event(asset_id,custody_event_id);

CREATE FUNCTION sw_police.bp09_guard_custody_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 custody changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 custody records cannot be deleted'; END IF;
  IF (NEW.custody_id,NEW.asset_id,NEW.unit_id,NEW.custodian_personnel_id,NEW.issued_tick,
      NEW.issued_by_ref,NEW.issue_decision_id,NEW.issue_reason,NEW.issue_source_ref,
      NEW.return_location_ref,NEW.issue_event_id)
     IS DISTINCT FROM
     (OLD.custody_id,OLD.asset_id,OLD.unit_id,OLD.custodian_personnel_id,OLD.issued_tick,
      OLD.issued_by_ref,OLD.issue_decision_id,OLD.issue_reason,OLD.issue_source_ref,
      OLD.return_location_ref,OLD.issue_event_id) THEN
    RAISE EXCEPTION 'BP09 custody issue facts are immutable';
  END IF;
  IF OLD.returned_tick IS NOT NULL OR NEW.returned_tick IS NULL THEN
    RAISE EXCEPTION 'BP09 custody may only be closed once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_custody_writer_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_custody
FOR EACH ROW EXECUTE FUNCTION sw_police.bp09_guard_custody_change();
CREATE TRIGGER resource_asset_custody_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_custody
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_custody_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_custody_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_custody_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_custody_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_MOVED','Serialized police resource moved between recorded locations'),
 ('RESOURCE_ASSET_ISSUED','Serialized police asset issued to an accountable officer'),
 ('RESOURCE_ASSET_RETURNED','Serialized police asset returned from officer custody')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_move_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_destination_ref text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_move$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_destination_ref IS NULL OR length(btrim(p_destination_ref)) NOT BETWEEN 1 AND 240
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 asset movement requires a destination and reason';
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','asset_move','asset_id',p_asset_id,
    'prior_location_ref',asset.location_ref,'destination_ref',p_destination_ref,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=p_asset_id
        AND e.attributes->>'destination_ref'=p_destination_ref AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'reason'=p_reason AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset movement idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  IF asset.lifecycle_state IN ('lost','retired','written_off','disposed') THEN
    RAISE EXCEPTION 'lost, retired, written-off or disposed assets cannot be moved operationally';
  END IF;
  IF asset.location_ref=p_destination_ref THEN
    RAISE EXCEPTION 'resource asset is already recorded at the requested destination';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_MOVED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset SET location_ref=p_destination_ref WHERE asset_id=p_asset_id;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'moved',asset.lifecycle_state,asset.lifecycle_state,
    asset.serviceability_state,asset.serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_move$;

CREATE FUNCTION sw_police.bp09_issue_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_asset_id text,p_custodian_personnel_id uuid,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_issue$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; allocation sw_police.resource_allocation%ROWTYPE;
  event_id bigint; custody_id text; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',p_asset_id,p_expected_tick);
  IF p_custodian_personnel_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 asset issue requires an accountable custodian and reason';
  END IF;
  custody_id:='SWPS-CUSTODY-'||md5(p_idempotency_key);
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  SELECT * INTO STRICT allocation FROM sw_police.resource_allocation
    WHERE asset_id=p_asset_id AND status='active' AND effective_to_tick IS NULL
      AND allocation_type='unit_pool' AND effective_from_tick<=p_expected_tick FOR UPDATE;
  attrs:=jsonb_build_object('operation','asset_issue','asset_id',p_asset_id,
    'custody_id',custody_id,'custodian_personnel_id',p_custodian_personnel_id,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=p_asset_id
        AND e.attributes->>'custody_id'=custody_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'custodian_personnel_id'=p_custodian_personnel_id::text
        AND e.attributes->>'reason'=p_reason AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset issue idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  IF asset.lifecycle_state<>'allocated' OR asset.serviceability_state<>'serviceable'
     OR asset.location_ref<>'SWPS-UNIT-POOL:'||allocation.unit_id THEN
    RAISE EXCEPTION 'only serviceable assets in the owning unit pool can be issued';
  END IF;
  IF NOT EXISTS(
    SELECT 1 FROM sw_police.unit_membership um
    JOIN sw_police.personnel_service_current ps ON ps.personnel_id=um.personnel_id
    WHERE um.personnel_id=p_custodian_personnel_id AND um.unit_id=allocation.unit_id
      AND um.membership_type IN ('primary','attachment')
      AND um.effective_from_tick<=p_expected_tick
      AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=p_expected_tick)
      AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=p_expected_tick)
      AND ps.service_state IN ('active','probationary')
  ) THEN
    RAISE EXCEPTION 'custodian must be a current serving member of the owning unit';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_ISSUED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_custody(
    custody_id,asset_id,unit_id,custodian_personnel_id,issued_tick,issued_by_ref,
    issue_decision_id,issue_reason,issue_source_ref,return_location_ref,issue_event_id
  ) VALUES(custody_id,p_asset_id,allocation.unit_id,p_custodian_personnel_id,p_expected_tick,
    actor,p_decision_id,p_reason,p_source_ref,asset.location_ref,event_id);
  INSERT INTO sw_police.resource_asset_custody_event(
    custody_id,asset_id,event_kind,effective_tick,actor_ref,authority_decision_id,
    reason,source_ref,source_event_id
  ) VALUES(custody_id,p_asset_id,'issued',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset SET lifecycle_state='issued',
    location_ref='PERSONNEL:'||p_custodian_personnel_id::text WHERE asset_id=p_asset_id;
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(p_asset_id,'lifecycle_changed','allocated','issued',asset.serviceability_state,
    asset.serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_issue$;

CREATE FUNCTION sw_police.bp09_return_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_custody_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_return$
DECLARE actor text; custody sw_police.resource_asset_custody%ROWTYPE; asset sw_police.resource_asset%ROWTYPE;
  v_asset_id text; event_id bigint; attrs jsonb;
BEGIN
  SELECT custody.asset_id INTO STRICT v_asset_id
    FROM sw_police.resource_asset_custody custody WHERE custody.custody_id=p_custody_id;
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset',v_asset_id,p_expected_tick);
  IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 asset return requires a reason';
  END IF;
  SELECT * INTO STRICT custody FROM sw_police.resource_asset_custody WHERE custody_id=p_custody_id FOR UPDATE;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=custody.asset_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','asset_return','asset_id',custody.asset_id,
    'custody_id',p_custody_id,'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'asset_id'=custody.asset_id
        AND e.attributes->>'custody_id'=p_custody_id AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'reason'=p_reason AND e.attributes->>'decision_id'=p_decision_id;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 asset return idempotency key conflicts'; END IF;
    RETURN event_id;
  END IF;
  IF custody.returned_tick IS NOT NULL OR asset.lifecycle_state<>'issued' THEN
    RAISE EXCEPTION 'asset custody is already closed or asset is not issued';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RETURNED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset_custody SET returned_tick=p_expected_tick,
    returned_by_ref=actor,return_decision_id=p_decision_id,return_reason=p_reason,
    return_source_ref=p_source_ref,return_event_id=event_id WHERE custody_id=p_custody_id;
  UPDATE sw_police.resource_asset SET lifecycle_state='allocated',
    location_ref=custody.return_location_ref WHERE asset_id=custody.asset_id;
  INSERT INTO sw_police.resource_asset_custody_event(
    custody_id,asset_id,event_kind,effective_tick,actor_ref,authority_decision_id,
    reason,source_ref,source_event_id
  ) VALUES(p_custody_id,custody.asset_id,'returned',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_event(
    asset_id,event_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_serviceability_state,resulting_serviceability_state,effective_tick,
    source_event_id,actor_ref,reason,source_ref
  ) VALUES(custody.asset_id,'lifecycle_changed','issued','allocated',asset.serviceability_state,
    asset.serviceability_state,p_expected_tick,event_id,actor,p_reason,p_source_ref);
  RETURN event_id;
END
$bp09_return$;

REVOKE ALL ON sw_police.resource_asset_custody,sw_police.resource_asset_custody_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_custody,sw_police.resource_asset_custody_event
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_guard_custody_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_move_asset(uuid,uuid,text,bigint,text,text,text,text,text),
  sw_police.bp09_issue_asset(uuid,uuid,text,bigint,text,uuid,text,text,text),
  sw_police.bp09_return_asset(uuid,uuid,text,bigint,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_move_asset(uuid,uuid,text,bigint,text,text,text,text,text),
  sw_police.bp09_issue_asset(uuid,uuid,text,bigint,text,uuid,text,text,text),
  sw_police.bp09_return_asset(uuid,uuid,text,bigint,text,text,text,text)
  TO sw_game_command;

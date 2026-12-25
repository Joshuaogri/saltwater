-- BP09 controlled asset reservation, fulfilment and cancellation.
-- Reservations do not override allocation, custody, recall, maintenance or readiness controls.
DO $preflight$
BEGIN
  IF to_regprocedure('sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)') IS NULL
     OR to_regprocedure('sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'BP09 reservation controls require the authorized resource writer foundation';
  END IF;
END
$preflight$;

CREATE TABLE sw_police.resource_asset_reservation (
  reservation_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id) ON DELETE RESTRICT,
  reserved_for_personnel_id uuid REFERENCES sw_police.personnel(personnel_id) ON DELETE RESTRICT,
  start_tick bigint NOT NULL CHECK(start_tick>=0),
  end_tick bigint NOT NULL CHECK(end_tick>start_tick),
  purpose text NOT NULL CHECK(length(btrim(purpose)) BETWEEN 5 AND 1000),
  reservation_state text NOT NULL CHECK(reservation_state IN ('reserved','fulfilled','cancelled')),
  reserved_by_ref text NOT NULL,
  reservation_decision_id text NOT NULL,
  reservation_reason text NOT NULL,
  reservation_source_ref text NOT NULL UNIQUE,
  reservation_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  completed_tick bigint,
  completed_by_ref text,
  completion_decision_id text,
  completion_reason text,
  completion_source_ref text,
  completion_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  CHECK(
    (reservation_state='reserved' AND completed_tick IS NULL AND completed_by_ref IS NULL
      AND completion_decision_id IS NULL AND completion_reason IS NULL
      AND completion_source_ref IS NULL AND completion_event_id IS NULL)
    OR
    (reservation_state IN ('fulfilled','cancelled') AND completed_tick IS NOT NULL
      AND completed_by_ref IS NOT NULL AND completion_decision_id IS NOT NULL
      AND completion_reason IS NOT NULL AND completion_source_ref IS NOT NULL
      AND completion_event_id IS NOT NULL AND (reservation_state='cancelled' OR completed_tick>=start_tick))
  )
);
CREATE INDEX resource_asset_reservation_window_idx
  ON sw_police.resource_asset_reservation(asset_id,start_tick,end_tick)
  WHERE reservation_state='reserved';

CREATE TABLE sw_police.resource_asset_reservation_event (
  reservation_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reservation_id text NOT NULL REFERENCES sw_police.resource_asset_reservation(reservation_id) ON DELETE RESTRICT,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id) ON DELETE RESTRICT,
  event_kind text NOT NULL CHECK(event_kind IN ('reserved','fulfilled','cancelled')),
  effective_tick bigint NOT NULL CHECK(effective_tick>=0),
  actor_ref text NOT NULL,
  decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL UNIQUE,
  source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_reservation_event_history_idx
  ON sw_police.resource_asset_reservation_event(asset_id,reservation_event_id);

CREATE FUNCTION sw_police.guard_resource_asset_reservation_change()
RETURNS trigger LANGUAGE plpgsql
AS $guard$
BEGIN
  IF current_user<>'sw_police_owner'
     OR current_setting('sw_police.bp09_writer',true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'BP09 reservation changes require an owner-controlled writer';
  END IF;
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'BP09 reservations cannot be deleted'; END IF;
  IF (OLD.reservation_id,OLD.asset_id,OLD.unit_id,OLD.reserved_for_personnel_id,
      OLD.start_tick,OLD.end_tick,OLD.purpose,OLD.reserved_by_ref,
      OLD.reservation_decision_id,OLD.reservation_reason,OLD.reservation_source_ref,
      OLD.reservation_event_id)
     IS DISTINCT FROM
     (NEW.reservation_id,NEW.asset_id,NEW.unit_id,NEW.reserved_for_personnel_id,
      NEW.start_tick,NEW.end_tick,NEW.purpose,NEW.reserved_by_ref,
      NEW.reservation_decision_id,NEW.reservation_reason,NEW.reservation_source_ref,
      NEW.reservation_event_id)
     OR OLD.reservation_state<>'reserved'
     OR NEW.reservation_state NOT IN ('fulfilled','cancelled') THEN
    RAISE EXCEPTION 'BP09 reservation origin is immutable and may complete only once';
  END IF;
  RETURN NEW;
END
$guard$;
CREATE TRIGGER resource_asset_reservation_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_reservation
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_asset_reservation_change();
CREATE TRIGGER resource_asset_reservation_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_reservation
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_reservation_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_reservation_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();
CREATE TRIGGER resource_asset_reservation_event_no_truncate
BEFORE TRUNCATE ON sw_police.resource_asset_reservation_event
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_RESERVED','Police resource asset reserved for an approved unit or officer'),
 ('RESOURCE_ASSET_RESERVATION_FULFILLED','Police resource asset reservation fulfilled'),
 ('RESOURCE_ASSET_RESERVATION_CANCELLED','Police resource asset reservation cancelled')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.bp09_reserve_asset(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_reservation_id text,p_asset_id text,p_unit_id text,p_reserved_for_personnel_id uuid,
  p_start_tick bigint,p_end_tick bigint,p_purpose text,p_reason text,
  p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_reserve_asset$
DECLARE actor text; asset sw_police.resource_asset%ROWTYPE; event_id bigint; attrs jsonb;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset_reservation',p_reservation_id,p_expected_tick);
  IF p_reservation_id IS NULL OR length(btrim(p_reservation_id)) NOT BETWEEN 1 AND 160
     OR p_start_tick IS NULL OR p_end_tick IS NULL OR p_start_tick<p_expected_tick
     OR p_end_tick<=p_start_tick OR p_purpose IS NULL
     OR length(btrim(p_purpose)) NOT BETWEEN 5 AND 1000
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 reservation requires a valid window, purpose and reason';
  END IF;
  attrs:=jsonb_build_object('operation','asset_reservation','reservation_id',p_reservation_id,
    'asset_id',p_asset_id,'unit_id',p_unit_id,'reserved_for_personnel_id',p_reserved_for_personnel_id,
    'start_tick',p_start_tick,'end_tick',p_end_tick,'purpose',p_purpose,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'reservation_id'=p_reservation_id
        AND e.attributes->>'asset_id'=p_asset_id AND e.attributes->>'unit_id'=p_unit_id
        AND e.attributes->>'reserved_for_personnel_id' IS NOT DISTINCT FROM p_reserved_for_personnel_id::text
        AND e.attributes->>'actor_ref'=actor AND e.attributes->>'decision_id'=p_decision_id
        AND e.attributes->>'start_tick'=p_start_tick::text AND e.attributes->>'end_tick'=p_end_tick::text
        AND e.attributes->>'purpose'=p_purpose AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 reservation idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  SELECT * INTO STRICT asset FROM sw_police.resource_asset WHERE asset_id=p_asset_id FOR UPDATE;
  IF asset.lifecycle_state<>'allocated' OR asset.serviceability_state<>'serviceable'
     OR NOT EXISTS(SELECT 1 FROM sw_police.resource_allocation a
       WHERE a.asset_id=p_asset_id AND a.unit_id=p_unit_id AND a.status='active'
         AND a.effective_to_tick IS NULL AND a.allocation_type='unit_pool') THEN
    RAISE EXCEPTION 'only serviceable assets allocated to the reserving unit may be reserved';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.resource_asset_recall_status WHERE asset_id=p_asset_id)
     OR EXISTS(SELECT 1 FROM sw_police.resource_asset_defect_status ds
       JOIN sw_police.resource_asset_defect d ON d.defect_id=ds.defect_id
       WHERE d.asset_id=p_asset_id AND ds.defect_state IN ('open','work_ordered'))
     OR EXISTS(SELECT 1 FROM sw_police.resource_asset_custody cu
       WHERE cu.asset_id=p_asset_id AND cu.returned_tick IS NULL)
     OR EXISTS(SELECT 1 FROM sw_police.resource_work_order wo
       WHERE wo.asset_id=p_asset_id AND wo.work_state IN ('open','in_progress','completed_pending_acceptance')) THEN
    RAISE EXCEPTION 'recalled, defective, issued or maintenance-held assets cannot be reserved';
  END IF;
  IF p_reserved_for_personnel_id IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM sw_police.unit_membership um
    JOIN sw_police.personnel_service_current ps ON ps.personnel_id=um.personnel_id
    WHERE um.personnel_id=p_reserved_for_personnel_id AND um.unit_id=p_unit_id
      AND um.membership_type IN ('primary','attachment')
      AND um.effective_from_tick<=p_expected_tick
      AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=p_expected_tick)
      AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=p_expected_tick)
      AND ps.service_state IN ('active','probationary')
  ) THEN
    RAISE EXCEPTION 'reserved officer must be a current serving member of the owning unit';
  END IF;
  IF EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation r
    WHERE r.asset_id=p_asset_id AND r.reservation_state='reserved'
      AND r.start_tick<p_end_tick AND r.end_tick>p_start_tick) THEN
    RAISE EXCEPTION 'asset already has an overlapping active reservation';
  END IF;
  event_id:=sw_police.bp09_emit_event('RESOURCE_ASSET_RESERVED',p_expected_tick,actor,p_source_ref,
    p_idempotency_key,attrs);
  INSERT INTO sw_police.resource_asset_reservation(
    reservation_id,asset_id,unit_id,reserved_for_personnel_id,start_tick,end_tick,purpose,
    reservation_state,reserved_by_ref,reservation_decision_id,reservation_reason,
    reservation_source_ref,reservation_event_id
  ) VALUES(p_reservation_id,p_asset_id,p_unit_id,p_reserved_for_personnel_id,p_start_tick,p_end_tick,
    p_purpose,'reserved',actor,p_decision_id,p_reason,p_source_ref,event_id);
  INSERT INTO sw_police.resource_asset_reservation_event(
    reservation_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_reservation_id,p_asset_id,'reserved',p_expected_tick,actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_reserve_asset$;

CREATE FUNCTION sw_police.bp09_complete_asset_reservation(
  p_session_id uuid,p_principal_id uuid,p_decision_id text,p_expected_tick bigint,
  p_reservation_id text,p_completion_kind text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core
AS $bp09_complete_reservation$
DECLARE actor text; reservation sw_police.resource_asset_reservation%ROWTYPE;
  event_id bigint; attrs jsonb; event_code text;
BEGIN
  actor:=sw_police.bp09_authorize_mutation(p_session_id,p_principal_id,p_decision_id,
    'bp09.resources.manage','resource_asset_reservation',p_reservation_id,p_expected_tick);
  IF p_completion_kind IS NULL OR p_completion_kind NOT IN ('fulfilled','cancelled')
     OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 10 AND 1000 THEN
    RAISE EXCEPTION 'BP09 reservation completion requires fulfilled/cancelled state and reason';
  END IF;
  SELECT * INTO STRICT reservation FROM sw_police.resource_asset_reservation
    WHERE reservation_id=p_reservation_id FOR UPDATE;
  attrs:=jsonb_build_object('operation','asset_reservation_complete','reservation_id',p_reservation_id,
    'asset_id',reservation.asset_id,'completion_kind',p_completion_kind,
    'decision_id',p_decision_id,'reason',p_reason);
  IF EXISTS(SELECT 1 FROM sw_core.simulation_event WHERE idempotency_key=p_idempotency_key) THEN
    SELECT e.event_id INTO event_id FROM sw_core.simulation_event e
      WHERE e.idempotency_key=p_idempotency_key AND e.source_ref=p_source_ref
        AND e.world_tick=p_expected_tick AND e.attributes->>'reservation_id'=p_reservation_id
        AND e.attributes->>'completion_kind'=p_completion_kind AND e.attributes->>'actor_ref'=actor
        AND e.attributes->>'decision_id'=p_decision_id AND e.attributes->>'reason'=p_reason;
    IF event_id IS NULL THEN RAISE EXCEPTION 'BP09 reservation completion idempotency conflict'; END IF;
    RETURN event_id;
  END IF;
  IF reservation.reservation_state<>'reserved' THEN RAISE EXCEPTION 'only active reservations can be completed'; END IF;
  IF p_completion_kind='fulfilled' AND p_expected_tick NOT BETWEEN reservation.start_tick AND reservation.end_tick THEN
    RAISE EXCEPTION 'reservation can only be fulfilled within its approved time window';
  END IF;
  event_code:=CASE WHEN p_completion_kind='fulfilled'
    THEN 'RESOURCE_ASSET_RESERVATION_FULFILLED' ELSE 'RESOURCE_ASSET_RESERVATION_CANCELLED' END;
  event_id:=sw_police.bp09_emit_event(event_code,p_expected_tick,actor,p_source_ref,p_idempotency_key,attrs);
  PERFORM set_config('sw_police.bp09_writer','on',true);
  UPDATE sw_police.resource_asset_reservation SET reservation_state=p_completion_kind,
    completed_tick=p_expected_tick,completed_by_ref=actor,completion_decision_id=p_decision_id,
    completion_reason=p_reason,completion_source_ref=p_source_ref,completion_event_id=event_id
    WHERE reservation_id=p_reservation_id;
  INSERT INTO sw_police.resource_asset_reservation_event(
    reservation_id,asset_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
  ) VALUES(p_reservation_id,reservation.asset_id,p_completion_kind,p_expected_tick,
    actor,p_decision_id,p_reason,p_source_ref,event_id);
  RETURN event_id;
END
$bp09_complete_reservation$;

REVOKE ALL ON sw_police.resource_asset_reservation,sw_police.resource_asset_reservation_event
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_police.resource_asset_reservation,sw_police.resource_asset_reservation_event
  TO sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.guard_resource_asset_reservation_change() FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_police.bp09_reserve_asset(uuid,uuid,text,bigint,text,text,text,uuid,bigint,bigint,text,text,text,text),
  sw_police.bp09_complete_asset_reservation(uuid,uuid,text,bigint,text,text,text,text,text)
  FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_police.bp09_reserve_asset(uuid,uuid,text,bigint,text,text,text,uuid,bigint,bigint,text,text,text,text),
  sw_police.bp09_complete_asset_reservation(uuid,uuid,text,bigint,text,text,text,text,text)
  TO sw_game_command;

-- BP09 controlled reservation, release and fulfilment for serialized assets.
-- Reservation is a time-bounded hold, not allocation, issue or dispatch authorisation.
-- Proposal only; not applied to Neon. Isolated disposable PostgreSQL acceptance is maintained separately.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_ASSET_RESERVED','Serialized police asset reserved for a bounded task or operational purpose'),
 ('RESOURCE_ASSET_RESERVATION_CHANGED','Serialized police asset reservation released or fulfilled')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_asset_reservation (
 reservation_id text PRIMARY KEY,
 asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
 task_ref text NOT NULL,
 reserved_for_ref text NOT NULL,
 effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
 expires_tick bigint NOT NULL CHECK(expires_tick>effective_from_tick),
 reservation_state text NOT NULL CHECK(reservation_state IN ('active','released','fulfilled')),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL CHECK(length(btrim(reason))>=10),
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 released_tick bigint,
 fulfilled_tick bigint,
 CHECK((reservation_state='released' AND released_tick IS NOT NULL AND fulfilled_tick IS NULL)
    OR (reservation_state='fulfilled' AND fulfilled_tick IS NOT NULL AND released_tick IS NULL)
    OR (reservation_state='active' AND released_tick IS NULL AND fulfilled_tick IS NULL))
);
CREATE INDEX resource_asset_reservation_asset_idx
 ON sw_police.resource_asset_reservation(asset_id,effective_from_tick,expires_tick);
CREATE INDEX resource_asset_reservation_task_idx
 ON sw_police.resource_asset_reservation(task_ref,reservation_state);

CREATE TABLE sw_police.resource_asset_reservation_event (
 reservation_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 reservation_id text NOT NULL REFERENCES sw_police.resource_asset_reservation(reservation_id),
 event_kind text NOT NULL CHECK(event_kind IN ('reserved','released','fulfilled')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id)
);
CREATE TRIGGER resource_asset_reservation_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_reservation_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

CREATE FUNCTION sw_police.guard_resource_reservation_update()
RETURNS trigger LANGUAGE plpgsql AS $reservation_guard$
BEGIN
 IF TG_OP='DELETE' THEN
  RAISE EXCEPTION 'reservation records cannot be deleted';
 END IF;
 IF (to_jsonb(NEW)-ARRAY['reservation_state','released_tick','fulfilled_tick'])
    IS DISTINCT FROM
    (to_jsonb(OLD)-ARRAY['reservation_state','released_tick','fulfilled_tick']) THEN
  RAISE EXCEPTION 'reservation grant facts are immutable';
 END IF;
 IF NOT (OLD.reservation_state='active' AND NEW.reservation_state IN ('released','fulfilled')) THEN
  RAISE EXCEPTION 'invalid reservation state transition';
 END IF;
 RETURN NEW;
END
$reservation_guard$;
CREATE TRIGGER resource_asset_reservation_update_guard
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_reservation
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_resource_reservation_update();

CREATE FUNCTION sw_police.guard_reserved_asset_mutation()
RETURNS trigger LANGUAGE plpgsql AS $asset_reservation_guard$
DECLARE v_tick bigint;
BEGIN
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF (NEW.location_ref IS DISTINCT FROM OLD.location_ref
   OR NEW.lifecycle_state IS DISTINCT FROM OLD.lifecycle_state)
  AND EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation r
   WHERE r.asset_id=OLD.asset_id AND r.reservation_state='active'
    AND r.effective_from_tick<=v_tick AND r.expires_tick>v_tick) THEN
  RAISE EXCEPTION 'asset has an active reservation; release or fulfil it before movement or lifecycle change';
 END IF;
 RETURN NEW;
END
$asset_reservation_guard$;
CREATE TRIGGER resource_asset_reservation_blocks_asset_change
BEFORE UPDATE OF location_ref,lifecycle_state ON sw_police.resource_asset
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_reserved_asset_mutation();

CREATE FUNCTION sw_police.reserve_resource_asset(
 p_reservation_id text,p_asset_id text,p_task_ref text,p_reserved_for_ref text,
 p_effective_from_tick bigint,p_expires_tick bigint,p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $reserve_asset$
DECLARE
 v_tick bigint; v_asset sw_police.resource_asset%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_reservation_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_task_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_reserved_for_ref,''))) NOT BETWEEN 1 AND 200
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_expires_tick IS NULL OR p_expires_tick<=p_effective_from_tick
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'reservation requires asset, task, beneficiary, valid time window, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RESERVE:'||p_idempotency_key,9015));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_effective_from_tick<>v_tick OR p_expires_tick<=v_tick THEN
  RAISE EXCEPTION 'reservation must begin at the current world tick and expire in the future';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_reserve_asset','reservation_id',p_reservation_id,
  'asset_id',p_asset_id,'task_ref',p_task_ref,'reserved_for_ref',p_reserved_for_ref,
  'effective_from_tick',p_effective_from_tick,'expires_tick',p_expires_tick,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RESERVE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'reservation idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_asset FROM sw_police.resource_asset
 WHERE asset_id=p_asset_id FOR UPDATE;
 IF v_asset.lifecycle_state NOT IN ('available','allocated')
 OR v_asset.serviceability_state NOT IN ('serviceable','restricted') THEN
  RAISE EXCEPTION 'only available or allocated serviceable/restricted assets can be reserved';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_police.resource_asset_reservation r
  WHERE r.asset_id=p_asset_id AND r.reservation_state='active'
   AND r.effective_from_tick<p_expires_tick AND r.expires_tick>p_effective_from_tick) THEN
  RAISE EXCEPTION 'reservation overlaps an existing active reservation';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.asset.reserve','resource_asset',p_asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this asset reservation';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RESERVED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  p_asset_id,p_source_ref,v_attrs,'BP09:RESERVE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 INSERT INTO sw_police.resource_asset_reservation(
  reservation_id,asset_id,task_ref,reserved_for_ref,effective_from_tick,
  expires_tick,reservation_state,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_reservation_id,p_asset_id,p_task_ref,p_reserved_for_ref,p_effective_from_tick,
  p_expires_tick,'active',p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 INSERT INTO sw_police.resource_asset_reservation_event(
  reservation_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_reservation_id,'reserved',v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$reserve_asset$;

CREATE FUNCTION sw_police.change_resource_asset_reservation(
 p_reservation_id text,p_action text,p_actor_ref text,p_decision_id text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $change_reservation$
DECLARE
 v_tick bigint; v_res sw_police.resource_asset_reservation%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb; v_authority text;
BEGIN
 IF length(btrim(coalesce(p_reservation_id,''))) NOT BETWEEN 1 AND 160
 OR p_action NOT IN ('release','fulfil')
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'reservation change requires reservation, action, authority and provenance';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:RESERVATION:CHANGE:'||p_idempotency_key,9015));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attrs:=jsonb_build_object('operation','bp09_change_reservation',
  'reservation_id',p_reservation_id,'action',p_action,'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:RESERVATION:CHANGE:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'reservation change idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO STRICT v_res FROM sw_police.resource_asset_reservation
 WHERE reservation_id=p_reservation_id FOR UPDATE;
 IF v_res.reservation_state<>'active' OR v_res.expires_tick<=v_tick THEN
  RAISE EXCEPTION 'reservation is no longer active';
 END IF;
 v_authority:=CASE p_action WHEN 'release' THEN 'resource.asset.reservation.release'
  ELSE 'resource.asset.reservation.fulfil' END;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  v_authority,'resource_asset',v_res.asset_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit reservation change';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_ASSET_RESERVATION_CHANGED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_asset',NULL,
  v_res.asset_id,p_source_ref,v_attrs,'BP09:RESERVATION:CHANGE:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 UPDATE sw_police.resource_asset_reservation SET
  reservation_state=CASE p_action WHEN 'release' THEN 'released' ELSE 'fulfilled' END,
  released_tick=CASE WHEN p_action='release' THEN v_tick ELSE NULL END,
  fulfilled_tick=CASE WHEN p_action='fulfil' THEN v_tick ELSE NULL END
 WHERE reservation_id=p_reservation_id;
 INSERT INTO sw_police.resource_asset_reservation_event(
  reservation_id,event_kind,effective_tick,actor_ref,decision_id,reason,source_ref,source_event_id
 ) VALUES(p_reservation_id,CASE p_action WHEN 'release' THEN 'released' ELSE 'fulfilled' END,
  v_tick,p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$change_reservation$;

CREATE VIEW sw_police.resource_asset_reservation_status AS
SELECT r.reservation_id,r.asset_id,r.task_ref,r.reserved_for_ref,
 r.effective_from_tick,r.expires_tick,r.reservation_state,s.world_tick,
 CASE WHEN r.reservation_state<>'active' THEN r.reservation_state
  WHEN r.expires_tick<=s.world_tick THEN 'expired'
  WHEN r.effective_from_tick>s.world_tick THEN 'scheduled'
  ELSE 'active' END AS effective_status
FROM sw_police.resource_asset_reservation r
CROSS JOIN sw_runtime.state s WHERE s.singleton=1;

REVOKE ALL ON sw_police.resource_asset_reservation,
 sw_police.resource_asset_reservation_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset_reservation,
 sw_police.resource_asset_reservation_event,sw_police.resource_asset_reservation_status
 TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.reserve_resource_asset(
 text,text,text,text,bigint,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.reserve_resource_asset(
 text,text,text,text,bigint,bigint,text,text,text,text,text
) TO sw_game_command;
REVOKE ALL ON FUNCTION sw_police.change_resource_asset_reservation(
 text,text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.change_resource_asset_reservation(
 text,text,text,text,text,text,text
) TO sw_game_command;
COMMENT ON TABLE sw_police.resource_asset_reservation IS
 'BP09 time-bounded asset hold. Reservation is distinct from allocation, issue and dispatch; expired status is derived from BP37 world tick and does not require a background job.';
COMMIT;

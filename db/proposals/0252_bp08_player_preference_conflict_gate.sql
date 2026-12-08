-- BP08 player preferences are recorded without silently overriding command/incident orders.
BEGIN;
CREATE TABLE sw_police.unit_player_preference_event (
 preference_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 request_ref text NOT NULL UNIQUE CHECK(length(btrim(request_ref)) BETWEEN 3 AND 120),
 unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 requested_task_ref text NOT NULL CHECK(length(btrim(requested_task_ref)) BETWEEN 1 AND 200),
 requested_objective text NOT NULL CHECK(length(btrim(requested_objective)) BETWEEN 3 AND 1000),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 decision text NOT NULL CHECK(decision IN ('recorded_preference','refused_conflict')),
 blocking_deployment_id uuid REFERENCES sw_police.unit_deployment(deployment_id),
 decision_reason text NOT NULL CHECK(length(btrim(decision_reason)) BETWEEN 3 AND 500),
 actor_ref text NOT NULL DEFAULT 'player' CHECK(actor_ref='player'),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 request_fingerprint text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((decision='refused_conflict')=(blocking_deployment_id IS NOT NULL))
);
CREATE INDEX unit_player_preference_unit_tick_idx
 ON sw_police.unit_player_preference_event(unit_id,effective_tick,preference_event_id);
CREATE FUNCTION sw_police.reject_player_preference_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP08 player preference decisions are append-only'; END
$guard$;
CREATE TRIGGER unit_player_preference_append_only
 BEFORE UPDATE OR DELETE ON sw_police.unit_player_preference_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_player_preference_mutation();
CREATE TRIGGER unit_player_preference_no_truncate
 BEFORE TRUNCATE ON sw_police.unit_player_preference_event
 FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_player_preference_mutation();

CREATE FUNCTION sw_police.record_player_unit_preference(
 p_request_ref text,p_unit_id text,p_requested_task_ref text,p_requested_objective text,
 p_effective_tick bigint,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(preference_event_id uuid,decision text,blocking_deployment_id uuid,
 decision_reason text,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_prior sw_police.unit_player_preference_event%ROWTYPE;
 v_blocker sw_police.unit_deployment%ROWTYPE; v_fingerprint text; v_reason text; v_decision text;
 v_event_id uuid;
BEGIN
 IF p_request_ref IS NULL OR length(btrim(p_request_ref)) NOT BETWEEN 3 AND 120
 OR p_unit_id IS NULL OR p_requested_task_ref IS NULL
 OR length(btrim(p_requested_task_ref)) NOT BETWEEN 1 AND 200
 OR p_requested_objective IS NULL OR length(btrim(p_requested_objective)) NOT BETWEEN 3 AND 1000
 OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_source_ref IS NULL
 OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid BP08 player preference request'; END IF;
 v_fingerprint:=md5(concat_ws('|',p_request_ref,p_unit_id,p_requested_task_ref,
  p_requested_objective,p_effective_tick,p_source_ref));
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:PLAYER-PREFERENCE:'||p_idempotency_key,0));
 SELECT * INTO v_prior FROM sw_police.unit_player_preference_event
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.request_fingerprint<>v_fingerprint THEN
   RAISE EXCEPTION 'BP08 player preference idempotency conflict';
  END IF;
  RETURN QUERY SELECT v_prior.preference_event_id,v_prior.decision,
   v_prior.blocking_deployment_id,v_prior.decision_reason,true;
  RETURN;
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<>v_runtime.world_tick THEN
  RAISE EXCEPTION 'player preference requires the running simulation at the current world tick';
 END IF;
 PERFORM 1 FROM sw_police.unit_profile WHERE unit_id=p_unit_id FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'unknown BP08 unit'; END IF;
 SELECT * INTO v_blocker FROM sw_police.unit_deployment d
 WHERE d.unit_id=p_unit_id AND d.status IN
  ('proposed','awaiting_approval','authorised','issued','acknowledged','mobilising','active','paused')
 ORDER BY CASE d.status WHEN 'active' THEN 1 WHEN 'paused' THEN 2 ELSE 3 END,
  d.priority,d.start_tick,d.deployment_id
 LIMIT 1 FOR UPDATE;
 IF FOUND THEN
  v_decision:='refused_conflict';
  v_reason:='Player preference cannot override unresolved authorised or incident deployment '||v_blocker.deployment_id::text||'. Submit a separately authorised replacement through the normal command path.';
  v_event_id:=gen_random_uuid();
  INSERT INTO sw_police.unit_player_preference_event(
   preference_event_id,request_ref,unit_id,requested_task_ref,requested_objective,
   effective_tick,decision,blocking_deployment_id,decision_reason,source_ref,
   idempotency_key,request_fingerprint
  ) VALUES(v_event_id,p_request_ref,p_unit_id,p_requested_task_ref,p_requested_objective,
   p_effective_tick,v_decision,v_blocker.deployment_id,v_reason,p_source_ref,
   p_idempotency_key,v_fingerprint);
 ELSE
  v_decision:='recorded_preference';
  v_reason:='Preference recorded only; it does not create, authorise or assign a deployment. Execution still requires the normal BP05 command-authorised order path.';
  v_event_id:=gen_random_uuid();
  INSERT INTO sw_police.unit_player_preference_event(
   preference_event_id,request_ref,unit_id,requested_task_ref,requested_objective,
   effective_tick,decision,blocking_deployment_id,decision_reason,source_ref,
   idempotency_key,request_fingerprint
  ) VALUES(v_event_id,p_request_ref,p_unit_id,p_requested_task_ref,p_requested_objective,
   p_effective_tick,v_decision,NULL,v_reason,p_source_ref,p_idempotency_key,v_fingerprint);
 END IF;
 RETURN QUERY SELECT v_event_id,v_decision,v_blocker.deployment_id,v_reason,false;
END
$bp08$;

REVOKE ALL ON sw_police.unit_player_preference_event FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_player_preference_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_player_unit_preference(text,text,text,text,bigint,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_player_unit_preference(text,text,text,text,bigint,text,text)
 TO sw_game_command;
COMMENT ON TABLE sw_police.unit_player_preference_event IS
 'Append-only record of player task preferences. A preference cannot override an unresolved authorised or incident deployment and never creates an operational order.';
COMMIT;

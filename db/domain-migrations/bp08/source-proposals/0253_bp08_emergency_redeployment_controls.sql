-- BP08 emergency redeployment: risk, displacement and timed review are mandatory.
BEGIN;

CREATE TABLE sw_police.unit_emergency_redeployment_assessment (
 replacement_deployment_id uuid PRIMARY KEY,
 displaced_deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 incident_ref text NOT NULL,
 target_unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
 risk_assessment_ref text NOT NULL UNIQUE CHECK(length(btrim(risk_assessment_ref)) BETWEEN 3 AND 200),
 risk_level text NOT NULL CHECK(risk_level IN ('low','moderate','high','critical')),
 risk_summary text NOT NULL CHECK(length(btrim(risk_summary)) BETWEEN 10 AND 2000),
 mitigation_plan text NOT NULL CHECK(length(btrim(mitigation_plan)) BETWEEN 10 AND 2000),
 accountable_commander_ref text NOT NULL CHECK(length(btrim(accountable_commander_ref)) BETWEEN 1 AND 200),
 assessed_tick bigint NOT NULL CHECK(assessed_tick>=0),
 review_due_tick bigint NOT NULL CHECK(review_due_tick>assessed_tick),
 actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
 authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 idempotency_key text NOT NULL UNIQUE CHECK(idempotency_key ~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'),
 request_fingerprint text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(replacement_deployment_id<>displaced_deployment_id)
);

CREATE TABLE sw_police.unit_emergency_redeployment_displacement (
 replacement_deployment_id uuid PRIMARY KEY
  REFERENCES sw_police.unit_emergency_redeployment_assessment(replacement_deployment_id),
 displaced_deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 prior_status text NOT NULL CHECK(prior_status IN ('acknowledged','mobilising','active','paused')),
 resulting_status text NOT NULL DEFAULT 'reassigned' CHECK(resulting_status='reassigned'),
 actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 200),
 authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 source_event_id bigint NOT NULL REFERENCES sw_core.simulation_event(event_id),
 idempotency_key text NOT NULL UNIQUE,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE sw_police.unit_emergency_redeployment_review_event (
 review_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 replacement_deployment_id uuid NOT NULL
  REFERENCES sw_police.unit_emergency_redeployment_assessment(replacement_deployment_id),
 review_tick bigint NOT NULL CHECK(review_tick>=0),
 review_outcome text NOT NULL CHECK(review_outcome IN ('continue','stand_down')),
 next_review_due_tick bigint,
 deployment_status_after_review text NOT NULL CHECK(deployment_status_after_review IN ('active','paused','stood_down')),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
 actor_ref text NOT NULL CHECK(actor_ref ~ '^officer-person:[1-9][0-9]*$'),
 authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 source_event_id bigint REFERENCES sw_core.simulation_event(event_id),
 idempotency_key text NOT NULL UNIQUE,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((review_outcome='continue' AND next_review_due_tick>review_tick
        AND deployment_status_after_review IN ('active','paused'))
    OR (review_outcome='stand_down' AND next_review_due_tick IS NULL
        AND deployment_status_after_review='stood_down'))
);
CREATE INDEX unit_emergency_redeployment_review_due_idx
 ON sw_police.unit_emergency_redeployment_review_event(replacement_deployment_id,review_tick);

CREATE FUNCTION sw_police.reject_emergency_redeployment_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN RAISE EXCEPTION 'BP08 emergency redeployment evidence is append-only'; END
$guard$;
CREATE TRIGGER emergency_redeployment_assessment_append_only
 BEFORE UPDATE OR DELETE ON sw_police.unit_emergency_redeployment_assessment
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();
CREATE TRIGGER emergency_redeployment_displacement_append_only
 BEFORE UPDATE OR DELETE ON sw_police.unit_emergency_redeployment_displacement
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();
CREATE TRIGGER emergency_redeployment_review_append_only
 BEFORE UPDATE OR DELETE ON sw_police.unit_emergency_redeployment_review_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();
CREATE TRIGGER emergency_redeployment_assessment_no_truncate
 BEFORE TRUNCATE ON sw_police.unit_emergency_redeployment_assessment
 FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();
CREATE TRIGGER emergency_redeployment_displacement_no_truncate
 BEFORE TRUNCATE ON sw_police.unit_emergency_redeployment_displacement
 FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();
CREATE TRIGGER emergency_redeployment_review_no_truncate
 BEFORE TRUNCATE ON sw_police.unit_emergency_redeployment_review_event
 FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_emergency_redeployment_history_mutation();

CREATE FUNCTION sw_police.record_unit_emergency_redeployment_assessment(
 p_replacement_deployment_id uuid,p_displaced_deployment_id uuid,p_incident_ref text,
 p_target_unit_id text,p_risk_assessment_ref text,p_risk_level text,
 p_risk_summary text,p_mitigation_plan text,p_accountable_commander_ref text,
 p_actor_ref text,p_authority_ref text,p_effective_tick bigint,p_review_due_tick bigint,
 p_source_ref text,p_idempotency_key text
) RETURNS TABLE(replacement_deployment_id uuid,displaced_deployment_id uuid,
 risk_assessment_ref text,review_due_tick bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_incident,sw_runtime
AS $bp08$
DECLARE v_runtime sw_runtime.state%ROWTYPE; v_displaced sw_police.unit_deployment%ROWTYPE;
 v_prior sw_police.unit_emergency_redeployment_assessment%ROWTYPE; v_fingerprint text;
BEGIN
 IF p_replacement_deployment_id IS NULL OR p_displaced_deployment_id IS NULL
 OR p_replacement_deployment_id=p_displaced_deployment_id OR p_incident_ref IS NULL
 OR p_target_unit_id IS NULL OR p_risk_assessment_ref IS NULL
 OR length(btrim(p_risk_assessment_ref)) NOT BETWEEN 3 AND 200
 OR p_risk_level NOT IN ('low','moderate','high','critical')
 OR p_risk_summary IS NULL OR length(btrim(p_risk_summary)) NOT BETWEEN 10 AND 2000
 OR p_mitigation_plan IS NULL OR length(btrim(p_mitigation_plan)) NOT BETWEEN 10 AND 2000
 OR p_accountable_commander_ref IS NULL OR length(btrim(p_accountable_commander_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_authority_ref IS NULL OR p_effective_tick IS NULL OR p_effective_tick<0
 OR p_review_due_tick IS NULL OR p_review_due_tick<=p_effective_tick
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL
 OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 THEN RAISE EXCEPTION 'invalid emergency redeployment risk assessment'; END IF;
 v_fingerprint:=md5(concat_ws('|',p_replacement_deployment_id,p_displaced_deployment_id,
  p_incident_ref,p_target_unit_id,p_risk_assessment_ref,p_risk_level,p_risk_summary,
  p_mitigation_plan,p_accountable_commander_ref,p_actor_ref,p_authority_ref,
  p_effective_tick,p_review_due_tick,p_source_ref));
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:EMERGENCY-ASSESSMENT:'||p_idempotency_key,0));
 SELECT * INTO v_prior FROM sw_police.unit_emergency_redeployment_assessment
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.request_fingerprint<>v_fingerprint THEN
   RAISE EXCEPTION 'emergency redeployment assessment idempotency conflict';
  END IF;
  RETURN QUERY SELECT v_prior.replacement_deployment_id,v_prior.displaced_deployment_id,
   v_prior.risk_assessment_ref,v_prior.review_due_tick,true;
  RETURN;
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'emergency redeployment assessment requires running simulation and current chronology';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_incident.incident i
  WHERE i.incident_ref=p_incident_ref AND i.status IN
   ('ALLOCATED','DISPATCHED','RESPONDING','ATTENDED','ACTIVE_MANAGEMENT','MONITORING','REOPENED'))
 THEN RAISE EXCEPTION 'emergency redeployment requires a current allocated incident or major-event authority'; END IF;
 SELECT * INTO v_displaced FROM sw_police.unit_deployment d
 WHERE d.deployment_id=p_displaced_deployment_id FOR UPDATE;
 IF NOT FOUND OR v_displaced.deployment_type='incident' OR v_displaced.status NOT IN
  ('acknowledged','mobilising','active','paused') THEN
  RAISE EXCEPTION 'displaced task must be a live non-incident BP08 deployment';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.unit_profile u
  WHERE u.unit_id=p_target_unit_id AND u.lifecycle_state='active') THEN
  RAISE EXCEPTION 'emergency replacement unit is not active'; END IF;
 IF NOT sw_police.bp08_command_authority_matches_unit(p_target_unit_id,p_actor_ref,p_authority_ref,p_effective_tick)
 OR NOT sw_police.bp08_command_authority_matches_unit(v_displaced.unit_id,p_actor_ref,p_authority_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'emergency redeployment requires command authority over both replacement and displaced units';
 END IF;
 INSERT INTO sw_police.unit_emergency_redeployment_assessment(
  replacement_deployment_id,displaced_deployment_id,incident_ref,target_unit_id,
  risk_assessment_ref,risk_level,risk_summary,mitigation_plan,accountable_commander_ref,
  assessed_tick,review_due_tick,actor_ref,authority_ref,source_ref,idempotency_key,request_fingerprint
 ) VALUES(p_replacement_deployment_id,p_displaced_deployment_id,p_incident_ref,p_target_unit_id,
  p_risk_assessment_ref,p_risk_level,p_risk_summary,p_mitigation_plan,p_accountable_commander_ref,
  p_effective_tick,p_review_due_tick,p_actor_ref,p_authority_ref,p_source_ref,p_idempotency_key,v_fingerprint);
 RETURN QUERY SELECT p_replacement_deployment_id,p_displaced_deployment_id,
  p_risk_assessment_ref,p_review_due_tick,false;
END
$bp08$;

CREATE FUNCTION sw_police.confirm_unit_emergency_redeployment_displacement(
 p_replacement_deployment_id uuid,p_actor_ref text,p_authority_ref text,
 p_effective_tick bigint,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(replacement_deployment_id uuid,displaced_deployment_id uuid,
 resulting_status text,source_event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp08$
DECLARE v_assessment sw_police.unit_emergency_redeployment_assessment%ROWTYPE;
 v_displaced sw_police.unit_deployment%ROWTYPE; v_prior sw_police.unit_emergency_redeployment_displacement%ROWTYPE;
 v_event bigint;
BEGIN
 IF p_replacement_deployment_id IS NULL OR p_actor_ref IS NULL
 OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$' OR p_authority_ref IS NULL
 OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_reason IS NULL
 OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000 OR p_source_ref IS NULL
 OR p_idempotency_key IS NULL THEN RAISE EXCEPTION 'invalid emergency displacement confirmation'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:EMERGENCY-DISPLACEMENT:'||p_idempotency_key,0));
 SELECT * INTO v_prior FROM sw_police.unit_emergency_redeployment_displacement
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.replacement_deployment_id<>p_replacement_deployment_id
   OR v_prior.actor_ref<>p_actor_ref OR v_prior.authority_ref IS DISTINCT FROM p_authority_ref
   OR v_prior.effective_tick<>p_effective_tick OR v_prior.reason<>p_reason
   OR v_prior.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'emergency displacement idempotency conflict';
  END IF;
  RETURN QUERY SELECT v_prior.replacement_deployment_id,v_prior.displaced_deployment_id,
   v_prior.resulting_status,v_prior.source_event_id,true;
  RETURN;
 END IF;
 SELECT a.* INTO STRICT v_assessment FROM sw_police.unit_emergency_redeployment_assessment a
 WHERE a.replacement_deployment_id=p_replacement_deployment_id FOR UPDATE;
 SELECT * INTO STRICT v_displaced FROM sw_police.unit_deployment
 WHERE deployment_id=v_assessment.displaced_deployment_id FOR UPDATE;
 IF p_effective_tick<v_assessment.assessed_tick OR p_effective_tick>v_assessment.review_due_tick
 OR v_displaced.status NOT IN ('acknowledged','mobilising','active','paused')
 OR NOT sw_police.bp08_command_authority_matches_unit(v_assessment.target_unit_id,p_actor_ref,p_authority_ref,p_effective_tick)
 OR NOT sw_police.bp08_command_authority_matches_unit(v_displaced.unit_id,p_actor_ref,p_authority_ref,p_effective_tick) THEN
  RAISE EXCEPTION 'emergency displacement is outside its assessment, authority or task window';
 END IF;
 SELECT event_id INTO v_event FROM sw_police.transition_bp08_unit_deployment_order(
  v_displaced.deployment_id,v_displaced.status,'reassigned',p_actor_ref,p_authority_ref,
  p_reason,p_source_ref,'emergency-displace:'||md5(p_idempotency_key),p_effective_tick
 );
 INSERT INTO sw_police.unit_emergency_redeployment_displacement(
  replacement_deployment_id,displaced_deployment_id,effective_tick,prior_status,
  actor_ref,authority_ref,reason,source_ref,source_event_id,idempotency_key
 ) VALUES(p_replacement_deployment_id,v_displaced.deployment_id,p_effective_tick,
  v_displaced.status,p_actor_ref,p_authority_ref,p_reason,p_source_ref,v_event,p_idempotency_key);
 RETURN QUERY SELECT p_replacement_deployment_id,v_displaced.deployment_id,
  'reassigned'::text,v_event,false;
END
$bp08$;

CREATE FUNCTION sw_police.record_unit_emergency_redeployment_review(
 p_replacement_deployment_id uuid,p_review_tick bigint,p_review_outcome text,
 p_next_review_due_tick bigint,p_actor_ref text,p_authority_ref text,
 p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS TABLE(review_event_id uuid,review_outcome text,
 next_review_due_tick bigint,source_event_id bigint,replayed boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_runtime
AS $bp08$
DECLARE v_assessment sw_police.unit_emergency_redeployment_assessment%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE; v_prior sw_police.unit_emergency_redeployment_review_event%ROWTYPE;
 v_due bigint; v_event bigint; v_review_id uuid:=gen_random_uuid();
BEGIN
 IF p_replacement_deployment_id IS NULL OR p_review_tick IS NULL OR p_review_tick<0
 OR p_review_outcome NOT IN ('continue','stand_down') OR p_actor_ref IS NULL
 OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$' OR p_authority_ref IS NULL
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR p_idempotency_key IS NULL THEN
  RAISE EXCEPTION 'invalid emergency redeployment review'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP08:EMERGENCY-REVIEW:'||p_idempotency_key,0));
 SELECT * INTO v_prior FROM sw_police.unit_emergency_redeployment_review_event
 WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_prior.replacement_deployment_id<>p_replacement_deployment_id
   OR v_prior.review_tick<>p_review_tick OR v_prior.review_outcome<>p_review_outcome
   OR v_prior.next_review_due_tick IS DISTINCT FROM p_next_review_due_tick
   OR v_prior.actor_ref<>p_actor_ref OR v_prior.authority_ref<>p_authority_ref
   OR v_prior.reason<>p_reason OR v_prior.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'emergency review idempotency conflict'; END IF;
  RETURN QUERY SELECT v_prior.review_event_id,v_prior.review_outcome,
   v_prior.next_review_due_tick,v_prior.source_event_id,true;
  RETURN;
 END IF;
 SELECT a.* INTO STRICT v_assessment FROM sw_police.unit_emergency_redeployment_assessment a
 WHERE a.replacement_deployment_id=p_replacement_deployment_id FOR UPDATE;
 SELECT * INTO STRICT v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=p_replacement_deployment_id FOR UPDATE;
 IF v_deployment.deployment_type<>'emergency_redeployment'
 OR v_deployment.status NOT IN ('active','paused') THEN
  RAISE EXCEPTION 'emergency review requires an active or paused replacement deployment'; END IF;
 SELECT coalesce(
  (SELECT r.next_review_due_tick FROM sw_police.unit_emergency_redeployment_review_event r
   WHERE r.replacement_deployment_id=p_replacement_deployment_id
   ORDER BY r.review_tick DESC,r.review_event_id DESC LIMIT 1),
  v_assessment.review_due_tick
 ) INTO v_due;
 IF p_review_tick<v_due OR NOT sw_police.bp08_command_authority_matches_unit(
  v_deployment.unit_id,p_actor_ref,p_authority_ref,p_review_tick) THEN
  RAISE EXCEPTION 'emergency redeployment review is not yet due or reviewer lacks command authority'; END IF;
 IF p_review_outcome='continue' AND
  (p_next_review_due_tick IS NULL OR p_next_review_due_tick<=p_review_tick) THEN
  RAISE EXCEPTION 'continued emergency redeployment requires a later timed review'; END IF;
 IF p_review_outcome='stand_down' AND p_next_review_due_tick IS NOT NULL THEN
  RAISE EXCEPTION 'stood-down emergency redeployment cannot retain a future review tick'; END IF;
 IF p_review_outcome='stand_down' THEN
  SELECT event_id INTO v_event FROM sw_police.transition_bp08_unit_deployment_order(
   p_replacement_deployment_id,v_deployment.status,'stood_down',p_actor_ref,p_authority_ref,
   p_reason,p_source_ref,'emergency-review-stand-down:'||md5(p_idempotency_key),p_review_tick
  );
 END IF;
 INSERT INTO sw_police.unit_emergency_redeployment_review_event(
  review_event_id,replacement_deployment_id,review_tick,review_outcome,
  next_review_due_tick,deployment_status_after_review,reason,actor_ref,
  authority_ref,source_ref,source_event_id,idempotency_key
 ) VALUES(v_review_id,p_replacement_deployment_id,p_review_tick,p_review_outcome,
  p_next_review_due_tick,CASE WHEN p_review_outcome='stand_down' THEN 'stood_down' ELSE v_deployment.status END,
  p_reason,p_actor_ref,p_authority_ref,p_source_ref,v_event,p_idempotency_key);
 RETURN QUERY SELECT v_review_id,p_review_outcome,p_next_review_due_tick,v_event,false;
END
$bp08$;

REVOKE ALL ON sw_police.unit_emergency_redeployment_assessment,
 sw_police.unit_emergency_redeployment_displacement,
 sw_police.unit_emergency_redeployment_review_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.unit_emergency_redeployment_assessment,
 sw_police.unit_emergency_redeployment_displacement,
 sw_police.unit_emergency_redeployment_review_event TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_unit_emergency_redeployment_assessment(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint,bigint,text,text),
 sw_police.confirm_unit_emergency_redeployment_displacement(uuid,text,text,bigint,text,text,text),
 sw_police.record_unit_emergency_redeployment_review(uuid,bigint,text,bigint,text,text,text,text,text)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_unit_emergency_redeployment_assessment(uuid,uuid,text,text,text,text,text,text,text,text,text,bigint,bigint,text,text),
 sw_police.confirm_unit_emergency_redeployment_displacement(uuid,text,text,bigint,text,text,text),
 sw_police.record_unit_emergency_redeployment_review(uuid,bigint,text,bigint,text,text,text,text,text)
 TO sw_game_command;

COMMIT;

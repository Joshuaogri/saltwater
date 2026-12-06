-- BP10 operational beat registry and deployment-linked coverage plans.
-- Geometry remains BP02-authoritative; unit remit/deployment remains BP08-authoritative.
-- This proposal records planned coverage, never proof of actual patrol presence.
-- Proposal only: not applied to Neon; acceptance testing is deferred.
BEGIN;

CREATE TABLE sw_police.patrol_beat (
 beat_id uuid PRIMARY KEY,
 beat_code text NOT NULL UNIQUE CHECK(length(btrim(beat_code)) BETWEEN 2 AND 40),
 display_name text NOT NULL CHECK(length(btrim(display_name)) BETWEEN 2 AND 120),
 canonical_area_ref text NOT NULL CHECK(length(btrim(canonical_area_ref)) BETWEEN 1 AND 200),
 boundary_version text NOT NULL CHECK(length(btrim(boundary_version)) BETWEEN 1 AND 80),
 operational_objective text NOT NULL CHECK(length(btrim(operational_objective)) BETWEEN 3 AND 1000),
 priority_band text NOT NULL CHECK(priority_band IN ('routine','elevated','high','time_limited')),
 effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
 effective_to_tick bigint,
 beat_state text NOT NULL CHECK(beat_state IN ('active','retired')),
 configuration_version text NOT NULL CHECK(length(btrim(configuration_version)) BETWEEN 1 AND 80),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 created_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 idempotency_key text NOT NULL UNIQUE,
 CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick)
);
CREATE INDEX patrol_beat_area_idx ON sw_police.patrol_beat(canonical_area_ref,boundary_version,beat_state);

CREATE TABLE sw_police.patrol_coverage_plan (
 plan_id uuid PRIMARY KEY,
 request_fingerprint text NOT NULL CHECK(length(request_fingerprint)=32),
 plan_version integer NOT NULL CHECK(plan_version>0),
 deployment_id uuid NOT NULL REFERENCES sw_police.unit_deployment(deployment_id),
 plan_state text NOT NULL CHECK(plan_state IN ('draft','active','cancelled','superseded')),
 effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
 effective_to_tick bigint,
 planning_reason text NOT NULL CHECK(length(btrim(planning_reason)) BETWEEN 3 AND 1000),
 assumptions text NOT NULL CHECK(length(btrim(assumptions)) BETWEEN 1 AND 2000),
 uncovered_areas text NOT NULL DEFAULT '',
 constraints_summary text NOT NULL DEFAULT '',
 author_actor_ref text NOT NULL CHECK(author_actor_ref ~ '^officer-person:[1-9][0-9]*$'),
 source_ref text NOT NULL CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 created_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 activation_event_id bigint UNIQUE REFERENCES sw_core.simulation_event(event_id),
 idempotency_key text NOT NULL UNIQUE,
 UNIQUE(deployment_id,plan_version),
 CHECK(effective_to_tick IS NULL OR effective_to_tick>=effective_from_tick),
 CHECK((plan_state='draft' AND activation_event_id IS NULL)
    OR (plan_state IN ('active','superseded') AND activation_event_id IS NOT NULL)
    OR plan_state='cancelled')
);
CREATE UNIQUE INDEX patrol_one_active_plan_per_deployment
 ON sw_police.patrol_coverage_plan(deployment_id) WHERE plan_state='active';

CREATE TABLE sw_police.patrol_coverage_plan_beat (
 plan_id uuid NOT NULL REFERENCES sw_police.patrol_coverage_plan(plan_id),
 beat_id uuid NOT NULL REFERENCES sw_police.patrol_beat(beat_id),
 target_order integer NOT NULL CHECK(target_order>0),
 target_presence_minutes integer NOT NULL CHECK(target_presence_minutes BETWEEN 1 AND 1440),
 coverage_objective text NOT NULL CHECK(length(btrim(coverage_objective)) BETWEEN 3 AND 500),
 checkpoint_refs text[] NOT NULL DEFAULT '{}',
 PRIMARY KEY(plan_id,beat_id),
 UNIQUE(plan_id,target_order)
);

CREATE TABLE sw_police.patrol_coverage_plan_event (
 plan_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 plan_id uuid NOT NULL REFERENCES sw_police.patrol_coverage_plan(plan_id),
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 event_kind text NOT NULL CHECK(event_kind IN ('created','activated','cancelled','superseded')),
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL
);
CREATE TRIGGER patrol_coverage_plan_event_immutable
 BEFORE UPDATE OR DELETE ON sw_police.patrol_coverage_plan_event
 FOR EACH ROW EXECUTE FUNCTION sw_police.reject_field_activity_history_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PATROL_BEAT_REGISTERED','BP10 operational patrol beat registered against canonical BP02 geography'),
 ('PATROL_COVERAGE_PLAN_CREATED','BP10 deployment-linked patrol coverage plan created'),
 ('PATROL_COVERAGE_PLAN_ACTIVATED','BP10 patrol coverage plan activated'),
 ('PATROL_COVERAGE_PLAN_CANCELLED','BP10 patrol coverage plan cancelled'),
 ('PATROL_COVERAGE_PLAN_SUPERSEDED','BP10 patrol coverage plan superseded by a later version'),
 ('PATROL_BEAT_RETIRED','BP10 operational patrol beat retired')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.register_patrol_beat(
 p_beat_id uuid,p_beat_code text,p_display_name text,p_canonical_area_ref text,
 p_boundary_version text,p_objective text,p_priority_band text,
 p_effective_from_tick bigint,p_configuration_version text,p_source_ref text,
 p_actor_ref text,p_idempotency_key text
) RETURNS TABLE(beat_id uuid,beat_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE;
 v_existing sw_police.patrol_beat%ROWTYPE;
 v_event_id bigint;
BEGIN
 IF p_beat_id IS NULL OR p_beat_code IS NULL OR length(btrim(p_beat_code)) NOT BETWEEN 2 AND 40
 OR p_display_name IS NULL OR length(btrim(p_display_name)) NOT BETWEEN 2 AND 120
 OR p_canonical_area_ref IS NULL OR length(btrim(p_canonical_area_ref)) NOT BETWEEN 1 AND 200
 OR p_boundary_version IS NULL OR length(btrim(p_boundary_version)) NOT BETWEEN 1 AND 80
 OR p_objective IS NULL OR length(btrim(p_objective)) NOT BETWEEN 3 AND 1000
 OR p_priority_band IS NULL OR p_priority_band NOT IN ('routine','elevated','high','time_limited')
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_configuration_version IS NULL OR length(btrim(p_configuration_version)) NOT BETWEEN 1 AND 80
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$' THEN
  RAISE EXCEPTION 'invalid patrol beat registration';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:BEAT:REGISTER:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.patrol_beat WHERE idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_existing.beat_id<>p_beat_id OR v_existing.beat_code<>p_beat_code
  OR v_existing.display_name<>p_display_name OR v_existing.canonical_area_ref<>p_canonical_area_ref
  OR v_existing.boundary_version<>p_boundary_version OR v_existing.operational_objective<>p_objective
  OR v_existing.priority_band<>p_priority_band OR v_existing.effective_from_tick<>p_effective_from_tick
  OR v_existing.configuration_version<>p_configuration_version OR v_existing.source_ref<>p_source_ref THEN
   RAISE EXCEPTION 'patrol beat idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.beat_id,v_existing.beat_state,v_existing.created_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_from_tick<v_runtime.world_tick THEN
  RAISE EXCEPTION 'beat registration requires running player-present simulation and current/future tick';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_BEAT_REGISTERED','police','bp10:patrol-beat:register',1,1,
  p_effective_from_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_beat_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_beat(
  beat_id,beat_code,display_name,canonical_area_ref,boundary_version,
  operational_objective,priority_band,effective_from_tick,beat_state,
  configuration_version,source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_beat_id,p_beat_code,p_display_name,p_canonical_area_ref,p_boundary_version,
  p_objective,p_priority_band,p_effective_from_tick,'active',
  p_configuration_version,p_source_ref,v_event_id,p_idempotency_key
 );
 RETURN QUERY SELECT p_beat_id,'active'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.create_patrol_coverage_plan(
 p_plan_id uuid,p_plan_version integer,p_deployment_id uuid,
 p_effective_from_tick bigint,p_effective_to_tick bigint,
 p_reason text,p_assumptions text,p_uncovered_areas text,p_constraints text,
 p_author_actor_ref text,p_source_ref text,p_idempotency_key text,
 p_targets jsonb,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_runtime sw_runtime.state%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_existing sw_police.patrol_coverage_plan%ROWTYPE;
 v_event_id bigint;
 v_fingerprint text;
 v_target jsonb;
 v_beat sw_police.patrol_beat%ROWTYPE;
 v_count integer:=0;
BEGIN
 IF p_plan_id IS NULL OR p_plan_version IS NULL OR p_plan_version<1 OR p_deployment_id IS NULL
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR p_effective_to_tick IS NOT NULL AND p_effective_to_tick<p_effective_from_tick
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_assumptions IS NULL OR length(btrim(p_assumptions)) NOT BETWEEN 1 AND 2000
 OR p_uncovered_areas IS NULL OR p_constraints IS NULL
 OR p_author_actor_ref IS NULL OR p_author_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_targets IS NULL OR jsonb_typeof(p_targets)<>'array' OR jsonb_array_length(p_targets)=0 OR jsonb_array_length(p_targets)>100
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage plan request';
 END IF;
 v_fingerprint:=md5(jsonb_build_object(
  'plan_id',p_plan_id,'plan_version',p_plan_version,'deployment_id',p_deployment_id,
  'effective_from_tick',p_effective_from_tick,'effective_to_tick',p_effective_to_tick,
  'reason',p_reason,'assumptions',p_assumptions,'uncovered_areas',p_uncovered_areas,
  'constraints',p_constraints,'author',p_author_actor_ref,'source_ref',p_source_ref,
  'targets',p_targets,'effective_tick',p_effective_tick
 )::text);
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CREATE:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.patrol_coverage_plan WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.request_fingerprint<>v_fingerprint THEN
   RAISE EXCEPTION 'coverage plan idempotency key conflicts with prior request';
  END IF;
  RETURN QUERY SELECT v_existing.plan_id,v_existing.plan_state,v_existing.created_event_id;
  RETURN;
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<p_effective_from_tick THEN
  RAISE EXCEPTION 'coverage plan requires running simulation and valid effective chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=p_deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage plan requires an active BP08 deployment';
 END IF;
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  IF NOT (v_target ? 'beat_id' AND v_target ? 'target_order'
      AND v_target ? 'target_presence_minutes' AND v_target ? 'coverage_objective')
  OR (v_target->>'target_order') !~ '^[1-9][0-9]*$'
  OR (v_target->>'target_presence_minutes') !~ '^[1-9][0-9]*$'
  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500 THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  IF jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))<>'array' THEN
   RAISE EXCEPTION 'checkpoint references must be an array';
  END IF;
  IF jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20 THEN
   RAISE EXCEPTION 'checkpoint references may contain at most 20 entries';
  END IF;
  IF EXISTS(
   SELECT 1 FROM jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)) x
   WHERE length(btrim(x)) NOT BETWEEN 1 AND 200
  ) THEN RAISE EXCEPTION 'checkpoint reference is invalid'; END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='activated'
   AND se.idempotency_key=p_idempotency_key
   AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
   AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick
 OR (v_plan.effective_to_tick IS NOT NULL AND p_effective_tick>v_plan.effective_to_tick) THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF p_effective_tick<v_prior.effective_from_tick THEN
   RAISE EXCEPTION 'replacement coverage plan cannot supersede before the active plan starts';
  END IF;
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_beat b USING(beat_id)
  WHERE pb.plan_id=p_plan_id AND (
   b.beat_state<>'active' OR b.effective_from_tick>p_effective_tick
   OR (b.effective_to_tick IS NOT NULL AND b.effective_to_tick<p_effective_tick)
  )
 ) THEN RAISE EXCEPTION 'coverage plan contains a beat that is no longer effective'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;


CREATE FUNCTION sw_police.cancel_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_plan sw_police.patrol_coverage_plan%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage cancellation request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CANCEL:'||p_idempotency_key,0));
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='cancelled'
 AND se.idempotency_key=p_idempotency_key AND pe.actor_ref=p_actor_ref
 AND pe.reason=p_reason AND pe.source_ref=p_source_ref AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN RETURN QUERY SELECT p_plan_id,v_plan.plan_state,v_event_id; RETURN; END IF;
 IF v_plan.plan_state NOT IN ('draft','active') THEN
  RAISE EXCEPTION 'only a draft or active coverage plan can be cancelled';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage cancellation requires running simulation and valid chronology';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CANCELLED','police','bp10:coverage-plan:cancel',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan
 SET plan_state='cancelled',effective_to_tick=least(coalesce(effective_to_tick,p_effective_tick),p_effective_tick)
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'cancelled',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'cancelled'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.retire_patrol_beat(
 p_beat_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(beat_id uuid,beat_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_beat sw_police.patrol_beat%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_beat_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol beat retirement request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:BEAT:RETIRE:'||p_idempotency_key,0));
 SELECT * INTO v_beat FROM sw_police.patrol_beat WHERE beat_id=p_beat_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol beat not found'; END IF;
 SELECT se.event_id INTO v_event_id FROM sw_core.simulation_event se
 WHERE se.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_beat.beat_state<>'retired' OR v_beat.effective_to_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'patrol beat retirement idempotency conflict';
  END IF;
  RETURN QUERY SELECT p_beat_id,v_beat.beat_state,v_event_id; RETURN;
 END IF;
 IF v_beat.beat_state<>'active' THEN RAISE EXCEPTION 'only an active patrol beat can be retired'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_beat.effective_from_tick THEN
  RAISE EXCEPTION 'beat retirement requires running simulation and valid chronology';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_coverage_plan cp USING(plan_id)
  WHERE pb.beat_id=p_beat_id AND cp.plan_state='active'
 ) THEN RAISE EXCEPTION 'beat is still targeted by an active coverage plan'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_BEAT_RETIRED','police','bp10:patrol-beat:retire',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_beat_id,'police_operational',5
 );
 UPDATE sw_police.patrol_beat SET beat_state='retired',effective_to_tick=p_effective_tick
 WHERE beat_id=p_beat_id;
 RETURN QUERY SELECT p_beat_id,'retired'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.current_patrol_beats(p_limit integer DEFAULT 100)
RETURNS TABLE(beat_id uuid,beat_code text,display_name text,canonical_area_ref text,
 boundary_version text,operational_objective text,priority_band text,
 effective_from_tick bigint,effective_to_tick bigint,beat_state text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT beat_id,beat_code,display_name,canonical_area_ref,boundary_version,
        operational_objective,priority_band,effective_from_tick,effective_to_tick,beat_state
 FROM sw_police.patrol_beat
 ORDER BY beat_code,beat_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 200 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.current_patrol_coverage_plans(p_deployment_id uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(plan_id uuid,plan_version integer,deployment_id uuid,plan_state text,
 effective_from_tick bigint,effective_to_tick bigint,planning_reason text,
 target_count integer,target_presence_minutes integer,uncovered_areas text,constraints_summary text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT cp.plan_id,cp.plan_version,cp.deployment_id,cp.plan_state,
        cp.effective_from_tick,cp.effective_to_tick,cp.planning_reason,
        count(pb.beat_id)::integer,coalesce(sum(pb.target_presence_minutes),0)::integer,
        cp.uncovered_areas,cp.constraints_summary
 FROM sw_police.patrol_coverage_plan cp
 LEFT JOIN sw_police.patrol_coverage_plan_beat pb USING(plan_id)
 WHERE p_deployment_id IS NULL OR cp.deployment_id=p_deployment_id
 GROUP BY cp.plan_id
 ORDER BY cp.effective_from_tick DESC,cp.plan_version DESC
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;

CREATE FUNCTION sw_police.patrol_coverage_plan_targets(p_plan_id uuid)
RETURNS TABLE(target_order integer,beat_id uuid,beat_code text,display_name text,
 canonical_area_ref text,boundary_version text,target_presence_minutes integer,
 coverage_objective text,checkpoint_refs text[])
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT pb.target_order,b.beat_id,b.beat_code,b.display_name,b.canonical_area_ref,
        b.boundary_version,pb.target_presence_minutes,pb.coverage_objective,pb.checkpoint_refs
 FROM sw_police.patrol_coverage_plan_beat pb
 JOIN sw_police.patrol_beat b USING(beat_id)
 WHERE pb.plan_id=p_plan_id
 ORDER BY pb.target_order;
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint),
 sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 IF v_plan.plan_state='active' AND EXISTS(
  SELECT 1 FROM sw_core.simulation_event se
  JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
  WHERE se.event_id=v_plan.activation_event_id AND se.idempotency_key=p_idempotency_key
    AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
    AND pe.event_kind='activated'
 ) THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_plan.activation_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='activated'
   AND se.idempotency_key=p_idempotency_key
   AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
   AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick
 OR (v_plan.effective_to_tick IS NOT NULL AND p_effective_tick>v_plan.effective_to_tick) THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF p_effective_tick<v_prior.effective_from_tick THEN
   RAISE EXCEPTION 'replacement coverage plan cannot supersede before the active plan starts';
  END IF;
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_beat b USING(beat_id)
  WHERE pb.plan_id=p_plan_id AND (
   b.beat_state<>'active' OR b.effective_from_tick>p_effective_tick
   OR (b.effective_to_tick IS NOT NULL AND b.effective_to_tick<p_effective_tick)
  )
 ) THEN RAISE EXCEPTION 'coverage plan contains a beat that is no longer effective'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;


CREATE FUNCTION sw_police.cancel_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_plan sw_police.patrol_coverage_plan%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage cancellation request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CANCEL:'||p_idempotency_key,0));
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='cancelled'
 AND se.idempotency_key=p_idempotency_key AND pe.actor_ref=p_actor_ref
 AND pe.reason=p_reason AND pe.source_ref=p_source_ref AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN RETURN QUERY SELECT p_plan_id,v_plan.plan_state,v_event_id; RETURN; END IF;
 IF v_plan.plan_state NOT IN ('draft','active') THEN
  RAISE EXCEPTION 'only a draft or active coverage plan can be cancelled';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage cancellation requires running simulation and valid chronology';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CANCELLED','police','bp10:coverage-plan:cancel',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan
 SET plan_state='cancelled',effective_to_tick=least(coalesce(effective_to_tick,p_effective_tick),p_effective_tick)
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'cancelled',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'cancelled'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.retire_patrol_beat(
 p_beat_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(beat_id uuid,beat_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_beat sw_police.patrol_beat%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_beat_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol beat retirement request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:BEAT:RETIRE:'||p_idempotency_key,0));
 SELECT * INTO v_beat FROM sw_police.patrol_beat WHERE beat_id=p_beat_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol beat not found'; END IF;
 SELECT se.event_id INTO v_event_id FROM sw_core.simulation_event se
 WHERE se.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_beat.beat_state<>'retired' OR v_beat.effective_to_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'patrol beat retirement idempotency conflict';
  END IF;
  RETURN QUERY SELECT p_beat_id,v_beat.beat_state,v_event_id; RETURN;
 END IF;
 IF v_beat.beat_state<>'active' THEN RAISE EXCEPTION 'only an active patrol beat can be retired'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_beat.effective_from_tick THEN
  RAISE EXCEPTION 'beat retirement requires running simulation and valid chronology';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_coverage_plan cp USING(plan_id)
  WHERE pb.beat_id=p_beat_id AND cp.plan_state='active'
 ) THEN RAISE EXCEPTION 'beat is still targeted by an active coverage plan'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_BEAT_RETIRED','police','bp10:patrol-beat:retire',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_beat_id,'police_operational',5
 );
 UPDATE sw_police.patrol_beat SET beat_state='retired',effective_to_tick=p_effective_tick
 WHERE beat_id=p_beat_id;
 RETURN QUERY SELECT p_beat_id,'retired'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.current_patrol_beats(p_limit integer DEFAULT 100)
RETURNS TABLE(beat_id uuid,beat_code text,display_name text,canonical_area_ref text,
 boundary_version text,operational_objective text,priority_band text,
 effective_from_tick bigint,effective_to_tick bigint,beat_state text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT beat_id,beat_code,display_name,canonical_area_ref,boundary_version,
        operational_objective,priority_band,effective_from_tick,effective_to_tick,beat_state
 FROM sw_police.patrol_beat
 ORDER BY beat_code,beat_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 200 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.current_patrol_coverage_plans(p_deployment_id uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(plan_id uuid,plan_version integer,deployment_id uuid,plan_state text,
 effective_from_tick bigint,effective_to_tick bigint,planning_reason text,
 target_count integer,target_presence_minutes integer,uncovered_areas text,constraints_summary text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT cp.plan_id,cp.plan_version,cp.deployment_id,cp.plan_state,
        cp.effective_from_tick,cp.effective_to_tick,cp.planning_reason,
        count(pb.beat_id)::integer,coalesce(sum(pb.target_presence_minutes),0)::integer,
        cp.uncovered_areas,cp.constraints_summary
 FROM sw_police.patrol_coverage_plan cp
 LEFT JOIN sw_police.patrol_coverage_plan_beat pb USING(plan_id)
 WHERE p_deployment_id IS NULL OR cp.deployment_id=p_deployment_id
 GROUP BY cp.plan_id
 ORDER BY cp.effective_from_tick DESC,cp.plan_version DESC
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;

CREATE FUNCTION sw_police.patrol_coverage_plan_targets(p_plan_id uuid)
RETURNS TABLE(target_order integer,beat_id uuid,beat_code text,display_name text,
 canonical_area_ref text,boundary_version text,target_presence_minutes integer,
 coverage_objective text,checkpoint_refs text[])
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT pb.target_order,b.beat_id,b.beat_code,b.display_name,b.canonical_area_ref,
        b.boundary_version,pb.target_presence_minutes,pb.coverage_objective,pb.checkpoint_refs
 FROM sw_police.patrol_coverage_plan_beat pb
 JOIN sw_police.patrol_beat b USING(beat_id)
 WHERE pb.plan_id=p_plan_id
 ORDER BY pb.target_order;
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint),
 sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 IF v_plan.plan_state='active' AND EXISTS(
  SELECT 1 FROM sw_core.simulation_event se
  JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
  WHERE se.event_id=v_plan.activation_event_id AND se.idempotency_key=p_idempotency_key
    AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
    AND pe.event_kind='activated'
 ) THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_plan.activation_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='activated'
   AND se.idempotency_key=p_idempotency_key
   AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
   AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick
 OR (v_plan.effective_to_tick IS NOT NULL AND p_effective_tick>v_plan.effective_to_tick) THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF p_effective_tick<v_prior.effective_from_tick THEN
   RAISE EXCEPTION 'replacement coverage plan cannot supersede before the active plan starts';
  END IF;
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_beat b USING(beat_id)
  WHERE pb.plan_id=p_plan_id AND (
   b.beat_state<>'active' OR b.effective_from_tick>p_effective_tick
   OR (b.effective_to_tick IS NOT NULL AND b.effective_to_tick<p_effective_tick)
  )
 ) THEN RAISE EXCEPTION 'coverage plan contains a beat that is no longer effective'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;


CREATE FUNCTION sw_police.cancel_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_plan sw_police.patrol_coverage_plan%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage cancellation request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CANCEL:'||p_idempotency_key,0));
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='cancelled'
 AND se.idempotency_key=p_idempotency_key AND pe.actor_ref=p_actor_ref
 AND pe.reason=p_reason AND pe.source_ref=p_source_ref AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN RETURN QUERY SELECT p_plan_id,v_plan.plan_state,v_event_id; RETURN; END IF;
 IF v_plan.plan_state NOT IN ('draft','active') THEN
  RAISE EXCEPTION 'only a draft or active coverage plan can be cancelled';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage cancellation requires running simulation and valid chronology';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CANCELLED','police','bp10:coverage-plan:cancel',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan
 SET plan_state='cancelled',effective_to_tick=least(coalesce(effective_to_tick,p_effective_tick),p_effective_tick)
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'cancelled',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'cancelled'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.retire_patrol_beat(
 p_beat_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(beat_id uuid,beat_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_beat sw_police.patrol_beat%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_beat_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol beat retirement request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:BEAT:RETIRE:'||p_idempotency_key,0));
 SELECT * INTO v_beat FROM sw_police.patrol_beat WHERE beat_id=p_beat_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol beat not found'; END IF;
 SELECT se.event_id INTO v_event_id FROM sw_core.simulation_event se
 WHERE se.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_beat.beat_state<>'retired' OR v_beat.effective_to_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'patrol beat retirement idempotency conflict';
  END IF;
  RETURN QUERY SELECT p_beat_id,v_beat.beat_state,v_event_id; RETURN;
 END IF;
 IF v_beat.beat_state<>'active' THEN RAISE EXCEPTION 'only an active patrol beat can be retired'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_beat.effective_from_tick THEN
  RAISE EXCEPTION 'beat retirement requires running simulation and valid chronology';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_coverage_plan cp USING(plan_id)
  WHERE pb.beat_id=p_beat_id AND cp.plan_state='active'
 ) THEN RAISE EXCEPTION 'beat is still targeted by an active coverage plan'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_BEAT_RETIRED','police','bp10:patrol-beat:retire',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_beat_id,'police_operational',5
 );
 UPDATE sw_police.patrol_beat SET beat_state='retired',effective_to_tick=p_effective_tick
 WHERE beat_id=p_beat_id;
 RETURN QUERY SELECT p_beat_id,'retired'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.current_patrol_beats(p_limit integer DEFAULT 100)
RETURNS TABLE(beat_id uuid,beat_code text,display_name text,canonical_area_ref text,
 boundary_version text,operational_objective text,priority_band text,
 effective_from_tick bigint,effective_to_tick bigint,beat_state text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT beat_id,beat_code,display_name,canonical_area_ref,boundary_version,
        operational_objective,priority_band,effective_from_tick,effective_to_tick,beat_state
 FROM sw_police.patrol_beat
 ORDER BY beat_code,beat_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 200 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.current_patrol_coverage_plans(p_deployment_id uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(plan_id uuid,plan_version integer,deployment_id uuid,plan_state text,
 effective_from_tick bigint,effective_to_tick bigint,planning_reason text,
 target_count integer,target_presence_minutes integer,uncovered_areas text,constraints_summary text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT cp.plan_id,cp.plan_version,cp.deployment_id,cp.plan_state,
        cp.effective_from_tick,cp.effective_to_tick,cp.planning_reason,
        count(pb.beat_id)::integer,coalesce(sum(pb.target_presence_minutes),0)::integer,
        cp.uncovered_areas,cp.constraints_summary
 FROM sw_police.patrol_coverage_plan cp
 LEFT JOIN sw_police.patrol_coverage_plan_beat pb USING(plan_id)
 WHERE p_deployment_id IS NULL OR cp.deployment_id=p_deployment_id
 GROUP BY cp.plan_id
 ORDER BY cp.effective_from_tick DESC,cp.plan_version DESC
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;

CREATE FUNCTION sw_police.patrol_coverage_plan_targets(p_plan_id uuid)
RETURNS TABLE(target_order integer,beat_id uuid,beat_code text,display_name text,
 canonical_area_ref text,boundary_version text,target_presence_minutes integer,
 coverage_objective text,checkpoint_refs text[])
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT pb.target_order,b.beat_id,b.beat_code,b.display_name,b.canonical_area_ref,
        b.boundary_version,pb.target_presence_minutes,pb.coverage_objective,pb.checkpoint_refs
 FROM sw_police.patrol_coverage_plan_beat pb
 JOIN sw_police.patrol_beat b USING(beat_id)
 WHERE pb.plan_id=p_plan_id
 ORDER BY pb.target_order;
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint),
 sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 IF v_plan.plan_state='active' AND EXISTS(
  SELECT 1 FROM sw_core.simulation_event se
  JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
  WHERE se.event_id=v_plan.activation_event_id AND se.idempotency_key=p_idempotency_key
    AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
    AND pe.event_kind='activated'
 ) THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_plan.activation_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='activated'
   AND se.idempotency_key=p_idempotency_key
   AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
   AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick
 OR (v_plan.effective_to_tick IS NOT NULL AND p_effective_tick>v_plan.effective_to_tick) THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF p_effective_tick<v_prior.effective_from_tick THEN
   RAISE EXCEPTION 'replacement coverage plan cannot supersede before the active plan starts';
  END IF;
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_beat b USING(beat_id)
  WHERE pb.plan_id=p_plan_id AND (
   b.beat_state<>'active' OR b.effective_from_tick>p_effective_tick
   OR (b.effective_to_tick IS NOT NULL AND b.effective_to_tick<p_effective_tick)
  )
 ) THEN RAISE EXCEPTION 'coverage plan contains a beat that is no longer effective'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;


CREATE FUNCTION sw_police.cancel_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_plan sw_police.patrol_coverage_plan%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage cancellation request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CANCEL:'||p_idempotency_key,0));
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id
 FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='cancelled'
 AND se.idempotency_key=p_idempotency_key AND pe.actor_ref=p_actor_ref
 AND pe.reason=p_reason AND pe.source_ref=p_source_ref AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN RETURN QUERY SELECT p_plan_id,v_plan.plan_state,v_event_id; RETURN; END IF;
 IF v_plan.plan_state NOT IN ('draft','active') THEN
  RAISE EXCEPTION 'only a draft or active coverage plan can be cancelled';
 END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage cancellation requires running simulation and valid chronology';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CANCELLED','police','bp10:coverage-plan:cancel',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan
 SET plan_state='cancelled',effective_to_tick=least(coalesce(effective_to_tick,p_effective_tick),p_effective_tick)
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'cancelled',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'cancelled'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.retire_patrol_beat(
 p_beat_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(beat_id uuid,beat_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE v_beat sw_police.patrol_beat%ROWTYPE; v_runtime sw_runtime.state%ROWTYPE; v_event_id bigint;
BEGIN
 IF p_beat_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol beat retirement request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:BEAT:RETIRE:'||p_idempotency_key,0));
 SELECT * INTO v_beat FROM sw_police.patrol_beat WHERE beat_id=p_beat_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol beat not found'; END IF;
 SELECT se.event_id INTO v_event_id FROM sw_core.simulation_event se
 WHERE se.idempotency_key=p_idempotency_key;
 IF FOUND THEN
  IF v_beat.beat_state<>'retired' OR v_beat.effective_to_tick<>p_effective_tick THEN
   RAISE EXCEPTION 'patrol beat retirement idempotency conflict';
  END IF;
  RETURN QUERY SELECT p_beat_id,v_beat.beat_state,v_event_id; RETURN;
 END IF;
 IF v_beat.beat_state<>'active' THEN RAISE EXCEPTION 'only an active patrol beat can be retired'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_beat.effective_from_tick THEN
  RAISE EXCEPTION 'beat retirement requires running simulation and valid chronology';
 END IF;
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan_beat pb
  JOIN sw_police.patrol_coverage_plan cp USING(plan_id)
  WHERE pb.beat_id=p_beat_id AND cp.plan_state='active'
 ) THEN RAISE EXCEPTION 'beat is still targeted by an active coverage plan'; END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_BEAT_RETIRED','police','bp10:patrol-beat:retire',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_beat_id,'police_operational',5
 );
 UPDATE sw_police.patrol_beat SET beat_state='retired',effective_to_tick=p_effective_tick
 WHERE beat_id=p_beat_id;
 RETURN QUERY SELECT p_beat_id,'retired'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.current_patrol_beats(p_limit integer DEFAULT 100)
RETURNS TABLE(beat_id uuid,beat_code text,display_name text,canonical_area_ref text,
 boundary_version text,operational_objective text,priority_band text,
 effective_from_tick bigint,effective_to_tick bigint,beat_state text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT beat_id,beat_code,display_name,canonical_area_ref,boundary_version,
        operational_objective,priority_band,effective_from_tick,effective_to_tick,beat_state
 FROM sw_police.patrol_beat
 ORDER BY beat_code,beat_id
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 200 THEN p_limit ELSE 100 END;
$bp10$;

CREATE FUNCTION sw_police.current_patrol_coverage_plans(p_deployment_id uuid DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(plan_id uuid,plan_version integer,deployment_id uuid,plan_state text,
 effective_from_tick bigint,effective_to_tick bigint,planning_reason text,
 target_count integer,target_presence_minutes integer,uncovered_areas text,constraints_summary text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT cp.plan_id,cp.plan_version,cp.deployment_id,cp.plan_state,
        cp.effective_from_tick,cp.effective_to_tick,cp.planning_reason,
        count(pb.beat_id)::integer,coalesce(sum(pb.target_presence_minutes),0)::integer,
        cp.uncovered_areas,cp.constraints_summary
 FROM sw_police.patrol_coverage_plan cp
 LEFT JOIN sw_police.patrol_coverage_plan_beat pb USING(plan_id)
 WHERE p_deployment_id IS NULL OR cp.deployment_id=p_deployment_id
 GROUP BY cp.plan_id
 ORDER BY cp.effective_from_tick DESC,cp.plan_version DESC
 LIMIT CASE WHEN p_limit BETWEEN 1 AND 100 THEN p_limit ELSE 50 END;
$bp10$;

CREATE FUNCTION sw_police.patrol_coverage_plan_targets(p_plan_id uuid)
RETURNS TABLE(target_order integer,beat_id uuid,beat_code text,display_name text,
 canonical_area_ref text,boundary_version text,target_presence_minutes integer,
 coverage_objective text,checkpoint_refs text[])
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp10$
 SELECT pb.target_order,b.beat_id,b.beat_code,b.display_name,b.canonical_area_ref,
        b.boundary_version,pb.target_presence_minutes,pb.coverage_objective,pb.checkpoint_refs
 FROM sw_police.patrol_coverage_plan_beat pb
 JOIN sw_police.patrol_beat b USING(beat_id)
 WHERE pb.plan_id=p_plan_id
 ORDER BY pb.target_order;
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint),
 sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;

  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500
  OR CASE WHEN jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))='array'
       THEN jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20
       ELSE true END THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  SELECT * INTO v_beat FROM sw_police.patrol_beat
  WHERE beat_id=(v_target->>'beat_id')::uuid AND beat_state='active'
    AND effective_from_tick<=p_effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=p_effective_from_tick);
  IF NOT FOUND THEN RAISE EXCEPTION 'coverage plan references inactive or out-of-date beat'; END IF;
  v_count:=v_count+1;
 END LOOP;
 IF (SELECT count(DISTINCT (value->>'target_order')::integer)
     FROM jsonb_array_elements(p_targets))<>v_count
 OR (SELECT count(DISTINCT (value->>'beat_id')::uuid)
     FROM jsonb_array_elements(p_targets))<>v_count THEN
  RAISE EXCEPTION 'coverage plan target order and beat references must be unique';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_CREATED','police','bp10:coverage-plan:create',1,1,
  p_effective_tick,0,p_idempotency_key,p_author_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 INSERT INTO sw_police.patrol_coverage_plan(
  plan_id,request_fingerprint,plan_version,deployment_id,plan_state,effective_from_tick,effective_to_tick,
  planning_reason,assumptions,uncovered_areas,constraints_summary,author_actor_ref,
  source_ref,created_event_id,idempotency_key
 ) VALUES (
  p_plan_id,v_fingerprint,p_plan_version,p_deployment_id,'draft',p_effective_from_tick,p_effective_to_tick,
  p_reason,p_assumptions,p_uncovered_areas,p_constraints,p_author_actor_ref,
  p_source_ref,v_event_id,p_idempotency_key
 );
 FOR v_target IN SELECT value FROM jsonb_array_elements(p_targets) LOOP
  INSERT INTO sw_police.patrol_coverage_plan_beat(
   plan_id,beat_id,target_order,target_presence_minutes,coverage_objective,checkpoint_refs
  ) VALUES (
   p_plan_id,(v_target->>'beat_id')::uuid,(v_target->>'target_order')::integer,
   (v_target->>'target_presence_minutes')::integer,v_target->>'coverage_objective',
   ARRAY(SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)))
  );
 END LOOP;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES (p_plan_id,v_event_id,'created',p_effective_tick,p_author_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'draft'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.activate_patrol_coverage_plan(
 p_plan_id uuid,p_actor_ref text,p_reason text,p_source_ref text,
 p_idempotency_key text,p_effective_tick bigint
) RETURNS TABLE(plan_id uuid,plan_state text,event_id bigint)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_core,sw_runtime
AS $bp10$
DECLARE
 v_plan sw_police.patrol_coverage_plan%ROWTYPE;
 v_deployment sw_police.unit_deployment%ROWTYPE;
 v_runtime sw_runtime.state%ROWTYPE;
 v_event_id bigint;
 v_prior sw_police.patrol_coverage_plan%ROWTYPE;
 v_prior_event_id bigint;
BEGIN
 IF p_plan_id IS NULL OR p_actor_ref IS NULL OR p_actor_ref !~ '^officer-person:[1-9][0-9]*$'
 OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 3 AND 1000
 OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
 OR p_idempotency_key IS NULL OR p_idempotency_key !~ '^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$'
 OR p_effective_tick IS NULL OR p_effective_tick<0 THEN
  RAISE EXCEPTION 'invalid patrol coverage activation request';
 END IF;
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan WHERE plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 IF v_plan.plan_state='active' AND EXISTS(
  SELECT 1 FROM sw_core.simulation_event se
  JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
  WHERE se.event_id=v_plan.activation_event_id AND se.idempotency_key=p_idempotency_key
    AND pe.actor_ref=p_actor_ref AND pe.reason=p_reason AND pe.source_ref=p_source_ref
    AND pe.event_kind='activated'
 ) THEN
  RETURN QUERY SELECT v_plan.plan_id,v_plan.plan_state,v_plan.activation_event_id;
  RETURN;
 END IF;
 IF v_plan.plan_state<>'draft' THEN RAISE EXCEPTION 'only a draft coverage plan can be activated'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage activation requires running simulation and valid chronology';
 END IF;
 SELECT * INTO v_deployment FROM sw_police.unit_deployment
 WHERE deployment_id=v_plan.deployment_id FOR UPDATE;
 IF NOT FOUND OR v_deployment.status<>'active' THEN
  RAISE EXCEPTION 'coverage activation requires active BP08 deployment';
 END IF;
 SELECT * INTO v_prior FROM sw_police.patrol_coverage_plan
 WHERE deployment_id=v_plan.deployment_id AND plan_state='active'
 FOR UPDATE;
 IF FOUND THEN
  IF v_plan.plan_version<=v_prior.plan_version THEN
   RAISE EXCEPTION 'replacement coverage plan version must exceed the active plan version';
  END IF;
  v_prior_event_id:=sw_runtime.submit_event_work(
   'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
   p_effective_tick,0,left(p_idempotency_key,110)||':supersede',p_actor_ref,'bp10',
   p_source_ref,NULL,v_prior.plan_id,'police_operational',5
  );
  UPDATE sw_police.patrol_coverage_plan
  SET plan_state='superseded',effective_to_tick=p_effective_tick
  WHERE plan_id=v_prior.plan_id;
  INSERT INTO sw_police.patrol_coverage_plan_event(
   plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
  ) VALUES(v_prior.plan_id,v_prior_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_police.patrol_coverage_plan_beat WHERE plan_id=p_plan_id) THEN
  RAISE EXCEPTION 'coverage plan has no beat targets';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_ACTIVATED','police','bp10:coverage-plan:activate',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan SET plan_state='active',activation_event_id=v_event_id
 WHERE plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'activated',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'active'::text,v_event_id;
END
$bp10$;

REVOKE ALL ON TABLE sw_police.patrol_beat,sw_police.patrol_coverage_plan,
 sw_police.patrol_coverage_plan_beat,sw_police.patrol_coverage_plan_event
 FROM PUBLIC,sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.register_patrol_beat(uuid,text,text,text,text,text,text,bigint,text,text,text,text),
 sw_police.create_patrol_coverage_plan(uuid,integer,uuid,bigint,bigint,text,text,text,text,text,text,text,jsonb,bigint),
 sw_police.activate_patrol_coverage_plan(uuid,text,text,text,text,bigint)
 TO sw_game_command;

COMMIT;

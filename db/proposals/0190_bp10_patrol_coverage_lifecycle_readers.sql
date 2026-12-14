-- BP10 coverage-plan lifecycle, version integrity and bounded read models.
BEGIN;

ALTER TABLE sw_police.patrol_coverage_plan
 ADD COLUMN request_fingerprint text;

UPDATE sw_police.patrol_coverage_plan cp
SET request_fingerprint=md5(jsonb_build_object(
 'plan_id',cp.plan_id,'plan_version',cp.plan_version,'deployment_id',cp.deployment_id,
 'effective_from_tick',cp.effective_from_tick,'effective_to_tick',cp.effective_to_tick,
 'reason',cp.planning_reason,'assumptions',cp.assumptions,'uncovered_areas',cp.uncovered_areas,
 'constraints',cp.constraints_summary,'author',cp.author_actor_ref,'source_ref',cp.source_ref,
 'targets',coalesce((
  SELECT jsonb_agg(jsonb_build_object(
   'beat_id',pb.beat_id,'target_order',pb.target_order,
   'target_presence_minutes',pb.target_presence_minutes,
   'coverage_objective',pb.coverage_objective,'checkpoint_refs',pb.checkpoint_refs
  ) ORDER BY pb.target_order)
  FROM sw_police.patrol_coverage_plan_beat pb WHERE pb.plan_id=cp.plan_id
 ),'[]'::jsonb)
)::text);

ALTER TABLE sw_police.patrol_coverage_plan
 ALTER COLUMN request_fingerprint SET NOT NULL,
 ADD CONSTRAINT patrol_coverage_plan_fingerprint_check CHECK(length(request_fingerprint)=32);

CREATE UNIQUE INDEX patrol_coverage_plan_deployment_version_uq
 ON sw_police.patrol_coverage_plan(deployment_id,plan_version);

CREATE FUNCTION sw_police.guard_patrol_coverage_plan_version()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog,sw_police
AS $bp10$
BEGIN
 IF EXISTS(
  SELECT 1 FROM sw_police.patrol_coverage_plan p
  WHERE p.deployment_id=NEW.deployment_id AND p.plan_version>=NEW.plan_version
 ) THEN
  RAISE EXCEPTION 'patrol coverage plan version must increase for each deployment';
 END IF;
 RETURN NEW;
END
$bp10$;
CREATE TRIGGER patrol_coverage_plan_version_guard
BEFORE INSERT ON sw_police.patrol_coverage_plan
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_patrol_coverage_plan_version();
REVOKE ALL ON FUNCTION sw_police.guard_patrol_coverage_plan_version()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

DO $bp10$
DECLARE r record;
BEGIN
 FOR r IN
  SELECT conname,pg_get_constraintdef(oid) AS definition
  FROM pg_constraint
  WHERE conrelid='sw_police.patrol_coverage_plan'::regclass AND contype='c'
 LOOP
  IF r.definition LIKE '%plan_state%' AND r.definition LIKE '%activation_event_id%' THEN
   EXECUTE format('ALTER TABLE sw_police.patrol_coverage_plan DROP CONSTRAINT %I',r.conname);
  END IF;
 END LOOP;
END
$bp10$;
ALTER TABLE sw_police.patrol_coverage_plan
 ADD CONSTRAINT patrol_coverage_plan_activation_state_check
 CHECK(
  (plan_state='draft' AND activation_event_id IS NULL)
  OR (plan_state='active' AND activation_event_id IS NOT NULL)
  OR (plan_state='superseded' AND activation_event_id IS NOT NULL)
  OR plan_state='cancelled'
 );

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PATROL_COVERAGE_PLAN_SUPERSEDED','BP10 patrol coverage plan superseded by a newer version'),
 ('PATROL_BEAT_RETIRED','BP10 operational patrol beat retired')
ON CONFLICT(event_code) DO NOTHING;

CREATE OR REPLACE FUNCTION sw_police.create_patrol_coverage_plan(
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
 v_checkpoint text;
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
  'targets',(SELECT coalesce(jsonb_agg(jsonb_build_object(
    'beat_id',(t.value->>'beat_id')::uuid,
    'target_order',(t.value->>'target_order')::integer,
    'target_presence_minutes',(t.value->>'target_presence_minutes')::integer,
    'coverage_objective',t.value->>'coverage_objective',
    'checkpoint_refs',coalesce(t.value->'checkpoint_refs','[]'::jsonb)
   ) ORDER BY (t.value->>'target_order')::integer),'[]'::jsonb)
   FROM jsonb_array_elements(p_targets) t(value))
 )::text);
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:CREATE:'||p_idempotency_key,0));
 SELECT * INTO v_existing FROM sw_police.patrol_coverage_plan WHERE idempotency_key=p_idempotency_key FOR UPDATE;
 IF FOUND THEN
  IF v_existing.request_fingerprint<>v_fingerprint
  OR NOT EXISTS(
   SELECT 1 FROM sw_core.simulation_event se
   WHERE se.event_id=v_existing.created_event_id AND se.world_tick=p_effective_tick
  ) THEN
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
  OR (v_target->>'target_presence_minutes') !~ '^(0|[1-9][0-9]*)$'
  OR length(btrim(v_target->>'coverage_objective')) NOT BETWEEN 3 AND 500 THEN
   RAISE EXCEPTION 'invalid patrol coverage target structure';
  END IF;
  IF jsonb_typeof(coalesce(v_target->'checkpoint_refs','[]'::jsonb))<>'array' THEN
   RAISE EXCEPTION 'checkpoint references must be an array';
  END IF;
  IF jsonb_array_length(coalesce(v_target->'checkpoint_refs','[]'::jsonb))>20 THEN
   RAISE EXCEPTION 'checkpoint references may contain at most 20 entries';
  END IF;
  IF EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(v_target->'checkpoint_refs','[]'::jsonb)) x(value)
            WHERE jsonb_typeof(x.value)<>'string'
               OR length(btrim(x.value #>> '{}')) NOT BETWEEN 1 AND 200) THEN
   RAISE EXCEPTION 'checkpoint reference is invalid';
  END IF;
  FOR v_checkpoint IN SELECT jsonb_array_elements_text(coalesce(v_target->'checkpoint_refs','[]'::jsonb)) LOOP
   PERFORM sw_runtime.resolve_bp02_location(v_checkpoint);
  END LOOP;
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



CREATE FUNCTION sw_police.guard_patrol_beat_canonical_area()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_police
AS $bp10$
BEGIN
 IF NEW.canonical_area_ref !~ '^bp02:(bp02_district|bp02_neighbourhood):' THEN
  RAISE EXCEPTION 'patrol beat area must reference a canonical BP02 district or neighbourhood';
 END IF;
 PERFORM sw_runtime.resolve_bp02_location(NEW.canonical_area_ref);
 RETURN NEW;
END
$bp10$;
CREATE TRIGGER patrol_beat_canonical_area_guard
BEFORE INSERT OR UPDATE OF canonical_area_ref,boundary_version ON sw_police.patrol_beat
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_patrol_beat_canonical_area();

CREATE FUNCTION sw_police.guard_patrol_coverage_checkpoint_refs()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_runtime,sw_police
AS $bp10$
DECLARE v_checkpoint text;
BEGIN
 FOREACH v_checkpoint IN ARRAY coalesce(NEW.checkpoint_refs,ARRAY[]::text[]) LOOP
  PERFORM sw_runtime.resolve_bp02_location(v_checkpoint);
 END LOOP;
 RETURN NEW;
END
$bp10$;
CREATE TRIGGER patrol_coverage_checkpoint_bp02_guard
BEFORE INSERT OR UPDATE OF checkpoint_refs ON sw_police.patrol_coverage_plan_beat
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_patrol_coverage_checkpoint_refs();

REVOKE ALL ON FUNCTION sw_police.guard_patrol_beat_canonical_area(),
 sw_police.guard_patrol_coverage_checkpoint_refs()
 FROM PUBLIC,sw_game_readonly,sw_game_command;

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
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan cp WHERE cp.plan_id=p_plan_id FOR UPDATE;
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
 UPDATE sw_police.patrol_coverage_plan AS cp
 SET plan_state='cancelled',effective_to_tick=least(coalesce(cp.effective_to_tick,p_effective_tick),p_effective_tick)
 WHERE cp.plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'cancelled',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'cancelled'::text,v_event_id;
END
$bp10$;

CREATE FUNCTION sw_police.supersede_patrol_coverage_plan(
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
  RAISE EXCEPTION 'invalid patrol coverage supersession request';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP10:COVERAGE:SUPERSEDE:'||p_idempotency_key,0));
 SELECT * INTO v_plan FROM sw_police.patrol_coverage_plan cp WHERE cp.plan_id=p_plan_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'patrol coverage plan not found'; END IF;
 SELECT se.event_id INTO v_event_id FROM sw_core.simulation_event se
 JOIN sw_police.patrol_coverage_plan_event pe ON pe.source_event_id=se.event_id
 WHERE pe.plan_id=p_plan_id AND pe.event_kind='superseded'
 AND se.idempotency_key=p_idempotency_key AND pe.actor_ref=p_actor_ref
 AND pe.reason=p_reason AND pe.source_ref=p_source_ref AND pe.effective_tick=p_effective_tick;
 IF FOUND THEN RETURN QUERY SELECT p_plan_id,v_plan.plan_state,v_event_id; RETURN; END IF;
 IF v_plan.plan_state<>'active' THEN RAISE EXCEPTION 'only an active coverage plan can be superseded'; END IF;
 SELECT * INTO v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
 IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present
 OR p_effective_tick<v_runtime.world_tick OR p_effective_tick<v_plan.effective_from_tick THEN
  RAISE EXCEPTION 'coverage supersession requires running simulation and valid chronology';
 END IF;
 v_event_id:=sw_runtime.submit_event_work(
  'PATROL_COVERAGE_PLAN_SUPERSEDED','police','bp10:coverage-plan:supersede',1,1,
  p_effective_tick,0,p_idempotency_key,p_actor_ref,'bp10',
  p_source_ref,NULL,p_plan_id,'police_operational',5
 );
 UPDATE sw_police.patrol_coverage_plan AS cp
 SET plan_state='superseded',effective_to_tick=p_effective_tick
 WHERE cp.plan_id=p_plan_id;
 INSERT INTO sw_police.patrol_coverage_plan_event(
  plan_id,source_event_id,event_kind,effective_tick,actor_ref,reason,source_ref
 ) VALUES(p_plan_id,v_event_id,'superseded',p_effective_tick,p_actor_ref,p_reason,p_source_ref);
 RETURN QUERY SELECT p_plan_id,'superseded'::text,v_event_id;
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
 SELECT * INTO v_beat FROM sw_police.patrol_beat b WHERE b.beat_id=p_beat_id FOR UPDATE;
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
 UPDATE sw_police.patrol_beat AS b SET beat_state='retired',effective_to_tick=p_effective_tick
 WHERE b.beat_id=p_beat_id;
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

REVOKE ALL ON FUNCTION sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.supersede_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint),
 sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.cancel_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.supersede_patrol_coverage_plan(uuid,text,text,text,text,bigint),
 sw_police.retire_patrol_beat(uuid,text,text,text,text,bigint)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.current_patrol_beats(integer),
 sw_police.current_patrol_coverage_plans(uuid,integer),
 sw_police.patrol_coverage_plan_targets(uuid)
 TO sw_game_readonly,sw_game_command;

COMMIT;

-- BP09 versioned model-level operational policy catalogue.
-- No policy values are seeded: approved values must be supplied by BP30/BP44.
-- Proposal only; not applied to Neon and not acceptance-tested.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('RESOURCE_MODEL_POLICY_VERSIONED','Approved resource model operating policy version recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE TABLE sw_police.resource_model_operating_policy (
 policy_id text PRIMARY KEY,
 resource_model_id text NOT NULL REFERENCES sw_police.resource_model(resource_model_id),
 policy_version integer NOT NULL CHECK(policy_version>0),
 effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
 effective_to_tick bigint,
 inspection_interval_ticks bigint,
 preventive_maintenance_interval_ticks bigint,
 maximum_service_life_ticks bigint,
 required_qualification_ref text,
 permitted_task_scopes text[] NOT NULL DEFAULT '{}',
 restricted_use boolean NOT NULL,
 sensitivity_class text NOT NULL,
 approval_ref text NOT NULL,
 policy_reason text NOT NULL CHECK(length(btrim(policy_reason))>=20),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
 UNIQUE(resource_model_id,policy_version),
 CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick),
 CHECK(inspection_interval_ticks IS NULL OR inspection_interval_ticks>0),
 CHECK(preventive_maintenance_interval_ticks IS NULL OR preventive_maintenance_interval_ticks>0),
 CHECK(maximum_service_life_ticks IS NULL OR maximum_service_life_ticks>0),
 CHECK(cardinality(permitted_task_scopes)<=100)
);
CREATE UNIQUE INDEX resource_model_policy_one_open_version
 ON sw_police.resource_model_operating_policy(resource_model_id)
 WHERE effective_to_tick IS NULL;
CREATE INDEX resource_model_policy_effective_idx
 ON sw_police.resource_model_operating_policy(resource_model_id,effective_from_tick DESC);

CREATE FUNCTION sw_police.reject_resource_model_policy_mutation()
RETURNS trigger LANGUAGE plpgsql AS $policy$
BEGIN
 IF TG_OP='UPDATE'
  AND OLD.effective_to_tick IS NULL AND NEW.effective_to_tick IS NOT NULL
  AND (to_jsonb(NEW)-'effective_to_tick')=(to_jsonb(OLD)-'effective_to_tick') THEN
  RETURN NEW;
 END IF;
 RAISE EXCEPTION 'resource model policy versions are immutable; only one-time supersession closure is permitted';
END
$policy$;
CREATE TRIGGER resource_model_policy_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_model_operating_policy
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_model_policy_mutation();

CREATE FUNCTION sw_police.publish_resource_model_policy(
 p_policy_id text,p_resource_model_id text,p_policy_version integer,
 p_effective_from_tick bigint,p_inspection_interval_ticks bigint,
 p_preventive_maintenance_interval_ticks bigint,p_maximum_service_life_ticks bigint,
 p_required_qualification_ref text,p_permitted_task_scopes text[],
 p_restricted_use boolean,p_sensitivity_class text,p_approval_ref text,
 p_policy_reason text,p_actor_ref text,p_decision_id text,p_source_ref text,
 p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $publish_policy$
DECLARE
 v_tick bigint; v_model sw_police.resource_model%ROWTYPE;
 v_current sw_police.resource_model_operating_policy%ROWTYPE;
 v_event_type smallint; v_event_id bigint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attrs jsonb;
BEGIN
 IF length(btrim(coalesce(p_policy_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_resource_model_id,''))) NOT BETWEEN 1 AND 160
 OR p_policy_version IS NULL OR p_policy_version<1
 OR p_effective_from_tick IS NULL OR p_effective_from_tick<0
 OR (p_inspection_interval_ticks IS NOT NULL AND p_inspection_interval_ticks<=0)
 OR (p_preventive_maintenance_interval_ticks IS NOT NULL AND p_preventive_maintenance_interval_ticks<=0)
 OR (p_maximum_service_life_ticks IS NOT NULL AND p_maximum_service_life_ticks<=0)
 OR p_restricted_use IS NULL
 OR length(btrim(coalesce(p_sensitivity_class,''))) NOT BETWEEN 1 AND 100
 OR length(btrim(coalesce(p_approval_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_policy_reason,''))) NOT BETWEEN 20 AND 1000
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180
 OR coalesce(cardinality(p_permitted_task_scopes),0)>100 THEN
  RAISE EXCEPTION 'model policy requires valid version, effective time, limits, scope, approval and provenance';
 END IF;
 IF EXISTS(SELECT 1 FROM unnest(coalesce(p_permitted_task_scopes,'{}'::text[])) s
  WHERE length(btrim(s)) NOT BETWEEN 1 AND 100) THEN
  RAISE EXCEPTION 'permitted task scopes must be non-empty bounded identifiers';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:MODEL_POLICY:'||p_idempotency_key,9013));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 IF p_effective_from_tick<v_tick THEN
  RAISE EXCEPTION 'new model policy cannot be backdated';
 END IF;
 v_attrs:=jsonb_build_object('operation','bp09_publish_model_policy',
  'policy_id',p_policy_id,'resource_model_id',p_resource_model_id,
  'policy_version',p_policy_version,'effective_from_tick',p_effective_from_tick,
  'inspection_interval_ticks',p_inspection_interval_ticks,
  'preventive_maintenance_interval_ticks',p_preventive_maintenance_interval_ticks,
  'maximum_service_life_ticks',p_maximum_service_life_ticks,
  'required_qualification_ref',p_required_qualification_ref,
  'permitted_task_scopes',coalesce(to_jsonb(p_permitted_task_scopes),'[]'::jsonb),
  'restricted_use',p_restricted_use,'sensitivity_class',p_sensitivity_class,
  'approval_ref',p_approval_ref,'policy_reason',p_policy_reason,
  'actor_ref',p_actor_ref,'decision_id',p_decision_id);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:MODEL_POLICY:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attrs THEN
   RAISE EXCEPTION 'model policy idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,
  'resource.model.policy.publish','resource_model',p_resource_model_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit model policy publication';
 END IF;
 SELECT * INTO STRICT v_model FROM sw_police.resource_model
 WHERE resource_model_id=p_resource_model_id FOR UPDATE;
 SELECT * INTO v_current FROM sw_police.resource_model_operating_policy
 WHERE resource_model_id=p_resource_model_id AND effective_to_tick IS NULL
 FOR UPDATE;
 IF FOUND THEN
  IF p_policy_version<>v_current.policy_version+1
   OR p_effective_from_tick<=v_current.effective_from_tick THEN
   RAISE EXCEPTION 'policy version must increment by one and take effect after current version';
  END IF;
 ELSE
  IF p_policy_version<>1 THEN
   RAISE EXCEPTION 'first model policy version must be 1';
  END IF;
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='RESOURCE_MODEL_POLICY_VERSIONED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,
  subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'resource_model',
  NULL,p_resource_model_id,p_source_ref,v_attrs,'BP09:MODEL_POLICY:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 IF v_current.policy_id IS NOT NULL THEN
  UPDATE sw_police.resource_model_operating_policy
   SET effective_to_tick=p_effective_from_tick
   WHERE policy_id=v_current.policy_id;
 END IF;
 INSERT INTO sw_police.resource_model_operating_policy(
  policy_id,resource_model_id,policy_version,effective_from_tick,
  inspection_interval_ticks,preventive_maintenance_interval_ticks,
  maximum_service_life_ticks,required_qualification_ref,permitted_task_scopes,
  restricted_use,sensitivity_class,approval_ref,policy_reason,actor_ref,
  decision_id,source_ref,source_event_id
 ) VALUES(p_policy_id,p_resource_model_id,p_policy_version,p_effective_from_tick,
  p_inspection_interval_ticks,p_preventive_maintenance_interval_ticks,
  p_maximum_service_life_ticks,p_required_qualification_ref,
  coalesce(p_permitted_task_scopes,'{}'::text[]),p_restricted_use,
  p_sensitivity_class,p_approval_ref,p_policy_reason,p_actor_ref,
  p_decision_id,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$publish_policy$;

CREATE VIEW sw_police.resource_model_effective_policy AS
SELECT p.* FROM sw_police.resource_model_operating_policy p
CROSS JOIN sw_runtime.state s
WHERE s.singleton=1 AND p.effective_from_tick<=s.world_tick
 AND (p.effective_to_tick IS NULL OR s.world_tick<p.effective_to_tick);

REVOKE ALL ON sw_police.resource_model_operating_policy FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_model_operating_policy,
 sw_police.resource_model_effective_policy TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.publish_resource_model_policy(
 text,text,integer,bigint,bigint,bigint,bigint,text,text[],boolean,text,
 text,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.publish_resource_model_policy(
 text,text,integer,bigint,bigint,bigint,bigint,text,text[],boolean,text,
 text,text,text,text,text,text
) TO sw_game_command;
COMMENT ON FUNCTION sw_police.publish_resource_model_policy(
 text,text,integer,bigint,bigint,bigint,bigint,text,text[],boolean,text,
 text,text,text,text,text,text
) IS 'Publishes immutable, versioned BP09 model operating policy using explicit BP30 approval and BP37 simulation time. It seeds no assumed standards or catalogue values.';
COMMIT;

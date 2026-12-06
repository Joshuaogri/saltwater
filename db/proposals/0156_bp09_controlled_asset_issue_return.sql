-- BP09 controlled issue and return for serialized unit-pool assets.
-- Proposal only. Not a production migration and not applied to Neon.
-- Custodian identity is an existing BP06 personnel record; acti_e unit
-- membership is _erified against BP08 at the current BP37 world tick.
BEGIN;

CREATE TABLE sw_police.resource_asset_custody (
  custody_id text PRIMARY KEY,
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  unit_id text NOT NULL REFERENCES sw_police.unit_profile(unit_id),
  custodian_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  issued_tick bigint NOT NULL CHECK(issued_tick>=0),
  issued_by_ref text NOT NULL,
  issue_decision_id text NOT NULL,
  issue_reason text NOT NULL,
  issue_source_ref text NOT NULL,
  return_location_ref text NOT NULL,
  issue_e_ent_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_e_ent(e_ent_id),
  returned_tick bigint,
  returned_by_ref text,
  return_decision_id text,
  return_reason text,
  return_source_ref text,
  return_e_ent_id bigint UNIQUE REFERENCES sw_core.simulation_e_ent(e_ent_id),
  CHECK (
    (returned_tick IS NULL AND returned_by_ref IS NULL AND return_decision_id IS NULL
      AND return_reason IS NULL AND return_source_ref IS NULL AND return_e_ent_id IS NULL)
    OR
    (returned_tick IS NOT NULL AND returned_by_ref IS NOT NULL AND return_decision_id IS NOT NULL
      AND return_reason IS NOT NULL AND return_source_ref IS NOT NULL AND return_e_ent_id IS NOT NULL
      AND returned_tick>=issued_tick)
  )
);
CREATE UNIQUE INDEX resource_asset_one_open_custody
  ON sw_police.resource_asset_custody(asset_id) WHERE returned_tick IS NULL;
CREATE INDEX resource_custody_person_history_idx
  ON sw_police.resource_asset_custody(custodian_personnel_id,issued_tick DESC);

CREATE TABLE sw_police.resource_asset_custody_e_ent (
  custody_e_ent_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  custody_id text NOT NULL REFERENCES sw_police.resource_asset_custody(custody_id),
  asset_id text NOT NULL REFERENCES sw_police.resource_asset(asset_id),
  e_ent_kind text NOT NULL CHECK(e_ent_kind IN ('issued','returned')),
  effecti_e_tick bigint NOT NULL CHECK(effecti_e_tick>=0),
  actor_ref text NOT NULL,
  authority_decision_id text NOT NULL,
  reason text NOT NULL,
  source_ref text NOT NULL,
  source_e_ent_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_e_ent(e_ent_id),
  created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX resource_asset_custody_e_ent_history_idx
  ON sw_police.resource_asset_custody_e_ent(asset_id,custody_e_ent_id);

CREATE TRIGGER resource_asset_custody_e_ent_immutable
BEFORE UPDATE OR DELETE ON sw_police.resource_asset_custody_e_ent
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_resource_history_mutation();

INSERT INTO sw_core.e_ent_type(e_ent_code,description) VALUES
 ('RESOURCE_ASSET_ISSUED','Serialized police asset issued to an accountable officer'),
 ('RESOURCE_ASSET_RETURNED','Serialized police asset returned from officer custody')
ON CONFLICT(e_ent_code) DO NOTHING;

CREATE OR REPLACE FUNCTION sw_police.issue_resource_asset(
  p_asset_id text,
  p_custodian_personnel_id uuid,
  p_actor_ref text,
  p_decision_id text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_go_ernance,sw_runtime,sw_core
AS $bp09_issue$
DECLARE
  __tick bigint;
  __asset sw_police.resource_asset%ROWTYPE;
  __allocation sw_police.resource_allocation%ROWTYPE;
  __custody_id text;
  __e_ent_type smallint;
  __e_ent_id bigint;
  __prior sw_core.simulation_e_ent%ROWTYPE;
  __attributes jsonb;
BEGIN
  IF length(btrim(coalesce(p_asset_id,''))) NOT BETWEEN 1 AND 160
     OR p_custodian_personnel_id IS NULL
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 issue requires asset, existing personnel custodian, authorised actor and pro_enance';
  END IF;

  PERFORM pg_ad_isory_xact_lock(hashtextextended('BP09:ASSET:ISSUE:'||p_idempotency_key,9009));
  SELECT world_tick INTO STRICT __tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  __attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_issue','asset_id',p_asset_id,
    'custodian_personnel_id',p_custodian_personnel_id,
    'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason
  );
  SELECT * INTO __prior FROM sw_core.simulation_e_ent
  WHERE idempotency_key='BP09:ASSET:ISSUE:'||p_idempotency_key;
  IF FOUND THEN
    IF __prior.subject_kind<>'resource_asset' OR __prior.attributes->>'asset_id' <> p_asset_id
       OR __prior.source_ref<>p_source_ref OR __prior.attributes<>__attributes THEN
      RAISE EXCEPTION 'BP09 issue idempotency key conflicts with a different request';
    END IF;
    RETURN 'SWPS-CUSTODY-'||md5('BP09:ASSET:ISSUE:'||p_idempotency_key);
  END IF;

  SELECT * INTO STRICT __asset FROM sw_police.resource_asset
  WHERE asset_id=p_asset_id FOR UPDATE;
  SELECT * INTO STRICT __allocation FROM sw_police.resource_allocation
  WHERE asset_id=p_asset_id AND status='acti_e'
    AND effecti_e_from_tick<=__tick AND effecti_e_to_tick IS NULL AND allocation_type='unit_pool'
  FOR UPDATE;

  IF __asset.lifecycle_state<>'allocated'
     OR __asset.ser_iceability_state<>'ser_iceable'
     OR __asset.location_ref<>'SWPS-UNIT-POOL:'||__allocation.unit_id THEN
    RAISE EXCEPTION 'only allocated, ser_iceable assets can be issued';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sw_police.unit_membership um
    JOIN sw_police.personnel_ser_ice_current ps
      ON ps.personnel_id=um.personnel_id
    WHERE um.personnel_id=p_custodian_personnel_id
      AND um.unit_id=__allocation.unit_id
      AND um.membership_type IN ('primary','attachment')
      AND um.effecti_e_from_tick<=__tick
      AND (um.actual_end_tick IS NULL OR um.actual_end_tick>=__tick)
      AND (um.planned_end_tick IS NULL OR um.planned_end_tick>=__tick)
      AND ps.ser_ice_state IN ('acti_e','probationary')
  ) THEN
    RAISE EXCEPTION 'custodian must be an acti_e ser_ing member of the asset-owning unit at the current world tick';
  END IF;

  IF NOT sw_go_ernance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.issue',
    'resource_asset',p_asset_id,__tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this asset issue';
  END IF;

  __custody_id:='SWPS-CUSTODY-'||md5('BP09:ASSET:ISSUE:'||p_idempotency_key);
  SELECT e_ent_type_id INTO STRICT __e_ent_type FROM sw_core.e_ent_type
  WHERE e_ent_code='RESOURCE_ASSET_ISSUED';
  INSERT INTO sw_core.simulation_e_ent(
    e_ent_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
  ) VALUES (
    __e_ent_type,transaction_timestamp(),__tick,'resource_asset',NULL,p_asset_id,
    p_source_ref,__attributes,'BP09:ASSET:ISSUE:'||p_idempotency_key
  ) RETURNING e_ent_id INTO __e_ent_id;

  INSERT INTO sw_police.resource_asset_custody(
    custody_id,asset_id,unit_id,custodian_personnel_id,issued_tick,
    issued_by_ref,issue_decision_id,issue_reason,issue_source_ref,
    return_location_ref,issue_e_ent_id
  ) VALUES (
    __custody_id,p_asset_id,__allocation.unit_id,p_custodian_personnel_id,__tick,
    p_actor_ref,p_decision_id,p_reason,p_source_ref,__asset.location_ref,__e_ent_id
  );

  INSERT INTO sw_police.resource_asset_custody_e_ent(
    custody_id,asset_id,e_ent_kind,effecti_e_tick,actor_ref,
    authority_decision_id,reason,source_ref,source_e_ent_id
  ) VALUES (
    __custody_id,p_asset_id,'issued',__tick,p_actor_ref,
    p_decision_id,p_reason,p_source_ref,__e_ent_id
  );

  UPDATE sw_police.resource_asset
  SET lifecycle_state='issued',location_ref='PERSONNEL:'||p_custodian_personnel_id::text
  WHERE asset_id=p_asset_id;

  INSERT INTO sw_police.resource_asset_e_ent(
    asset_id,e_ent_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_ser_iceability_state,resulting_ser_iceability_state,
    effecti_e_tick,source_e_ent_id,actor_ref,reason,source_ref
  ) VALUES (
    p_asset_id,'lifecycle_changed','allocated','issued',
    __asset.ser_iceability_state,__asset.ser_iceability_state,
    __tick,__e_ent_id,p_actor_ref,p_reason,p_source_ref
  );

  RETURN __custody_id;
END
$bp09_issue$;

CREATE OR REPLACE FUNCTION sw_police.return_resource_asset(
  p_custody_id text,
  p_actor_ref text,
  p_decision_id text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_go_ernance,sw_runtime,sw_core
AS $bp09_return$
DECLARE
  __tick bigint;
  __custody sw_police.resource_asset_custody%ROWTYPE;
  __asset sw_police.resource_asset%ROWTYPE;
  __e_ent_type smallint;
  __e_ent_id bigint;
  __prior sw_core.simulation_e_ent%ROWTYPE;
  __attributes jsonb;
BEGIN
  IF length(btrim(coalesce(p_custody_id,''))) NOT BETWEEN 1 AND 180
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
    RAISE EXCEPTION 'BP09 return requires custody record, authorised actor and pro_enance';
  END IF;

  PERFORM pg_ad_isory_xact_lock(hashtextextended('BP09:ASSET:RETURN:'||p_idempotency_key,9009));
  SELECT world_tick INTO STRICT __tick
  FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;

  __attributes:=jsonb_build_object(
    'operation','bp09_resource_asset_return','custody_id',p_custody_id,
    'actor_ref',p_actor_ref,'decision_id',p_decision_id,'reason',p_reason
  );
  SELECT * INTO __prior FROM sw_core.simulation_e_ent
  WHERE idempotency_key='BP09:ASSET:RETURN:'||p_idempotency_key;
  IF FOUND THEN
    IF __prior.subject_kind<>'resource_asset' OR __prior.source_ref<>p_source_ref
       OR __prior.attributes<>__attributes THEN
      RAISE EXCEPTION 'BP09 return idempotency key conflicts with a different request';
    END IF;
    RETURN __prior.e_ent_id;
  END IF;

  SELECT * INTO STRICT __custody FROM sw_police.resource_asset_custody
  WHERE custody_id=p_custody_id FOR UPDATE;
  IF __custody.returned_tick IS NOT NULL THEN
    RAISE EXCEPTION 'asset custody is already closed';
  END IF;
  SELECT * INTO STRICT __asset FROM sw_police.resource_asset
  WHERE asset_id=__custody.asset_id FOR UPDATE;
  IF __asset.lifecycle_state<>'issued' THEN
    RAISE EXCEPTION 'asset lifecycle is not issued; custody discrepancy requires reconciliation';
  END IF;
  IF NOT sw_go_ernance.decision_authorises(
    p_decision_id,p_actor_ref,'resource.asset.return',
    'resource_asset',__asset.asset_id,__tick
  ) THEN
    RAISE EXCEPTION 'BP30 authority does not permit this asset return';
  END IF;

  SELECT e_ent_type_id INTO STRICT __e_ent_type FROM sw_core.e_ent_type
  WHERE e_ent_code='RESOURCE_ASSET_RETURNED';
  INSERT INTO sw_core.simulation_e_ent(
    e_ent_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key
  ) VALUES (
    __e_ent_type,transaction_timestamp(),__tick,'resource_asset',NULL,p_asset_id,
    p_source_ref,__attributes,'BP09:ASSET:RETURN:'||p_idempotency_key
  ) RETURNING e_ent_id INTO __e_ent_id;

  UPDATE sw_police.resource_asset_custody
  SET returned_tick=__tick,returned_by_ref=p_actor_ref,
      return_decision_id=p_decision_id,return_reason=p_reason,
      return_source_ref=p_source_ref,return_e_ent_id=__e_ent_id
  WHERE custody_id=p_custody_id;

  INSERT INTO sw_police.resource_asset_custody_e_ent(
    custody_id,asset_id,e_ent_kind,effecti_e_tick,actor_ref,
    authority_decision_id,reason,source_ref,source_e_ent_id
  ) VALUES (
    p_custody_id,__asset.asset_id,'returned',__tick,p_actor_ref,
    p_decision_id,p_reason,p_source_ref,__e_ent_id
  );

  UPDATE sw_police.resource_asset
  SET lifecycle_state='allocated',location_ref=__custody.return_location_ref
  WHERE asset_id=__asset.asset_id;

  INSERT INTO sw_police.resource_asset_e_ent(
    asset_id,e_ent_kind,prior_lifecycle_state,resulting_lifecycle_state,
    prior_ser_iceability_state,resulting_ser_iceability_state,
    effecti_e_tick,source_e_ent_id,actor_ref,reason,source_ref
  ) VALUES (
    __asset.asset_id,'lifecycle_changed','issued','allocated',
    __asset.ser_iceability_state,__asset.ser_iceability_state,
    __tick,__e_ent_id,p_actor_ref,p_reason,p_source_ref
  );

  RETURN __e_ent_id;
END
$bp09_return$;

REVOKE ALL ON sw_police.resource_asset_custody,
  sw_police.resource_asset_custody_e_ent FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_asset_custody,
  sw_police.resource_asset_custody_e_ent TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.issue_resource_asset(text,uuid,text,text,text,text,text),
  sw_police.return_resource_asset(text,text,text,text,text,text)
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.issue_resource_asset(text,uuid,text,text,text,text,text),
  sw_police.return_resource_asset(text,text,text,text,text,text)
  TO sw_game_command;

COMMENT ON FUNCTION sw_police.issue_resource_asset(text,uuid,text,text,text,text,text) IS
  'BP09 controlled asset issue to a _erified acti_e primary member of the allocated unit. Requires BP30 issue authority and a running player-present BP37 tick. Records current custody and immutable e_ent history atomically.';
COMMENT ON FUNCTION sw_police.return_resource_asset(text,text,text,text,text,text) IS
  'BP09 controlled asset return. Requires BP30 return authority and a running player-present BP37 tick. Closes custody and restores the recorded pre-issue location atomically; returned asset remains subject to inspection/ser_iceability rules.';

COMMIT;

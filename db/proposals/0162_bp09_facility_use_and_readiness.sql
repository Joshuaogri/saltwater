-- BP09 police facility-use register and controlled readiness history.
-- Proposal only; references BP02/BP04 geography without owning property records.
BEGIN;

CREATE TABLE sw_police.facility_use (
 facility_use_id text PRIMARY KEY,
 property_ref text NOT NULL,
 building_ref text NOT NULL,
 space_ref text NOT NULL,
 facility_function text NOT NULL CHECK(facility_function IN
  ('headquarters','station','substation','garage','secure_store','interview_room',
   'custody_space','training_room','laboratory','administrative','temporary_site','other')),
 occupying_component_ref text NOT NULL,
 agreement_ref text NOT NULL,
 occupancy_state text NOT NULL CHECK(occupancy_state IN
  ('occupied','shared','vacant','temporarily_closed','terminated')),
 access_classification text NOT NULL CHECK(access_classification IN
  ('public','staff','restricted','high_security')),
 responsible_custodian_ref text NOT NULL,
 operational_state text NOT NULL CHECK(operational_state IN
  ('operational','restricted','maintenance','unavailable')),
 permitted_resource_categories text[] NOT NULL DEFAULT '{}',
 source_ref text NOT NULL UNIQUE,
 created_tick bigint NOT NULL CHECK(created_tick>=0),
 updated_tick bigint NOT NULL CHECK(updated_tick>=created_tick)
);
CREATE INDEX facility_use_property_idx ON sw_police.facility_use(property_ref,building_ref,space_ref);
CREATE INDEX facility_use_state_idx ON sw_police.facility_use(operational_state,occupancy_state);

CREATE TABLE sw_police.facility_use_event (
 facility_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 facility_use_id text NOT NULL REFERENCES sw_police.facility_use(facility_use_id),
 event_kind text NOT NULL CHECK(event_kind IN ('registered','status_changed','custodian_changed','access_changed')),
 prior_occupancy_state text,
 resulting_occupancy_state text NOT NULL,
 prior_operational_state text,
 resulting_operational_state text NOT NULL,
 prior_custodian_ref text,
 resulting_custodian_ref text NOT NULL,
 prior_access_classification text,
 resulting_access_classification text NOT NULL,
 effective_tick bigint NOT NULL CHECK(effective_tick>=0),
 actor_ref text NOT NULL,
 decision_id text NOT NULL,
 reason text NOT NULL,
 source_ref text NOT NULL UNIQUE,
 source_event_id bigint NOT NULL UNIQUE REFERENCES sw_core.simulation_event(event_id),
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);
CREATE INDEX facility_use_event_history_idx
 ON sw_police.facility_use_event(facility_use_id,effective_tick DESC,facility_event_id DESC);

CREATE FUNCTION sw_police.reject_facility_use_event_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp09$
BEGIN
 RAISE EXCEPTION 'facility-use history is append-only';
END
$bp09$;
CREATE TRIGGER facility_use_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.facility_use_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_facility_use_event_mutation();

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('POLICE_FACILITY_USE_RECORDED','Police facility-use registration or status change recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_police.record_facility_use(
 p_facility_use_id text,p_property_ref text,p_building_ref text,p_space_ref text,
 p_function text,p_occupying_component_ref text,p_agreement_ref text,
 p_occupancy_state text,p_access_classification text,p_custodian_ref text,
 p_operational_state text,p_permitted_categories text[],p_actor_ref text,
 p_decision_id text,p_reason text,p_source_ref text,p_idempotency_key text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_governance,sw_runtime,sw_core
AS $bp09_facility$
DECLARE
 v_tick bigint; v_existing sw_police.facility_use%ROWTYPE;
 v_event_id bigint; v_event_type smallint; v_prior sw_core.simulation_event%ROWTYPE;
 v_attributes jsonb; v_kind text; v_action text;
BEGIN
 IF length(btrim(coalesce(p_facility_use_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_property_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_building_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_space_ref,''))) NOT BETWEEN 1 AND 200
 OR p_function IS NULL OR p_function NOT IN
  ('headquarters','station','substation','garage','secure_store','interview_room',
   'custody_space','training_room','laboratory','administrative','temporary_site','other')
 OR length(btrim(coalesce(p_occupying_component_ref,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_agreement_ref,''))) NOT BETWEEN 1 AND 200
 OR p_occupancy_state IS NULL OR p_occupancy_state NOT IN
  ('occupied','shared','vacant','temporarily_closed','terminated')
 OR p_access_classification IS NULL OR p_access_classification NOT IN
  ('public','staff','restricted','high_security')
 OR length(btrim(coalesce(p_custodian_ref,''))) NOT BETWEEN 1 AND 200
 OR p_operational_state IS NULL OR p_operational_state NOT IN
  ('operational','restricted','maintenance','unavailable')
 OR p_permitted_categories IS NULL
 OR EXISTS(SELECT 1 FROM unnest(p_permitted_categories) AS c WHERE length(btrim(coalesce(c,''))) NOT BETWEEN 1 AND 80)
 OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 200
 OR length(btrim(coalesce(p_decision_id,''))) NOT BETWEEN 1 AND 160
 OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 10 AND 1000
 OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 3 AND 200
 OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 8 AND 180 THEN
  RAISE EXCEPTION 'facility-use record contains missing or invalid fields';
 END IF;
 IF p_occupancy_state IN ('vacant','temporarily_closed','terminated')
  AND p_operational_state='operational' THEN
  RAISE EXCEPTION 'vacant, closed or terminated premises cannot be operational';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('BP09:FACILITY:'||p_idempotency_key,9009));
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state
 WHERE singleton=1 AND state=2 AND player_present FOR UPDATE;
 v_attributes:=jsonb_build_object('operation','bp09_facility_use',
  'facility_use_id',p_facility_use_id,'property_ref',p_property_ref,
  'building_ref',p_building_ref,'space_ref',p_space_ref,'function',p_function,
  'occupying_component_ref',p_occupying_component_ref,'agreement_ref',p_agreement_ref,
  'occupancy_state',p_occupancy_state,'access_classification',p_access_classification,
  'custodian_ref',p_custodian_ref,'operational_state',p_operational_state,
  'permitted_categories',to_jsonb(p_permitted_categories),'actor_ref',p_actor_ref,
  'decision_id',p_decision_id,'reason',p_reason);
 SELECT * INTO v_prior FROM sw_core.simulation_event
 WHERE idempotency_key='BP09:FACILITY:'||p_idempotency_key;
 IF FOUND THEN
  IF v_prior.subject_kind<>'facility_use' OR v_prior.attributes->>'facility_use_id' <> p_facility_use_id
   OR v_prior.source_ref<>p_source_ref OR v_prior.attributes<>v_attributes THEN
   RAISE EXCEPTION 'facility-use idempotency conflict';
  END IF;
  RETURN v_prior.event_id;
 END IF;
 SELECT * INTO v_existing FROM sw_police.facility_use
 WHERE facility_use_id=p_facility_use_id FOR UPDATE;
 IF NOT FOUND THEN
  v_kind:='registered'; v_action:='resource.facility.register';
 ELSE
  IF v_existing.property_ref<>p_property_ref OR v_existing.building_ref<>p_building_ref
   OR v_existing.space_ref<>p_space_ref OR v_existing.facility_function<>p_function
   OR v_existing.occupying_component_ref<>p_occupying_component_ref
   OR v_existing.agreement_ref<>p_agreement_ref THEN
   RAISE EXCEPTION 'facility identity and agreement are immutable; create a new use record for a new occupancy';
  END IF;
  v_kind:=CASE WHEN v_existing.responsible_custodian_ref<>p_custodian_ref
    THEN 'custodian_changed'
    WHEN v_existing.access_classification<>p_access_classification
    THEN 'access_changed' ELSE 'status_changed' END;
  v_action:='resource.facility.change';
 END IF;
 IF NOT sw_governance.decision_authorises(p_decision_id,p_actor_ref,v_action,
  'facility_use',p_facility_use_id,v_tick) THEN
  RAISE EXCEPTION 'BP30 authority does not permit this facility-use operation';
 END IF;
 SELECT event_type_id INTO STRICT v_event_type FROM sw_core.event_type
 WHERE event_code='POLICE_FACILITY_USE_RECORDED';
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,subject_ref,source_ref,attributes,idempotency_key)
 VALUES(v_event_type,transaction_timestamp(),v_tick,'facility_use',NULL,
  p_facility_use_id,p_source_ref,v_attributes,'BP09:FACILITY:'||p_idempotency_key)
 RETURNING event_id INTO v_event_id;
 IF v_kind='registered' THEN
  INSERT INTO sw_police.facility_use(facility_use_id,property_ref,building_ref,space_ref,
   facility_function,occupying_component_ref,agreement_ref,occupancy_state,
   access_classification,responsible_custodian_ref,operational_state,
   permitted_resource_categories,source_ref,created_tick,updated_tick)
  VALUES(p_facility_use_id,p_property_ref,p_building_ref,p_space_ref,p_function,
   p_occupying_component_ref,p_agreement_ref,p_occupancy_state,p_access_classification,
   p_custodian_ref,p_operational_state,p_permitted_categories,p_source_ref,v_tick,v_tick);
 ELSE
  UPDATE sw_police.facility_use SET occupancy_state=p_occupancy_state,
   access_classification=p_access_classification,responsible_custodian_ref=p_custodian_ref,
   operational_state=p_operational_state,permitted_resource_categories=p_permitted_categories,
   updated_tick=v_tick WHERE facility_use_id=p_facility_use_id;
 END IF;
 INSERT INTO sw_police.facility_use_event(facility_use_id,event_kind,
  prior_occupancy_state,resulting_occupancy_state,prior_operational_state,
  resulting_operational_state,prior_custodian_ref,resulting_custodian_ref,
  prior_access_classification,resulting_access_classification,effective_tick,
  actor_ref,decision_id,reason,source_ref,source_event_id)
 VALUES(p_facility_use_id,v_kind,v_existing.occupancy_state,p_occupancy_state,
  v_existing.operational_state,p_operational_state,v_existing.responsible_custodian_ref,
  p_custodian_ref,v_existing.access_classification,p_access_classification,v_tick,
  p_actor_ref,p_decision_id,p_reason,p_source_ref,v_event_id);
 RETURN v_event_id;
END
$bp09_facility$;

CREATE VIEW sw_police.facility_use_readiness AS
SELECT f.facility_use_id,f.property_ref,f.building_ref,f.space_ref,
 f.facility_function,f.occupying_component_ref,f.occupancy_state,
 f.access_classification,f.responsible_custodian_ref,f.operational_state,
 f.permitted_resource_categories,f.agreement_ref,
 CASE WHEN f.occupancy_state IN ('vacant','temporarily_closed','terminated') THEN 'unavailable'
  WHEN f.operational_state='unavailable' THEN 'unavailable'
  WHEN f.operational_state='maintenance' THEN 'maintenance'
  WHEN f.operational_state='restricted' THEN 'restricted'
  ELSE 'available_for_authorised_use' END AS facility_readiness
FROM sw_police.facility_use f;

REVOKE ALL ON sw_police.facility_use,sw_police.facility_use_event,
 sw_police.facility_use_readiness FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.facility_use,sw_police.facility_use_event,
 sw_police.facility_use_readiness TO sw_game_readonly,sw_game_command;
REVOKE ALL ON FUNCTION sw_police.record_facility_use(
 text,text,text,text,text,text,text,text,text,text,text,text[],text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.record_facility_use(
 text,text,text,text,text,text,text,text,text,text,text,text[],text,text,text,text,text
) TO sw_game_command;

COMMENT ON VIEW sw_police.facility_use_readiness IS
 'Police-use readiness only. Canonical property/building identity and ownership remain in BP02/BP04; BP09 records occupancy, agreement, access, custodian and operational availability.';
COMMENT ON FUNCTION sw_police.record_facility_use(
 text,text,text,text,text,text,text,text,text,text,text,text[],text,text,text,text,text
) IS 'BP30-authorised and BP37-timed police facility-use register writer with append-only history.';

COMMIT;
